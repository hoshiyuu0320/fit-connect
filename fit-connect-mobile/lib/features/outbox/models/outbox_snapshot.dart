import 'dart:io';

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

/// 送信キューの今の状態（キューの provider の状態。記録のタブ・保存の service・送る係が読む）。不変。
///
/// 持つのはログインしているアカウントの項目だけ。届いた項目はキューから消すので、[items] はすべて未送信
/// （待ち・送信中・送れなかった）
class OutboxSnapshot {
  /// [items] は変更できない複製にする（並びはそのまま）
  OutboxSnapshot({
    this.uid,
    List<OutboxItem> items = const [],
    this.photoDirectory,
    this.loaded = false,
  }) : items = List.unmodifiable(items);

  const OutboxSnapshot._empty()
      : uid = null,
        items = const [],
        photoDirectory = null,
        loaded = false;

  /// ログインしていないとき（項目なし・読み込んでいない）
  static const OutboxSnapshot empty = OutboxSnapshot._empty();

  /// アカウント（auth のユーザーの id）。ログインしていなければ null
  final String? uid;

  /// 項目（キューの並び。古い順〈足した順〉で、まとめても位置を変えない。変更できない）。
  ///
  /// 送る順番は、この並び（`queuedAt` で並べ替えない。端末の時計が戻ると、同じ記録の作成と編集の
  /// `queuedAt` が逆になることがあるため）
  final List<OutboxItem> items;

  /// 端末の写真のコピーのフォルダ（`outbox/<uid>/photos` の絶対パス）。読み込み前・ログインしていなければ null
  final String? photoDirectory;

  /// ファイルを読み終えたか
  final bool loaded;

  /// 項目・写真のフォルダ・読み込みを替えた状態（アカウントは替えない。別のアカウントは新しく作る）
  OutboxSnapshot copyWith({
    List<OutboxItem>? items,
    String? photoDirectory,
    bool? loaded,
  }) =>
      OutboxSnapshot(
        uid: uid,
        items: items ?? this.items,
        photoDirectory: photoDirectory ?? this.photoDirectory,
        loaded: loaded ?? this.loaded,
      );

  /// 端末のコピー [photoId] のファイル（`<photoDirectory>/<photoId>.jpg`。あるかどうかは見ない）。
  /// 写真のフォルダが分からない・[photoId] がファイル名に使えない形なら null
  File? photoFile(String photoId) {
    final directory = photoDirectory;
    if (directory == null || !OutboxLocalPhoto.isValidPhotoId(photoId)) {
      return null;
    }
    return File('$directory/${OutboxLocalPhoto(photoId).fileName}');
  }

  /// [kind] の項目（キューの並び）
  List<OutboxItem> itemsOf(RecordKind kind) => [
        for (final item in items)
          if (item.kind == kind) item,
      ];

  /// [kind] の送信待ちの数（待ち＋送信中）
  int pendingCountOf(RecordKind kind) => items
      .where((item) => item.kind == kind && item.state != OutboxState.failed)
      .length;

  /// [kind] の送れなかった数
  int failedCountOf(RecordKind kind) => items
      .where((item) => item.kind == kind && item.state == OutboxState.failed)
      .length;

  /// 未送信の数（すべての種類の、待ち・送信中・送れなかった）
  int get unsentCount => items.length;

  @override
  String toString() => 'OutboxSnapshot(uid: $uid, items: ${items.length}, '
      'loaded: $loaded)';
}
