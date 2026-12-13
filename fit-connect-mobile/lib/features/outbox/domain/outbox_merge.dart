import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';

// ============================================
// 同じ記録の項目のまとめ方（フェーズ10.4 設計 §4.3、計画 Task 2）
//
// キューに足す項目を、同じ記録の前の項目にまとめる純関数。Flutter・Supabase・ファイルには触れない
// （端末のコピーとストレージの写真を消すのは、結果の released を見たキューの provider）。
//
// - キューの並びは足した順（リストの並び）。queuedAt で並べ替えない
// - 「前の項目」は、キューの中で同じ kind と recordId を持つ最後の項目
// - 送信中の項目にはまとめず、後ろに足す
// - まとめた・置き換えた項目は、前の項目の位置・id・queuedAt・attempts を引き継ぎ、待ちに戻して lastReason を消す
//
// 計画に足した判断:
// - 前の回がサーバーに届いていたかもしれない項目（[_mayHaveReachedServer]。送り直しになった回がある）は、
//   サーバーの行が、その項目の写真のパスをもう持っているかもしれない
//   - その作成に削除が来たら、消し合わずに削除に置き換える（行が残っていても消す。無ければ 0 行で成功）
//   - その項目の写真を外したときは、上げる先を今は消さず、まとめた項目が届いたあとに消す（deleteOnSuccess へ）
// - released は、まとめたあとのキューのどの項目も使っていないものだけ
// - 項目が使う写真の上げる先は、その項目の deleteOnSuccess に入れない（届いたあとに自分の写真を消さない）
// ============================================

/// [mergeOutboxItem] の結果
class OutboxMergeResult {
  /// [items]・[releasedPhotoIds]・[releasedUploadPaths] は変更できない複製にする
  OutboxMergeResult({
    required List<OutboxItem> items,
    required this.itemId,
    required this.mergedIntoExisting,
    Set<String> releasedPhotoIds = const {},
    Set<String> releasedUploadPaths = const {},
  })  : items = List.unmodifiable(items),
        releasedPhotoIds = Set.unmodifiable(releasedPhotoIds),
        releasedUploadPaths = Set.unmodifiable(releasedUploadPaths);

  /// 新しいキュー（並びは前のまま。足した項目は末尾、まとめた項目は前の項目の位置）
  final List<OutboxItem> items;

  /// 送る対象の項目の id（まとめた先・置き換えた項目・足した項目・前の削除）。
  /// 消し合って何も残らなければ null（送るものが無い）
  final String? itemId;

  /// 前からある項目を書き換えた・消した・送る対象にした（前の削除）か。
  /// false なら [itemId] は今回足した項目（シートの中の拒否で消してよい）
  final bool mergedIntoExisting;

  /// もう使わない端末のコピーの photoId（キューの provider が消す）
  final Set<String> releasedPhotoIds;

  /// もう使わない、キューが上げたかもしれない写真のパス（外れた local の写真の上げる先。
  /// キューの provider がストレージから消してみる）。まとめた項目の deleteOnSuccess へ回したもの
  /// （届いたあとに消す）と、残る項目の写真が使うものは含めない
  final Set<String> releasedUploadPaths;

  @override
  String toString() => 'OutboxMergeResult(items: ${items.length}, '
      'itemId: $itemId, mergedIntoExisting: $mergedIntoExisting, '
      'releasedPhotoIds: $releasedPhotoIds, '
      'releasedUploadPaths: $releasedUploadPaths)';
}

