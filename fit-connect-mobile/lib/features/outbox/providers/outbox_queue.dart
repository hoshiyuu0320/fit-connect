import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_merge.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';

part 'outbox_queue.g.dart';

/// [OutboxQueue.enqueue] の結果
class OutboxEnqueueResult {
  const OutboxEnqueueResult({
    required this.itemId,
    required this.mergedIntoExisting,
  });

  /// 送る対象の項目の id（まとめた先・足した項目・前の削除）。消し合って何も残らなければ null（送るものが無い）
  final String? itemId;

  /// 前からある項目を書き換えた・消した・送る対象にした（前の削除）か。
  /// false なら [itemId] は今回足した項目（シートの中の拒否で [OutboxQueue.discard] してよい）
  final bool mergedIntoExisting;

  @override
  bool operator ==(Object other) =>
      other is OutboxEnqueueResult &&
      other.itemId == itemId &&
      other.mergedIntoExisting == mergedIntoExisting;

  @override
  int get hashCode => Object.hash(itemId, mergedIntoExisting);

  @override
  String toString() => 'OutboxEnqueueResult(itemId: $itemId, '
      'mergedIntoExisting: $mergedIntoExisting)';
}

/// 読み込み・書き換えの1回分が見る、ログインしているアカウントの読み込み済みの状態
typedef _Session = ({int generation, String uid, OutboxSnapshot snapshot});

/// 送信キュー（ログインしているアカウントの項目。アプリで1つ。フェーズ10.4 設計 §4.1〜§4.3・§4.5・§4.7、計画 Task 4）。
/// 記録のタブ・保存の service・送る係が読む・書き換える。
///
/// アカウント:
/// - [authNotifierProvider] の値の id だけを watch する。サインイン・サインアウト（手動・自動とも）で id が変わると
///   作り直して読み直す。トークンの更新（tokenRefreshed）では AuthNotifier の値は変わらず、同じユーザーで
///   AuthNotifier が作り直されても id は同じなので、読み直さない
/// - ログインしていなければ [OutboxSnapshot.empty]。ファイルは消さない（自動のサインアウトでは残し、
///   同じアカウントで入り直したら読む。消すのは [clearAccount]）
/// - 購読が無い間はログインの変化で作り直さない（次に状態を読んだときに作り直す。riverpod の作り直しは購読があるときだけ）
///
/// 読み込み（作るたびに1回。読み込み前は uid だけの状態）: ファイルを読む → 送信中を待ちに戻して保存する →
/// 写真のフォルダを読み、どの項目も使っていないコピーを消す → 読み込み済みにする。
/// 写真のフォルダが分からないなど、読めなかったときは読み込み前のままにし、次に要るとき（書き換え・[whenLoaded]）に読み直す
///
/// 書き換え（[addPhoto] のコピー・[enqueue]・状態の変化・[complete]・[discard]・[clearAccount]）と読み込みは、
/// すべて1本の順番待ちで、前のものが終わってから行う（読み込みの掃除が、その間にコピーした写真を消さない）。
/// 書き換えは、読み込みが終わってから、ファイルに保存してから状態を変える。保存の失敗は状態を変えずに
/// [OutboxStorageException] を投げる。
///
/// 世代: 作り直し（アカウントが変わった）・破棄のたびに世代を変える。始めたときと世代が違う読み込み・書き換えは、
/// 結果を状態に入れない（前のアカウントの状態に混ぜない）。書き換えは、始めたときのアカウントのファイルにだけ書く
/// （前のアカウントの項目を新しいアカウントのファイルに書かない）。
///
/// 状態の変化（送る係が使う。決まった状態の項目だけを変え、ほかの状態・無い項目は何もしない）:
/// - [markSending]: 待ち → 送信中（attempts を 1 増やす）。送信中にした項目を返す（送る係はこの中身を送る。
///   送信中の項目にはまとめないので、送っている間に中身は変わらない）
/// - [markPending]・[markFailed]: 送信中 → 待ち・送れなかった
/// - [resetToPending]: 送れなかった → 待ち
@Riverpod(keepAlive: true)
class OutboxQueue extends _$OutboxQueue {
  /// 世代（作り直し・破棄のたびに増やす）。読み込み・書き換えは始めたときの世代を覚え、
  /// 変わっていたら結果を状態に入れない
  int _generation = 0;

