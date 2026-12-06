import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';

part 'outbox_store.g.dart';

/// 送信キューの端末の保存（アカウントごと。フェーズ10.4 設計 §4.1・§4.5）。
///
/// - キュー: `<outbox>/<uid>.json`（`{"version": 1, "items": [...]}`。並びはキューの並びのまま）
/// - 写真のコピー: `<outbox>/<uid>/photos/<photoId>.jpg`
///
/// 同じ uid の書き換え（[save]・[clear]）を同時に呼ばない（キューの provider が順番に呼ぶ）。
/// キューの provider のテストでは偽物に差し替える（`outboxStoreProvider.overrideWithValue`）
abstract class OutboxStore {
  /// [uid] の項目を読む（ファイルの並びのまま）。ファイルが無ければ空。
  ///
  /// 読めない（JSON でない・`version` が 1 でない・項目が読めない・ほかのアカウントの項目がある・
  /// 読み出しの失敗）ときは、ファイルを `<uid>.json.broken-<ミリ秒>` に移して空を返す（ログに出す）。
  /// 例外は投げない
  Future<List<OutboxItem>> load(String uid);

  /// [uid] の項目を [items] にする（一時ファイルに書いて flush してから、rename で置き換える。
  /// 途中で終わっても前のファイルが残る）。失敗は [OutboxStorageException]。
  /// [items] にほかのアカウントの項目があれば、書かずに [ArgumentError]
  Future<void> save(String uid, List<OutboxItem> items);

  /// 写真のコピーのフォルダ（`outbox/<uid>/photos` の絶対パス。無ければ作る）。失敗は [OutboxStorageException]
  Future<String> photoDirectory(String uid);

  /// [source] を写真のフォルダへコピーし、新しい photoId（UUID v4。ファイルは `<photoId>.jpg`）を返す。
  /// 失敗は [OutboxStorageException]（書きかけのコピーは消す）
  Future<String> copyPhoto(String uid, File source);

  /// 写真のコピー [photoIds] を消す。無いものは飛ばす。例外は投げない
  Future<void> deletePhotos(String uid, Iterable<String> photoIds);

  /// 写真のフォルダの中で、[keep] の photoId でないファイルをすべて消す（読み込みのときの掃除）。
  /// 例外は投げない
  Future<void> deleteUnreferencedPhotos(String uid, Set<String> keep);

  /// [uid] のキューのファイル（`<uid>.json` と、書きかけの一時ファイル・脇に退けたファイル）と、
  /// `outbox/<uid>/` のフォルダを消す。例外は投げない
  Future<void> clear(String uid);
}

/// 送信キューを端末に保存できなかった（ファイルの失敗）。シートは「端末に保存できませんでした」と出す
class OutboxStorageException implements Exception {
  const OutboxStorageException(this.message, {this.cause});

  final String message;

  /// 元の失敗（FileSystemException など）
  final Object? cause;

  @override
  String toString() => cause == null
      ? 'OutboxStorageException: $message'
      : 'OutboxStorageException: $message ($cause)';
}

/// アプリの領域（application support）のファイルに保存する [OutboxStore]
class FileOutboxStore implements OutboxStore {
  /// [baseDirectory] は `outbox` のフォルダを返す関数（テストで一時フォルダに差し替える。
  /// 省略時は `getApplicationSupportDirectory()` の下の `outbox`）
  FileOutboxStore({Future<Directory> Function()? baseDirectory})
      : _baseDirectory = baseDirectory ?? _defaultBaseDirectory;

  /// キューのファイルの形式の版
  static const int jsonVersion = 1;

  /// 書きかけの一時ファイルの名前の後ろ（`<uid>.json.tmp`）
  static const String _temporarySuffix = '.tmp';

  static const _uuid = Uuid();

  final Future<Directory> Function() _baseDirectory;

