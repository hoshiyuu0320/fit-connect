import 'dart:async';
import 'dart:io';

import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';

// 送信キューのテスト用の偽物（端末のファイルには触れない）。
//
// ProviderContainer・ProviderScope の overrides で差し替える:
//   outboxStoreProvider.overrideWithValue(FakeOutboxStore())
//
// 写真の保存（ストレージ）の偽物は test/features/quick_record/fakes.dart の FakeRecordPhotoStorage。
//
// 考え方は quick_record の偽物と同じ:
// - 呼ばれた操作を、呼ばれた順に残す（失敗した試行も含む）
// - 失敗させられる（errors。消すまで毎回）
// - Completer（holds）で、終わるまで返さないようにできる（順番待ち・読み込み中・保存中を確かめる）

/// メモリに持つだけの [OutboxStore]。
///
/// - キュー: [files]（uid → キューの並び）。テストの前に入れておくと [load] がそれを返す
/// - 写真のコピー: [photos]（uid → photoId）。[copyPhoto] は `copy-<n>` を足す。ファイルは作らない
/// - 写真のフォルダ: `<root>/<uid>/photos`（[photoDirectoryOf]。フォルダは作らない）
class FakeOutboxStore implements OutboxStore {
  FakeOutboxStore({this.root = '/fake-outbox'});

  /// 写真のフォルダの親
  final String root;

  /// 保存されている項目（uid → キューの並び）。[save] が置き換え、[clear] が消す
  final files = <String, List<OutboxItem>>{};

  /// 端末の写真のコピー（uid → photoId）。[copyPhoto] が足し、[deletePhotos]・[deleteUnreferencedPhotos]・
  /// [clear] が消す
  final photos = <String, Set<String>>{};

  /// 呼ばれた操作（呼ばれた順。`'<操作>:<uid>'`。操作は load・save・photoDirectory・copyPhoto・deletePhotos・
  /// deleteUnreferencedPhotos・clear。失敗した試行も含む）
  final log = <String>[];

  /// [save] に渡された項目（呼ばれた順。失敗した試行も含む）
  final saves = <({String uid, List<OutboxItem> items})>[];

  /// [copyPhoto] に渡されたファイル（呼ばれた順。失敗した試行も含む）
  final copySources = <File>[];

  /// [deletePhotos] に渡された photoId（呼ばれた順）
  final deletedPhotos = <({String uid, Set<String> photoIds})>[];

  /// [deleteUnreferencedPhotos] に渡された keep（呼ばれた順）
  final cleanups = <({String uid, Set<String> keep})>[];

  /// 操作の名前（load・save など）→ 投げる例外。入れておくと、その操作は消すまで毎回この例外を投げる
  /// （本物が投げない操作も、呼ぶ側の守りを確かめるために投げられる）。[holds] を待ったあとに見る
  final errors = <String, Object>{};

  /// 操作の名前 → Completer。入れておくと、その操作はこれが終わるまで返らない（待っている間に変えてもよい）
  final holds = <String, Completer<void>>{};

  /// コピーの通し番号（photoId を毎回別にする。本物は UUID v4）
  var _copyCount = 0;

  /// [uid] の写真のフォルダ（[photoDirectory] が返す値）
  String photoDirectoryOf(String uid) => '$root/$uid/photos';

  /// [uid] のコピー [photoId] のファイル（OutboxSnapshot.photoFile と同じ形。ファイルは無い）
  File photoFileOf(String uid, String photoId) =>
      File('${photoDirectoryOf(uid)}/$photoId.jpg');

  /// 操作 1 回分（残してから [holds] を待ち、[errors] があれば投げる）
  Future<void> _call(String operation, String uid) async {
    log.add('$operation:$uid');
    final gate = holds[operation];
    if (gate != null) await gate.future;
    final error = errors[operation];
    if (error != null) throw error;
  }

  @override
  Future<List<OutboxItem>> load(String uid) async {
    await _call('load', uid);
    return List.of(files[uid] ?? const <OutboxItem>[]);
  }

  @override
  Future<void> save(String uid, List<OutboxItem> items) async {
    saves.add((uid: uid, items: List.unmodifiable(items)));
    await _call('save', uid);
    for (final item in items) {
      if (item.uid != uid) {
        throw ArgumentError.value(item.uid, 'items', 'ほかのアカウントの項目は保存できません');
      }
    }
    files[uid] = List.unmodifiable(items);
  }

  @override
  Future<String> photoDirectory(String uid) async {
    await _call('photoDirectory', uid);
    return photoDirectoryOf(uid);
  }

  @override
  Future<String> copyPhoto(String uid, File source) async {
    copySources.add(source);
    await _call('copyPhoto', uid);
    _copyCount++;
    final photoId = 'copy-$_copyCount';
    photos.putIfAbsent(uid, () => <String>{}).add(photoId);
    return photoId;
  }

  @override
  Future<void> deletePhotos(String uid, Iterable<String> photoIds) async {
    final ids = Set.of(photoIds);
    deletedPhotos.add((uid: uid, photoIds: ids));
    await _call('deletePhotos', uid);
    photos[uid]?.removeAll(ids);
  }

  @override
  Future<void> deleteUnreferencedPhotos(String uid, Set<String> keep) async {
    cleanups.add((uid: uid, keep: Set.of(keep)));
    await _call('deleteUnreferencedPhotos', uid);
    photos[uid]?.removeWhere((photoId) => !keep.contains(photoId));
  }

  @override
  Future<void> clear(String uid) async {
    await _call('clear', uid);
    files.remove(uid);
    photos.remove(uid);
  }
}