  /// 今の世代が生きているか（build で true、作り直しの前・破棄で false）
  bool _active = false;

  /// 書き換えと読み込みの順番待ち（1本）の最後
  Future<void> _tail = Future<void>.value();

  /// 端末の保存（build で読む）
  late OutboxStore _store;

  @override
  OutboxSnapshot build() {
    _store = ref.watch(outboxStoreProvider);
    final uid = ref.watch(
      authNotifierProvider.select((auth) => auth.valueOrNull?.id),
    );
    final generation = ++_generation;
    _active = true;
    ref.onDispose(() {
      // ログインしているアカウントが変わった（作り直す）・破棄された。この世代の結果は使わない
      _active = false;
      _generation++;
    });
    if (uid == null) return OutboxSnapshot.empty;
    _scheduleLoad(generation, uid);
    return OutboxSnapshot(uid: uid);
  }

  // ============================================
  // 読む
  // ============================================

  /// 読み込みが終わった状態（読み込み中なら終わるまで待つ。読めていなければ、ここで読み直す）。
  ///
  /// ログインしていなければ [OutboxSnapshot.empty]（uid が null）。待っている間にアカウントが変わったら、
  /// 新しいアカウントの読み込みを待つ。読めなければ [OutboxStorageException]
  Future<OutboxSnapshot> whenLoaded() async {
    while (true) {
      final current = _currentState();
      if (current == null) return OutboxSnapshot.empty;
      final snapshot = current.snapshot;
      if (snapshot.uid == null || snapshot.loaded) return snapshot;
      final session = await _serialized(_loadedSession);
      if (session != null && _isCurrent(session.generation)) return state;
      // 読んでいる間にアカウントが変わった（今のアカウントで待ち直す）
    }
  }

  /// 項目 [id]。無ければ（読み込み前を含む）null
  OutboxItem? itemById(String id) {
    for (final item in state.items) {
      if (item.id == id) return item;
    }
    return null;
  }

  // ============================================
  // 足す
  // ============================================

  /// シートの写真 [input] を、項目に入れる写真にする。
  ///
  /// - stored はそのまま（コピーしない。ログインしていなくてもよい）
  /// - file が写真のフォルダの中のコピー（送信待ちの写真をシートに出したもの）なら、コピーせずファイル名の photoId の
  ///   local。ただし、どの項目もその写真を使っていなければ、その項目はもう届いて（[complete] でコピーを消した）
  ///   写真は上げる先にあるので、上げる先の stored にする（計画に足した判断。シートを開いている間に届いたとき）
  /// - ほかの file は写真のフォルダへコピーして local
  ///
  /// コピーは読み込みが終わってから、順番待ちの中で行う（読み込みの掃除で消えない）。
  /// ログインしていない・コピーしている間にアカウントが変わったら [StateError]、
  /// コピーできない・読み込めなければ [OutboxStorageException]
  Future<OutboxPhoto> addPhoto(OutboxPhotoInput input) async {
    switch (input) {
      case OutboxStoredPhotoInput(:final path):
        return OutboxPhoto.stored(path);
      case OutboxFilePhotoInput(:final file):
        return _serialized(() => _addFilePhoto(file));
    }
  }

  /// 項目 [item] をキューに足す（同じ記録の前の項目があれば、まとめる。[mergeOutboxItem]）。
  ///
  /// 読み込みが終わってから、まとめたキューをファイルに保存し、状態を変える。そのあと、もう使わない端末のコピーを消し、
  /// キューが上げたかもしれない写真（外れた local の写真の上げる先）をストレージから消してみる（待たない）。
  /// 保存のあとにアカウントが変わっていたら、項目はそのアカウントのファイルに入ったまま、状態とコピーには触れない
  /// （コピーは次の読み込みの掃除で消える）。
  ///
  /// ログインしていない・[item] の uid がログインしているアカウントでなければ、保存せずに [StateError]。
  /// 保存できない・読み込めなければ、状態を変えずに [OutboxStorageException]
  Future<OutboxEnqueueResult> enqueue(OutboxItem item) => _serialized(() async {
        final session = await _loadedSession();
        if (session == null) {
          throw StateError('ログインしていないので、送信キューに入れられません');
        }
        if (item.uid != session.uid) {
          throw StateError('ログインしているアカウントの項目ではないので、送信キューに入れられません');
        }
        final merged = mergeOutboxItem(session.snapshot.items, item);
        final result = OutboxEnqueueResult(
          itemId: merged.itemId,
          mergedIntoExisting: merged.mergedIntoExisting,
        );
        if (!await _commit(session, merged.items)) return result;
        // ストレージは待たずに消してみる（端末のコピーを消すのと順は問わない）
        _deleteUploadsQuietly(session.generation, merged.releasedUploadPaths);
        await _deleteCopies(session.uid, merged.releasedPhotoIds);
        return result;
      });