  static Future<Directory> _defaultBaseDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/outbox');
  }

  @override
  Future<List<OutboxItem>> load(String uid) async {
    if (!_isUsableUid(uid)) {
      debugPrint('[OutboxStore] ファイル名に使えない uid なので、空のキューを返します');
      return <OutboxItem>[];
    }
    File file;
    try {
      file = _queueFile(await _baseDirectory(), uid);
      if (!await file.exists()) return <OutboxItem>[];
    } catch (e) {
      debugPrint('[OutboxStore] キューのファイルを探せませんでした: $e');
      return <OutboxItem>[];
    }
    try {
      return _decode(uid, await file.readAsBytes());
    } catch (e) {
      // 中身が読めない・読み出せない。上書きで失わないよう、消さずに脇に退ける
      await _moveAside(file, e);
      return <OutboxItem>[];
    }
  }

  @override
  Future<void> save(String uid, List<OutboxItem> items) async {
    _requireUsableUid(uid);
    for (final item in items) {
      if (item.uid != uid) {
        throw ArgumentError.value(item.uid, 'items', 'ほかのアカウントの項目は保存できません');
      }
    }
    File? temporary;
    try {
      final base = await _baseDirectory();
      await base.create(recursive: true);
      final file = _queueFile(base, uid);
      final text = jsonEncode({
        'version': jsonVersion,
        'items': [for (final item in items) item.toJson()],
      });
      temporary = File('${file.path}$_temporarySuffix');
      await temporary.writeAsString(text, flush: true);
      await temporary.rename(file.path);
    } catch (e) {
      if (temporary != null) await _deleteQuietly(temporary);
      throw OutboxStorageException('キューを端末に保存できませんでした', cause: e);
    }
  }

  @override
  Future<String> photoDirectory(String uid) async {
    _requireUsableUid(uid);
    try {
      final directory = _photoDirectoryOf(await _baseDirectory(), uid);
      await directory.create(recursive: true);
      return directory.absolute.path;
    } catch (e) {
      throw OutboxStorageException('写真のフォルダを作れませんでした', cause: e);
    }
  }

  @override
  Future<String> copyPhoto(String uid, File source) async {
    final directory = await photoDirectory(uid);
    final photo = OutboxLocalPhoto(_uuid.v4());
    final target = File('$directory/${photo.fileName}');
    try {
      await source.copy(target.path);
      return photo.photoId;
    } catch (e) {
      await _deleteQuietly(target);
      throw OutboxStorageException('写真を端末に保存できませんでした', cause: e);
    }
  }

  @override
  Future<void> deletePhotos(String uid, Iterable<String> photoIds) async {
    if (!_isUsableUid(uid)) return;
    try {
      final directory = _photoDirectoryOf(await _baseDirectory(), uid);
      for (final photoId in photoIds) {
        if (!OutboxLocalPhoto.isValidPhotoId(photoId)) continue;
        await _deleteQuietly(
          File('${directory.path}/${OutboxLocalPhoto(photoId).fileName}'),
        );
      }
    } catch (e) {
      debugPrint('[OutboxStore] 写真のコピーを消せませんでした: $e');
    }
  }

  @override
  Future<void> deleteUnreferencedPhotos(String uid, Set<String> keep) async {
    if (!_isUsableUid(uid)) return;
    try {
      final directory = _photoDirectoryOf(await _baseDirectory(), uid);
      if (!await directory.exists()) return;
      final entities = await directory.list(followLinks: false).toList();
      for (final entity in entities) {
        if (entity is! File) continue;
        final photoId =
            OutboxLocalPhoto.photoIdOfFileName(_baseName(entity.path));
        if (photoId != null && keep.contains(photoId)) continue;
        await _deleteQuietly(entity);
      }
    } catch (e) {
      debugPrint('[OutboxStore] 使っていない写真のコピーを消せませんでした: $e');
    }
  }

  @override
  Future<void> clear(String uid) async {
    if (!_isUsableUid(uid)) {
      // 空の uid で消すと、outbox のフォルダ（すべてのアカウント）を消してしまう
      debugPrint('[OutboxStore] ファイル名に使えない uid なので、何も消しません');
      return;
    }
    final Directory base;
    try {
      base = await _baseDirectory();
    } catch (e) {
      debugPrint('[OutboxStore] キューを消せませんでした: $e');
      return;
    }
    try {
      if (await base.exists()) {
        final entities = await base.list(followLinks: false).toList();
        for (final entity in entities) {
          if (entity is File && _isQueueFileOf(uid, _baseName(entity.path))) {
            await _deleteQuietly(entity);
          }
        }
      }
    } catch (e) {
      debugPrint('[OutboxStore] キューのファイルを消せませんでした: $e');
    }
    try {
      final accountDirectory = Directory('${base.path}/$uid');
      if (await accountDirectory.exists()) {
        await accountDirectory.delete(recursive: true);
      }
    } catch (e) {
      debugPrint('[OutboxStore] 写真のコピーのフォルダを消せませんでした: $e');
    }
  }

  // ============================================
  // 小さな部品
  // ============================================

  static File _queueFile(Directory base, String uid) =>
      File('${base.path}/$uid.json');

  static Directory _photoDirectoryOf(Directory base, String uid) =>
      Directory('${base.path}/$uid/photos');

  /// [name] が [uid] のキューのファイル（`<uid>.json`・`<uid>.json.tmp`・`<uid>.json.broken-<ミリ秒>`）か
  static bool _isQueueFileOf(String uid, String name) =>
      name == '$uid.json' || name.startsWith('$uid.json.');

  /// uid をファイル名・フォルダ名に使えるか（空・`.`・`..`・パスの区切りを含むものは使わない）
  static bool _isUsableUid(String uid) =>
      uid.isNotEmpty &&
      uid != '.' &&
      uid != '..' &&
      !uid.contains('/') &&
      !uid.contains(r'\');

  static void _requireUsableUid(String uid) {
    if (!_isUsableUid(uid)) {
      throw ArgumentError.value(uid, 'uid', 'ファイル名に使えない uid です');
    }
  }

  static String _baseName(String path) {
    final index = path.lastIndexOf(RegExp(r'[/\\]'));
    return index < 0 ? path : path.substring(index + 1);
  }

  /// 読めないキューのファイル [file] を `<uid>.json.broken-<ミリ秒>` に移す（失敗はログに出すだけ）
  static Future<void> _moveAside(File file, Object error) async {
    final aside =
        '${file.path}.broken-${DateTime.now().millisecondsSinceEpoch}';
    try {
      await file.rename(aside);
      debugPrint('[OutboxStore] キューのファイルが読めないので、脇に退けて空から始めます'
          '（${_describe(error)}）');
    } catch (e) {
      debugPrint('[OutboxStore] 読めないキューのファイルを脇に退けられませんでした'
          '（${_describe(error)}）: $e');
    }
  }

  /// ログに出す失敗。FormatException は message だけ（toString は読んだ文字列の一部〈記録の内容〉を含むため）
  static String _describe(Object error) =>
      error is FormatException ? 'FormatException: ${error.message}' : '$error';

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      await entity.delete();
    } on PathNotFoundException {
      // もう無い
    } catch (e) {
      debugPrint('[OutboxStore] ${entity.path} を消せませんでした: $e');
    }
  }

  /// ファイルの中身 [bytes] を項目にする。読めなければ例外（呼ぶ側が脇に退ける）
  static List<OutboxItem> _decode(String uid, List<int> bytes) {
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map) {
      throw const FormatException('キューのファイルが JSON のオブジェクトではありません');
    }
    final version = json['version'];
    if (version != jsonVersion) {
      throw FormatException('キューのファイルの版が違います: $version');
    }
    final items = json['items'];
    if (items is! List) {
      throw const FormatException('キューのファイルに items の配列がありません');
    }
    return [
      for (final raw in items) _itemOf(uid, raw),
    ];
  }

  static OutboxItem _itemOf(String uid, Object? raw) {
    final item = OutboxItem.fromJson(raw);
    if (item.uid != uid) {
      throw const FormatException('ほかのアカウントの項目があります');
    }
    return item;
  }
}

/// 送信キューの端末の保存（アプリで1つ）
@Riverpod(keepAlive: true)
OutboxStore outboxStore(Ref ref) => FileOutboxStore();