/// キュー [queue]（足した順）に [incoming] を足す。同じ記録の前の項目があれば、まとめる（設計 §4.3）。
///
/// - 前の項目が無い・送信中 → 後ろに足す
/// - 前が作成（待ち・送れなかった）:
///   - 編集 → 作成に重ねる（[_overlay]）
///   - 削除 → 作成がサーバーに届いていない（[_mayHaveReachedServer] でない）なら、作成を消して削除も足さない
///     （[OutboxMergeResult.itemId] は null）。届いていたかもしれないなら、削除に置き換える
///   - 作成 → 置き換える（ふつうは起きない）
/// - 前が編集（待ち・送れなかった）:
///   - 編集 → 1 つにまとめる（[_overlay]）
///   - 削除 → 削除に置き換える（deleteOnSuccess は 削除の分 ＋ 編集の分 ＋ 編集の local の写真の上げる先）
///   - 作成 → 後ろに足す（ふつうは起きない）
/// - 前が削除 → 何もしない（送る対象は前の削除）
///
/// [queue] は変えない（新しいリストを返す）
OutboxMergeResult mergeOutboxItem(List<OutboxItem> queue, OutboxItem incoming) {
  final index = queue.lastIndexWhere(
    (item) => item.kind == incoming.kind && item.recordId == incoming.recordId,
  );
  if (index < 0 || queue[index].state == OutboxState.sending) {
    return _append(queue, incoming);
  }
  final previous = queue[index];

  OutboxMergeResult settle(
    OutboxItem? replacement, {
    bool deletePreviousUploadsAfterDelivery = false,
  }) =>
      _settle(
        queue: queue,
        index: index,
        previous: previous,
        incoming: incoming,
        replacement: replacement,
        deletePreviousUploadsAfterDelivery: deletePreviousUploadsAfterDelivery,
      );

  switch ((previous.operation, incoming.operation)) {
    case (OutboxOperation.delete, _):
      return settle(previous);
    case (OutboxOperation.create, OutboxOperation.update):
    case (OutboxOperation.update, OutboxOperation.update):
      return settle(
        _overlay(previous, incoming),
        deletePreviousUploadsAfterDelivery: _mayHaveReachedServer(previous),
      );
    case (OutboxOperation.create, OutboxOperation.delete):
      if (!_mayHaveReachedServer(previous)) return settle(null);
      return settle(
        _replaceWithDelete(previous, incoming),
        deletePreviousUploadsAfterDelivery: true,
      );
    case (OutboxOperation.update, OutboxOperation.delete):
      return settle(
        _replaceWithDelete(previous, incoming),
        deletePreviousUploadsAfterDelivery: true,
      );
    case (OutboxOperation.create, OutboxOperation.create):
      return settle(
        _replaceCreate(previous, incoming),
        deletePreviousUploadsAfterDelivery: _mayHaveReachedServer(previous),
      );
    case (OutboxOperation.update, OutboxOperation.create):
      return _append(queue, incoming);
  }
}

/// 後ろに足す（まとめない）
OutboxMergeResult _append(List<OutboxItem> queue, OutboxItem incoming) =>
    OutboxMergeResult(
      items: [...queue, incoming],
      itemId: incoming.id,
      mergedIntoExisting: false,
    );

/// [item] の前の回が、サーバーに届いていたかもしれないか。
///
/// 送り直しになった回（時間切れ・通信の失敗・5xx・アプリが途中で終わった）は、応答の前に届いていたことがある。
/// 送れなかった（failed）項目は、最後の回が拒まれた（届いていない）ので、それより前の回だけを数える。
/// 届いていた作成は、次の回の INSERT が主キーの重複（23505）の読み直しになる
bool _mayHaveReachedServer(OutboxItem item) =>
    item.attempts > (item.state == OutboxState.failed ? 1 : 0);

/// [previous]（作成・編集）に編集 [update] を重ねる。
///
/// values は後が勝つ。recordedAt は編集に値があれば編集、photos は編集が null でなければ編集、
/// deleteOnSuccess は合わせる。待ちに戻して lastReason を消す。id・位置・attempts・queuedAt・pressedAt はそのまま
OutboxItem _overlay(OutboxItem previous, OutboxItem update) =>
    previous.copyWith(
      values: {...previous.values, ...update.values},
      recordedAt: update.recordedAt ?? previous.recordedAt,
      photos: update.photos ?? previous.photos,
      deleteOnSuccess:
          _union([previous.deleteOnSuccess, update.deleteOnSuccess]),
      state: OutboxState.pending,
      lastReason: null,
    );

/// [previous]（作成・編集）を削除 [delete] に置き換える（id・位置・attempts・queuedAt は前の項目のまま）。
/// 前の項目の local の写真の上げる先は、[_settle] が deleteOnSuccess の末尾に足す
OutboxItem _replaceWithDelete(OutboxItem previous, OutboxItem delete) =>
    previous.copyWith(
      operation: OutboxOperation.delete,
      values: const {},
      recordedAt: null,
      pressedAt: delete.pressedAt,
      photos: null,
      deleteOnSuccess:
          _union([delete.deleteOnSuccess, previous.deleteOnSuccess]),
      state: OutboxState.pending,
      lastReason: null,
    );