  // ============================================
  // 状態の変化（送る係）
  // ============================================

  /// 待ちの項目 [itemId] を送信中にし、attempts を 1 増やして保存する。送信中にした項目を返す
  /// （送る係はこの中身を送る）。待ちでない・無い項目（ほかのアカウントを含む）は何もしないで null。
  /// 保存できなければ、状態を変えずに [OutboxStorageException]
  Future<OutboxItem?> markSending(String itemId) => _transition(
        itemId,
        from: OutboxState.pending,
        change: (item) => item.copyWith(
          state: OutboxState.sending,
          attempts: item.attempts + 1,
        ),
      );

  /// 送信中の項目 [itemId] を待ちに戻し、理由 [reason]（OutboxFailureReason。null なら消す）を残す（もう一度）。
  /// 送信中でない・無い項目は何もしない。保存できなければ [OutboxStorageException]
  Future<void> markPending(String itemId, {String? reason}) => _transition(
        itemId,
        from: OutboxState.sending,
        change: (item) =>
            item.copyWith(state: OutboxState.pending, lastReason: reason),
      );

  /// 送信中の項目 [itemId] を送れなかったにし、理由 [reason] を残す（自動では送り直さない）。
  /// 送信中でない・無い項目は何もしない。保存できなければ [OutboxStorageException]
  Future<void> markFailed(String itemId, String reason) => _transition(
        itemId,
        from: OutboxState.sending,
        change: (item) =>
            item.copyWith(state: OutboxState.failed, lastReason: reason),
      );

  /// 送れなかった項目 [itemId] を待ちに戻す（送れなかった削除の「もう一度送る」。理由は消し、attempts はそのまま）。
  /// 送れなかったでない・無い項目は何もしない。保存できなければ [OutboxStorageException]
  Future<void> resetToPending(String itemId) => _transition(
        itemId,
        from: OutboxState.failed,
        change: (item) =>
            item.copyWith(state: OutboxState.pending, lastReason: null),
      );

  // ============================================
  // 消す
  // ============================================

  /// 届いた項目 [itemId] を消して保存し、ほかの項目が使っていない、その項目の端末のコピーを消す。
  /// ストレージには触れない（項目の deleteOnSuccess は送る係が消す）。無い項目は何もしない。
  /// 保存できなければ、状態を変えずに [OutboxStorageException]
  Future<void> complete(String itemId) => _serialized(() async {
        final removal = await _remove(itemId);
        if (removal == null) return;
        await _deleteCopies(removal.uid, removal.unusedPhotoIds);
      });

  /// 項目 [itemId] を捨てる（送れなかったときの「消す」・シートの中の拒否）。消して保存し、ほかの項目が使っていない、
  /// その項目の端末のコピーを消す。
  ///
  /// その項目の local の写真の上げる先は、項目がまだサーバーに届いていないと言える（待ちで送ったことが無い・
  /// 送れなかったで 1 回だけ送った）ときだけ、ストレージから消してみる（待たない）。ほかは消さない
  /// （前の回が届いていて、行がその写真を指しているかもしれない。残っても害は小さい）。
  /// もうストレージにある写真（stored）と deleteOnSuccess は消さない。無い項目は何もしない。
  /// 保存できなければ、状態を変えずに [OutboxStorageException]
  Future<void> discard(String itemId) => _serialized(() async {
        final removal = await _remove(itemId);
        if (removal == null) return;
        if (_notYetReachedServer(removal.item)) {
          _deleteUploadsQuietly(removal.generation, removal.unusedUploadPaths);
        }
        await _deleteCopies(removal.uid, removal.unusedPhotoIds);
      });

  /// アカウント [uid] のキューのファイルと写真のコピーを消す（手動のログアウト・アカウントの削除。
  /// ログアウトのあとに呼んでよい）。順番待ちの中で、走っている書き換えが終わってから消す。
  /// 今のアカウントなら、状態を空（読み込み済み）にする。例外は投げない
  Future<void> clearAccount(String uid) => _serialized(() async {
        try {
          await _store.clear(uid);
        } catch (e) {
          debugPrint('[OutboxQueue] キューを消せませんでした: $e');
        }
        final current = _currentState();
        if (current == null) return;
        final snapshot = current.snapshot;
        // 読めていないときは、そのまま（次に要るときに読む。ファイルはもう無いので空になる）
        if (snapshot.uid == uid && snapshot.loaded) {
          state = snapshot.copyWith(items: const []);
        }
      });

  // ============================================
  // 順番待ち・世代
  // ============================================

  /// [task] を順番待ちの最後に入れる（前のものが終わってから始める。前のものの失敗は引き継がない）
  Future<T> _serialized<T>(Future<T> Function() task) {
    final result = _tail.then((_) => task());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// [generation] が今の世代か（作り直し・破棄のあとは false）
  bool _isCurrent(int generation) => _active && generation == _generation;

  /// 今の世代と状態。state を読むので、ログインしているアカウントが変わっていれば先に作り直す。
  /// 破棄されていれば null
  ({int generation, OutboxSnapshot snapshot})? _currentState() {
    final OutboxSnapshot snapshot;
    try {
      snapshot = state;
    } catch (e) {
      debugPrint('[OutboxQueue] キューの状態を読めませんでした: $e');
      return null;
    }
    if (!_active) return null;
    return (generation: _generation, snapshot: snapshot);
  }

  /// ログインしているアカウントの、読み込み済みの状態（読み込んでいなければ、ここで読む）。順番待ちの中で呼ぶ。
  /// ログインしていない・読んでいる間にアカウントが変わった・破棄された → null。
  /// 読めなければ [OutboxStorageException]
  Future<_Session?> _loadedSession() async {
    final current = _currentState();
    final uid = current?.snapshot.uid;
    if (current == null || uid == null) return null;
    if (current.snapshot.loaded) {
      return (
        generation: current.generation,
        uid: uid,
        snapshot: current.snapshot
      );
    }
    if (!await _load(current.generation, uid)) return null;
    return (generation: current.generation, uid: uid, snapshot: state);
  }

  /// [generation] の世代の読み込みを、順番待ちに入れる（作ったとき。失敗はログに出すだけで、次に要るときに読み直す）
  void _scheduleLoad(int generation, String uid) {
    unawaited(
      _serialized(() async {
        final current = _currentState();
        if (current == null ||
            current.generation != generation ||
            current.snapshot.loaded) {
          return;
        }
        await _load(generation, uid);
      }).then<void>(
        (_) {},
        onError: (Object e) {
          debugPrint('[OutboxQueue] キューを読み込めませんでした（次に要るときに読み直します）: $e');
        },
      ),
    );
  }

  /// [uid] のキューを読み込み、読み込み済みの状態にする（[generation] の世代。順番待ちの中で呼ぶ）。
  ///
  /// 送信中の項目を待ちに戻して保存し（保存に失敗しても、メモリの上では待ち。ファイルの送信中は次の読み込みで戻る）、
  /// 写真のフォルダの中で、どの項目も使っていないコピーを消す。
  /// 読んでいる間に世代が変わったら、結果を捨てて false。読めない（ファイル・写真のフォルダ）ときは、状態を変えずに
  /// [OutboxStorageException]
  Future<bool> _load(int generation, String uid) async {
    final store = _store;
    final List<OutboxItem> stored;
    try {
      stored = await store.load(uid);
    } on OutboxStorageException {
      rethrow;
    } catch (e) {
      throw OutboxStorageException('キューを読み込めませんでした', cause: e);
    }
    if (!_isCurrent(generation)) return false;

    final items = [
      for (final item in stored)
        item.state == OutboxState.sending
            ? item.copyWith(state: OutboxState.pending)
            : item,
    ];
    if (stored.any((item) => item.state == OutboxState.sending)) {
      try {
        await store.save(uid, items);
      } on OutboxStorageException catch (e) {
        debugPrint('[OutboxQueue] 送信中を待ちに戻して保存できませんでした（メモリの上では待ち）: $e');
      }
      if (!_isCurrent(generation)) return false;
    }

    final String directory;
    try {
      directory = await store.photoDirectory(uid);
    } on OutboxStorageException {
      rethrow;
    } catch (e) {
      throw OutboxStorageException('写真のフォルダを作れませんでした', cause: e);
    }
    if (!_isCurrent(generation)) return false;

    try {
      await store.deleteUnreferencedPhotos(uid, _localPhotoIdsOf(items));
    } catch (e) {
      debugPrint('[OutboxQueue] 使っていない写真のコピーを消せませんでした: $e');
    }
    if (!_isCurrent(generation)) return false;

    state = OutboxSnapshot(
      uid: uid,
      items: items,
      photoDirectory: directory,
      loaded: true,
    );
    return true;
  }

  // ============================================
  // 書き換えの部品（順番待ちの中で呼ぶ）
  // ============================================

  /// [items] を [session] のアカウントのファイルに保存してから、状態にする。
  /// 保存のあとに世代が変わっていたら、状態は変えずに false。保存の失敗はそのまま投げる（状態は変えない）
  Future<bool> _commit(_Session session, List<OutboxItem> items) async {
    await _store.save(session.uid, items);
    if (!_isCurrent(session.generation)) return false;
    state = state.copyWith(items: items);
    return true;
  }

  /// 項目 [itemId] が [from] の状態なら [change] で書き換えて保存し、書き換えた項目を返す。
  /// 無い・ほかの状態・ログインしていない・保存のあとにアカウントが変わった → null
  Future<OutboxItem?> _transition(
    String itemId, {
    required OutboxState from,
    required OutboxItem Function(OutboxItem item) change,
  }) =>
      _serialized(() async {
        final session = await _loadedSession();
        if (session == null) return null;
        final items = session.snapshot.items;
        final index = _indexOf(items, itemId);
        if (index < 0 || items[index].state != from) return null;
        final changed = change(items[index]);
        final next = [...items]..[index] = changed;
        return await _commit(session, next) ? changed : null;
      });

  /// 項目 [itemId] を消して保存する。返すのは、世代・アカウント・消した項目と、ほかの項目が使っていない、
  /// その項目の端末のコピー・local の写真の上げる先。無い・ログインしていない・保存のあとにアカウントが変わった → null
  Future<
      ({
        int generation,
        String uid,
        OutboxItem item,
        Set<String> unusedPhotoIds,
        Set<String> unusedUploadPaths,
      })?> _remove(String itemId) async {
    final session = await _loadedSession();
    if (session == null) return null;
    final items = session.snapshot.items;
    final index = _indexOf(items, itemId);
    if (index < 0) return null;
    final removed = items[index];
    final rest = [...items]..removeAt(index);
    if (!await _commit(session, rest)) return null;

    final usedPhotoIds = _localPhotoIdsOf(rest);
    final usedPaths = {
      for (final item in rest)
        for (final photo in item.photos ?? const <OutboxPhoto>[])
          photo.uploadPathFor(item.uid),
    };
    final localPhotos = _localPhotosOf(removed).toList();
    return (
      generation: session.generation,
      uid: session.uid,
      item: removed,
      unusedPhotoIds: {
        for (final photo in localPhotos)
          if (!usedPhotoIds.contains(photo.photoId)) photo.photoId,
      },
      unusedUploadPaths: {
        for (final photo in localPhotos)
          if (!usedPaths.contains(photo.uploadPathFor(session.uid)))
            photo.uploadPathFor(session.uid),
      },
    );
  }

  /// [addPhoto] の file（順番待ちの中）
  Future<OutboxPhoto> _addFilePhoto(File file) async {
    final session = await _loadedSession();
    if (session == null) {
      throw StateError('ログインしていないので、写真を送信キューに入れられません');
    }
    final directory = session.snapshot.photoDirectory;
    final photoId =
        directory == null ? null : _photoIdInFolder(file, directory);
    if (photoId != null) {
      final photo = OutboxLocalPhoto(photoId);
      if (_localPhotoIdsOf(session.snapshot.items).contains(photoId)) {
        return photo;
      }
      return OutboxPhoto.stored(photo.uploadPathFor(session.uid));
    }

    final copied = await _store.copyPhoto(session.uid, file);
    if (!_isCurrent(session.generation)) {
      // 新しい世代の読み込みの掃除で消えるコピーなので、使わせない
      await _deleteCopies(session.uid, {copied});
      throw StateError('写真をコピーしている間にアカウントが変わりました');
    }
    return OutboxPhoto.local(copied);
  }

  /// [uid] の端末のコピー [photoIds] を消す（失敗はログに出すだけ）
  Future<void> _deleteCopies(String uid, Set<String> photoIds) async {
    if (photoIds.isEmpty) return;
    try {
      await _store.deletePhotos(uid, photoIds);
    } catch (e) {
      debugPrint('[OutboxQueue] 写真のコピーを消せませんでした: $e');
    }
  }

  /// キューが上げたかもしれない写真 [paths] を、ストレージから消してみる（待たない。失敗はログに出すだけで、
  /// つながっていなければ写真は残る）。[generation] が今の世代でなければ（アカウントが変わった。ストレージは
  /// セッションのユーザーのフォルダしか消させない）何もしない
  void _deleteUploadsQuietly(int generation, Set<String> paths) {
    if (paths.isEmpty || !_isCurrent(generation)) return;
    final RecordPhotoStorage storage;
    try {
      storage = ref.read(recordPhotoStorageProvider);
    } catch (e) {
      debugPrint('[OutboxQueue] 写真をストレージから消せませんでした: $e');
      return;
    }
    for (final path in paths) {
      unawaited(_deleteUploadQuietly(storage, path));
    }
  }

  static Future<void> _deleteUploadQuietly(
    RecordPhotoStorage storage,
    String path,
  ) async {
    try {
      await storage.delete(path);
    } catch (e) {
      debugPrint('[OutboxQueue] 写真 $path をストレージから消せませんでした: $e');
    }
  }

  // ============================================
  // 小さな部品
  // ============================================

  static int _indexOf(List<OutboxItem> items, String itemId) =>
      items.indexWhere((item) => item.id == itemId);

  /// [item] の写真のうち、端末のコピー（local）
  static Iterable<OutboxLocalPhoto> _localPhotosOf(OutboxItem item) =>
      (item.photos ?? const <OutboxPhoto>[]).whereType<OutboxLocalPhoto>();

  /// [items] が使う端末のコピーの photoId
  static Set<String> _localPhotoIdsOf(Iterable<OutboxItem> items) => {
        for (final item in items)
          for (final photo in _localPhotosOf(item)) photo.photoId,
      };

  /// [item] がまだサーバーに届いていないと言えるか（待ちで送ったことが無い・送れなかったで 1 回だけ送った。
  /// 送れなかった回は拒まれた〈届いていない〉ので数えない。送信中は届いているかもしれない。
  /// まとめ方〈outbox_merge.dart〉の「届いていたかもしれない」の裏返し）
  static bool _notYetReachedServer(OutboxItem item) =>
      item.attempts <= (item.state == OutboxState.failed ? 1 : 0);

  /// [file] が写真のフォルダ [directory] の中のコピー（`<photoId>.jpg`）なら、その photoId。ほかは null
  static String? _photoIdInFolder(File file, String directory) {
    final path = file.absolute.path;
    final separator = path.lastIndexOf(RegExp(r'[/\\]'));
    if (separator <= 0) return null;
    if (path.substring(0, separator) != _withoutTrailingSeparator(directory)) {
      return null;
    }
    return OutboxLocalPhoto.photoIdOfFileName(path.substring(separator + 1));
  }

  static String _withoutTrailingSeparator(String directory) {
    var path = Directory(directory).absolute.path;
    while (path.length > 1 && (path.endsWith('/') || path.endsWith(r'\'))) {
      path = path.substring(0, path.length - 1);
    }
    return path;
  }
}