/// 作成 [previous] を、同じ記録の作成 [create] の中身に置き換える（ふつうは起きない。
/// id・位置・attempts・queuedAt は前の項目のまま）
OutboxItem _replaceCreate(OutboxItem previous, OutboxItem create) =>
    previous.copyWith(
      values: create.values,
      recordedAt: create.recordedAt,
      pressedAt: create.pressedAt,
      photos: create.photos,
      deleteOnSuccess:
          _union([previous.deleteOnSuccess, create.deleteOnSuccess]),
      state: OutboxState.pending,
      lastReason: null,
    );

/// キューの [index] の前の項目 [previous] を [replacement] にし（null なら消し）、もう使わない写真を数える。
///
/// [deletePreviousUploadsAfterDelivery] が true なら、[previous] の外れた local の写真の上げる先を、
/// 今は消さずに [replacement] の deleteOnSuccess の末尾に足す（届いたあとに消す）
OutboxMergeResult _settle({
  required List<OutboxItem> queue,
  required int index,
  required OutboxItem previous,
  required OutboxItem incoming,
  required OutboxItem? replacement,
  required bool deletePreviousUploadsAfterDelivery,
}) {
  final items = [...queue]..removeAt(index);
  if (replacement != null) items.insert(index, replacement);
  // 残る項目が使う端末のコピー
  final keptPhotoIds = {
    for (final item in items)
      for (final photo in _localPhotos(item)) photo.photoId,
  };

  // 届いたあとに消す（今は消さない）上げる先
  final deferredPaths = <String>{};
  if (replacement != null) {
    var settled = replacement;
    if (deletePreviousUploadsAfterDelivery) {
      deferredPaths.addAll([
        for (final photo in _localPhotos(previous))
          if (!keptPhotoIds.contains(photo.photoId))
            photo.uploadPathFor(previous.uid),
      ]);
      settled = settled.copyWith(
        deleteOnSuccess: _union([
          settled.deleteOnSuccess,
          [...deferredPaths]
        ]),
      );
    }
    items[index] = _withoutOwnPhotosInDeleteOnSuccess(settled);
  }

  // 残る項目の写真が使う上げる先
  final usedPaths = {
    for (final item in items)
      for (final photo in item.photos ?? const <OutboxPhoto>[])
        photo.uploadPathFor(item.uid),
  };
  final releasedPhotoIds = <String>{};
  final releasedUploadPaths = <String>{};
  for (final owner in [previous, incoming]) {
    for (final photo in _localPhotos(owner)) {
      if (keptPhotoIds.contains(photo.photoId)) continue;
      releasedPhotoIds.add(photo.photoId);
      final path = photo.uploadPathFor(owner.uid);
      if (!usedPaths.contains(path) && !deferredPaths.contains(path)) {
        releasedUploadPaths.add(path);
      }
    }
  }

  return OutboxMergeResult(
    items: items,
    itemId: replacement?.id,
    mergedIntoExisting: true,
    releasedPhotoIds: releasedPhotoIds,
    releasedUploadPaths: releasedUploadPaths,
  );
}

/// [item] の写真のうち、端末のコピー（local）
Iterable<OutboxLocalPhoto> _localPhotos(OutboxItem item) =>
    (item.photos ?? const <OutboxPhoto>[]).whereType<OutboxLocalPhoto>();

/// [item] の deleteOnSuccess から、[item] の写真の上げる先を除く（届いたあとに自分の写真を消さない）
OutboxItem _withoutOwnPhotosInDeleteOnSuccess(OutboxItem item) {
  final ownPaths = {
    for (final photo in item.photos ?? const <OutboxPhoto>[])
      photo.uploadPathFor(item.uid),
  };
  if (!item.deleteOnSuccess.any(ownPaths.contains)) return item;
  return item.copyWith(
    deleteOnSuccess: [
      for (final path in item.deleteOnSuccess)
        if (!ownPaths.contains(path)) path,
    ],
  );
}

/// [lists] を順に並べ、重ねて出てきたものを除く（最初に出てきた位置）
List<String> _union(Iterable<List<String>> lists) => [
      ...{for (final list in lists) ...list},
    ];
