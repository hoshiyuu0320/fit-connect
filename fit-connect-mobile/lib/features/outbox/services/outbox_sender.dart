import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_reload.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';

part 'outbox_sender.g.dart';

// ============================================
// 送信キューの送る係（フェーズ10.4 設計 §4.2・§4.4・§4.5、計画 Task 5）
//
// キューの項目を、記録の表へ今の repository（10.2 の record_write.dart。端末で決めた id・23505 の読み直し・
// 削除の 0 行は成功）で送る。シートからの「この項目を先に試す」（attemptSoon）と、前面にいる間の送り直しの
// 両方をこれで行う。
//
// 回（round）:
// - 同時に 1 回だけ。走っている間に来た要求（何件でも）は、終わったあとの 1 回にまとめる
// - 回の初めにキューを読み込ませ（whenLoaded。誰も読まないとログインが変わってもキューは作り直さない）、
//   ログイン中の uid（Supabase のセッション）とキューの uid が同じで、start 済みのときだけ送る
// - 送れる項目 = 待ちで、キューの中でそれより前に同じ kind・recordId の項目が無いもの（状態によらず順番を守る）。
//   attemptSoon で待っている項目が送れればそれを先に、ほかはキューの並び（足した順）。1 件ごとにキューを見直す
//   （1 件届くと、同じ記録の後ろの項目がその回のうちに送れるようになる）。1 つの回で同じ項目は 1 回だけ試す
// - 項目ごとに: markSending（返った中身を送る。null なら飛ばす）→ 送る → 結果で分ける
//   - 届いた → complete → 記録を読み直す → リマインダーを予約し直す（待たない）→ deleteOnSuccess をストレージから
//     消してみる（待たない）→ 間隔を最初の段に戻す → 次へ
//   - 送れなかった → markFailed → 次へ
//   - もう一度 → markPending（理由を残す）→ 通信の失敗・時間切れ・auth ならこの回をやめる（ほかの項目も同じく
//     通らない）。server・unknown なら次の項目へ（計画上の判断 21。1 つの項目が後ろを止め続けないように）
// - 送る前と送ったあとに、ログイン中の uid が項目の uid と同じか確かめる。違えば結果を使わずに（complete・
//   markFailed をしない）markPending（auth）にして、この回をやめる（計画上の判断 19。トークンの更新が拒まれると
//   セッションが消え、例外にならずに anon のキーで送られるため）
// - 回の途中でログインが変わった・stop された → その回をやめる
// - 送信中のまま例外で抜けない: 送った結果が使えない・結果を残せない（保存の失敗）ときは markPending する
// - キューの読み込み・状態の変化の保存の失敗（OutboxStorageException）→ その回をやめ（ログに出す）、
//   待っている人には retry（unknown）で返す。回の後片付け（走っている印を戻す・次の回・間隔のタイマー）は必ず行う
//
// 間隔のタイマー（前面にいる間だけ）:
// - 回の終わりに未送信（待ち・送信中）が残っていて前面なら、今の段のタイマーを掛けて段を 1 つ進める
//   （15 秒 → 30 秒 → 1 分 → 2 分 → 5 分。最後の段から先は最後の段のまま）
// - 届いたら・前面に戻ったら（onResumed）・start・sendNow で最初の段に戻す。onPaused でタイマーを止める
//   （走っている送信は続ける）
//
// 送り方:
// - 写真（photos があるとき。食事）: 端末のコピー（local）が、キューの状態の写真のフォルダにすべてあることを
//   確かめてから、順に決めたパス（<uid>/<photoId>.jpg）へ上げる（もう上がっていれば成功）。コピーが無ければ
//   上げずに送れなかった（photoMissing）。もうストレージにある写真（stored）は上げない。写真をすべて上げてから
//   記録を書く（途中で失敗したら、上げた分はそのまま次に回す）
// - 作成: 日時は recordedAt があればそれ、無ければ attempts（markSending のあと）が 2 以上なら押した時刻、1 なら
//   送らない（サーバーの時刻。設計 §4.4）。attempts が 2 以上なら、INSERT のあとに同じ列（と日時を選んでいれば
//   recorded_at、写真があれば images）を UPDATE してから届いたとする（計画上の判断 20。前の試行が届いていたら、
//   23505 の読み直しで前の行が返り、あとでまとめた編集が当たらないため）
// - 編集: values ＋ recorded_at（recordedAt があれば）＋ images（photos が null でなければ。空なら null）を UPDATE。
//   変える列が無ければ届いたとする
// - 削除: 行を消す（0 行でも成功）
// - 顧客の id は項目の clientId を使う（今の顧客は見ない）。例外は classifyOutboxError で分ける
//   （送る前に分かる誤り〈ArgumentError〉は送れなかった・invalid。計画上の判断 22）
//
// 計画に足した判断:
// - 回の初めに、送信中のまま残った項目（送ったあとの保存に失敗した）を待ちに戻す（回は同時に 1 つで、回の初めには
//   送っている項目が無いため。送り直しても二重にはならない）
// - attemptSoon の項目をその回で試さなかった（ほかの項目の通信の失敗で回をやめた・同じ記録の前の項目で止まった・
//   ログインが合わない）ときも、回の終わりに返す: その回のアカウントの読み込み済みのキューで、項目が無ければ
//   delivered、送れなかったなら failed（その理由）、ほかは retry（回をやめたならその理由、無ければ最後の理由）。
//   キューが見られなければ retry（回をやめた理由か auth）。start 前・stop のあとは、すぐ retry（auth）
// - 回の終わりに未送信が残っていなければ、間隔を最初の段に戻す（送信待ちがある間の間隔なので）。次の回がもう決まって
//   いれば（走っている間に要求が来た）、タイマーは掛けない（次の回の終わりに決める）
// - deleteOnSuccess のうち、まだキューにある項目の写真が使うパスは消さない
// - 作成の values に作成で送れない列があれば（体重・運動）、送らずに送れなかった・invalid（黙って落とさない。
//   食事の推定の列は repository が確かめる）
// ============================================

/// 間隔のタイマーを作る関数（[Timer.new] と同じ形。テストで記録する関数に差し替える）
typedef OutboxTimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

/// 未送信が残っているときの、送り直しの間隔の段（設計 §4.2。最後の段から先は最後の段のまま）
const List<Duration> outboxRetryIntervals = [
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(minutes: 1),
  Duration(minutes: 2),
  Duration(minutes: 5),
];

/// 送信キューの送る係（アプリで1つ）。app.dart が start・onResumed・onPaused、ログアウトが stop、
/// 保存の service が attemptSoon、記録のタブの「今すぐ送る」が sendNow を呼ぶ
@Riverpod(keepAlive: true)
OutboxSender outboxSender(Ref ref) => OutboxSender(ref);

/// 送信キューの項目を送る（このファイルの先頭の説明を参照）。
///
/// 依存（キュー・repository・写真の保存・リマインダー）は使うときに読む（keepAlive の中で watch しない）。
/// どのメソッドも例外を投げない（失敗はログに出し、項目の状態と attemptSoon の結果で伝える）
class OutboxSender {
  /// [createTimer] は間隔のタイマーを作る関数（省略時は [Timer.new]）、[intervals] は間隔の段
  /// （省略時は [outboxRetryIntervals]。1 つ以上）、[currentUid] はログイン中のユーザーの id を返す関数
  /// （省略時は Supabase のセッションのユーザー。キューの uid は auth の通知のあとに変わるので、それより先に変わる）
  OutboxSender(
    this._ref, {
    OutboxTimerFactory? createTimer,
    List<Duration> intervals = outboxRetryIntervals,
    String? Function()? currentUid,
  })  : _createTimer = createTimer ?? Timer.new,
        _intervals = List.unmodifiable(intervals),
        _currentUid = currentUid ?? _sessionUid {
    if (intervals.isEmpty) {
      throw ArgumentError.value(intervals, 'intervals', '1 つ以上の段を渡してください');
    }
    _ref.onDispose(_dispose);
  }

  /// 届いたあとにリマインダーを予約し直すときの理由（記録のシートの保存と同じ）
  static const reminderRefreshReason = 'record_saved';

  final Ref _ref;
  final OutboxTimerFactory _createTimer;
  final List<Duration> _intervals;
  final String? Function() _currentUid;

  /// start 済みか（stop で false。false の間は送らない）
  bool _started = false;

  /// 前面にいるか（間隔のタイマーは前面にいる間だけ）
  bool _foreground = false;

  /// stop・破棄のたびに増やす。走っている回は、始めたときと違えばそれ以上は送らない
  int _epoch = 0;

  bool _disposed = false;

  /// 回が走っているか
  bool _running = false;

  /// 始めた回の数（回の番号。attemptSoon で待っている人が、どの回の終わりで返されるかに使う）
  int _roundCount = 0;

  /// 走っている間に来た要求（1 回にまとめ、走り終えたあとに走らせる）
  Completer<void>? _nextRound;

  /// [idle] で待っている人（回が走っていない状態になったら完了する）
  Completer<void>? _idle;

  /// 間隔のタイマー（無ければ null）
  Timer? _timer;

  /// 次に掛ける間隔の段
  int _intervalIndex = 0;

  /// attemptSoon で待っている人（項目の id → 待っている人）
  final _waiters = <String, List<_Waiter>>{};

  static String? _sessionUid() {
    try {
      return SupabaseService.client.auth.currentUser?.id;
    } catch (e) {
      debugPrint('[OutboxSender] ログイン中のユーザーを読めませんでした: $e');
      return null;
    }
  }

  // ============================================
  // きっかけ
  // ============================================

  /// 顧客が分かったとき（起動・ログイン。app.dart）。前面として扱い、間隔を最初の段に戻して送ってみる
  void start() {
    if (_disposed) return;
    _started = true;
    _foreground = true;
    _restartIntervals();
    unawaited(_requestRound());
  }

  /// 前面に戻った。間隔を最初の段に戻して送ってみる（start 前・stop のあとは前面になったことだけ覚える）
  void onResumed() {
    if (_disposed) return;
    _foreground = true;
    if (!_started) return;
    _restartIntervals();
    unawaited(_requestRound());
  }

  /// 背面になった。間隔のタイマーを止める（走っている送信は続ける）
  void onPaused() {
    _foreground = false;
    _cancelTimer();
  }

  /// ログアウト。タイマーを止め、attemptSoon で待っている人には retry（auth）で返す。
  /// このあとは start まで送らない（走っている回は、送っている項目の結果を残してからやめる）
  void stop() {
    if (_disposed) return;
    _started = false;
    _epoch++;
    _intervalIndex = 0;
    _cancelTimer();
    _resolveAll(const OutboxAttemptOutcome.retry(OutboxFailureReason.auth));
  }

  /// 「今すぐ送る」。間隔を最初の段に戻して送ってみて、その回が終わるまで待つ
  /// （走っている回があれば、そのあとの回まで）。start 前・stop のあとは何もしない。例外は投げない
  Future<void> sendNow() {
    if (_disposed || !_started) return Future<void>.value();
    _restartIntervals();
    return _requestRound();
  }

  /// シートから。項目 [itemId] を先に試し、その 1 回の結果を返す（走っている回があれば、そのあとの回で。
  /// 走っている回がその項目に先に届けば、その結果）。
  ///
  /// 項目がもう無ければ delivered。stop されたら・start 前は retry（auth）。その回で試せなかったときは
  /// 回の終わりに返す（送れなかった項目なら failed、ほかは retry〈回をやめたならその理由〉）。
  /// 例外は投げない
  Future<OutboxAttemptOutcome> attemptSoon(String itemId) {
    if (_disposed || !_started) {
      return Future.value(
          const OutboxAttemptOutcome.retry(OutboxFailureReason.auth));
    }
    // 次に始まる回（走っていればそのあとの回）の終わりまでに返す。回を頼むより先に入れる
    final waiter = _Waiter(_roundCount + 1);
    _waiters.putIfAbsent(itemId, () => <_Waiter>[]).add(waiter);
    unawaited(_requestRound());
    return waiter.future;
  }

  // ============================================
  // 回
  // ============================================

  /// 回を頼む。走っていなければすぐ始め、走っていれば走り終えたあとの 1 回にまとめる。
  /// 返す Future は、この要求を受けた回が終わったときに完了する（例外は投げない）
  Future<void> _requestRound() {
    if (_disposed) return Future<void>.value();
    if (!_running) return _runRound();
    return (_nextRound ??= Completer<void>()).future;
  }

  Future<void> _runRound() async {
    _running = true;
    final round = ++_roundCount;
    // タイマーは回の終わりに掛け直す
    _cancelTimer();
    try {
      await _round(round);
    } catch (e) {
      debugPrint('[OutboxSender] 送信の回で思わぬ失敗: $e');
    } finally {
      _running = false;
      final next = _nextRound;
      _nextRound = null;
      if (next != null && !_disposed) {
        // 待っていた要求をまとめて 1 回走らせる（この Future はその終わりを待たない）。
        // 間隔のタイマーは、その回の終わりに決める
        next.complete(_runRound());
      } else {
        next?.complete();
        _scheduleRetry();
        final idle = _idle;
        _idle = null;
        idle?.complete();
      }
    }
  }

  /// 走っている回（と、そのあとにまとめた回）が終わるまで待つ（テスト用）。走っていなければすぐ完了する
  @visibleForTesting
  Future<void> get idle async {
    while (_running) {
      await (_idle ??= Completer<void>()).future;
    }
  }

  /// 回の本体（このファイルの先頭の説明）。例外は投げない。終わりに、この回までに頼まれた attemptSoon に返す
  Future<void> _round(int round) async {
    final epoch = _epoch;
    String? uid;
    // この回をやめた理由（null なら送れる項目を送り終えた）
    String? stopReason;
    try {
      if (!_isLive(epoch)) {
        stopReason = OutboxFailureReason.auth;
        return;
      }
      final OutboxSnapshot loaded;
      try {
        loaded = await _queue.whenLoaded();
      } catch (e) {
        debugPrint('[OutboxSender] キューを読み込めませんでした（この回はやめます）: $e');
        stopReason = OutboxFailureReason.unknown;
        return;
      }
      uid = loaded.uid;
      if (!_isLive(epoch) || uid == null || _currentUid() != uid) {
        stopReason = OutboxFailureReason.auth;
        return;
      }
      stopReason = await _recoverStuckItems();
      if (stopReason != null) return;

      final attempted = <String>{};
      while (true) {
        if (!_isLive(epoch)) {
          stopReason = OutboxFailureReason.auth;
          return;
        }
        final snapshot = _snapshot;
        if (snapshot.uid != uid || !snapshot.loaded || _currentUid() != uid) {
          debugPrint('[OutboxSender] 送信の回の途中でログインが変わりました（この回はやめます）');
          stopReason = OutboxFailureReason.auth;
          return;
        }
        final next = _nextSendable(snapshot, attempted);
        if (next == null) return;
        attempted.add(next.id);
        stopReason = await _attempt(next.id, uid);
        if (stopReason != null) return;
      }
    } catch (e) {
      debugPrint('[OutboxSender] 送信の回で思わぬ失敗（この回はやめます）: $e');
      stopReason ??= OutboxFailureReason.unknown;
    } finally {
      _settleWaiters(round, uid, stopReason);
    }
  }

  /// [epoch] の回が続けてよいか（破棄・stop されていない）
  bool _isLive(int epoch) => !_disposed && _started && _epoch == epoch;

  /// 前の回で送信中のまま残った項目（送ったあとの保存に失敗した）を待ちに戻す。回は同時に 1 つで、
  /// 回の初めには送っている項目が無いので、送信中の項目はどれも残ったもの（送り直しても二重にはならない）。
  /// 戻せなければ（保存の失敗）この回をやめる理由（unknown）を返す
  Future<String?> _recoverStuckItems() async {
    final stuck = [
      for (final item in _snapshot.items)
        if (item.state == OutboxState.sending) item.id,
    ];
    for (final itemId in stuck) {
      try {
        await _queue.markPending(itemId, reason: OutboxFailureReason.unknown);
      } catch (e) {
        debugPrint(
            '[OutboxSender] 送信中のまま残った項目 $itemId を待ちに戻せませんでした（この回はやめます）: $e');
        return OutboxFailureReason.unknown;
      }
    }
    return null;
  }

  /// [snapshot] の中で、次に送る項目（[attempted] はこの回で試した項目）。無ければ null。
  ///
  /// 送れる項目 = 待ちで、キューの中でそれより前に同じ kind・recordId の項目が無いもの（前の項目の状態によらない）。
  /// attemptSoon で待っている項目が送れれば先に（キューの並びで最初のもの）、ほかはキューの並びの順
  OutboxItem? _nextSendable(OutboxSnapshot snapshot, Set<String> attempted) {
    final seen = <(RecordKind, String)>{};
    OutboxItem? first;
    for (final item in snapshot.items) {
      if (!seen.add((item.kind, item.recordId))) continue;
      if (item.state != OutboxState.pending || attempted.contains(item.id)) {
        continue;
      }
      if (_waiters.containsKey(item.id)) return item;
      first ??= item;
    }
    return first;
  }

  /// 項目 [itemId] を 1 回送り、結果を残して、待っている人に返す。この回をやめる理由を返す（続けるなら null）
  Future<String?> _attempt(String itemId, String uid) async {
    final OutboxItem? item;
    try {
      item = await _queue.markSending(itemId);
    } catch (e) {
      // 状態は変わっていない（待ちのまま）
      debugPrint('[OutboxSender] 項目 $itemId を送信中にできませんでした（この回はやめます）: $e');
      return OutboxFailureReason.unknown;
    }
    // もう待ちでない・無い（飛ばす）
    if (item == null) return null;

    // ここから項目は送信中。どの道でも、届いた・送れなかった・待ちのどれかにする
    if (item.uid != uid || _currentUid() != item.uid) {
      debugPrint('[OutboxSender] 送る前にログインが変わりました（$item は送らずに待ちに戻し、この回はやめます）');
      return _abandon(item, OutboxFailureReason.auth);
    }

    final outcome = await _deliver(item);

    if (_currentUid() != item.uid) {
      // 結果は anon のキー・別のセッションのものかもしれない（拒否・行が無い・0 行）ので使わない
      debugPrint('[OutboxSender] 送ったあとにログインが変わりました'
          '（結果 ${outcome.result.name} は使わず、$item を待ちに戻します）');
      return _abandon(item, OutboxFailureReason.auth);
    }

    switch (outcome.result) {
      case OutboxAttemptResult.delivered:
        try {
          await _queue.complete(item.id);
        } catch (e) {
          debugPrint('[OutboxSender] 届いた $item をキューから消せませんでした'
              '（待ちに戻して送り直します。送り直しても二重にはなりません）: $e');
          return _abandon(item, OutboxFailureReason.unknown);
        }
        debugPrint('[OutboxSender] 届きました: $item');
        _intervalIndex = 0;
        _afterDelivered(item);
        _resolveItem(item.id, outcome);
        return null;

      case OutboxAttemptResult.failed:
        final reason = outcome.reason ?? OutboxFailureReason.invalid;
        try {
          await _queue.markFailed(item.id, reason);
        } catch (e) {
          debugPrint('[OutboxSender] $item を送れなかったにできませんでした（待ちに戻します）: $e');
          return _abandon(item, OutboxFailureReason.unknown);
        }
        debugPrint('[OutboxSender] 送れませんでした（$reason）: $item');
        _resolveItem(item.id, outcome);
        return null;

      case OutboxAttemptResult.retry:
        final reason = outcome.reason ?? OutboxFailureReason.unknown;
        try {
          await _queue.markPending(item.id, reason: reason);
        } catch (e) {
          debugPrint(
              '[OutboxSender] $item を待ちに戻せませんでした（次の回の初めに戻します。この回はやめます）: $e');
          _resolveItem(
            item.id,
            const OutboxAttemptOutcome.retry(OutboxFailureReason.unknown),
          );
          return OutboxFailureReason.unknown;
        }
        debugPrint('[OutboxSender] もう一度送ります（$reason）: $item');
        _resolveItem(item.id, outcome);
        return _continuesRound(reason) ? null : reason;
    }
  }

  /// もう一度の理由 [reason] のあと、この回の次の項目へ進むか（計画上の判断 21）。
  /// server・unknown は進む（その項目だけの失敗かもしれない）。通信の失敗・時間切れ・auth は、ほかの項目も
  /// 同じく通らないのでやめる
  static bool _continuesRound(String reason) =>
      reason == OutboxFailureReason.server ||
      reason == OutboxFailureReason.unknown;

  /// 送信中の項目 [item] を、結果を使わずに待ちに戻し（理由 [reason]）、待っている人に retry（[reason]）で返す。
  /// この回をやめる理由（[reason]）を返す
  Future<String> _abandon(OutboxItem item, String reason) async {
    try {
      await _queue.markPending(item.id, reason: reason);
    } catch (e) {
      debugPrint('[OutboxSender] $item を待ちに戻せませんでした（次の回の初めに戻します）: $e');
    }
    _resolveItem(item.id, OutboxAttemptOutcome.retry(reason));
    return reason;
  }

  // ============================================
  // 送り方
  // ============================================

  /// 送信中の項目 [item] を送り、結果を返す（失敗は [classifyOutboxError] で分ける。例外は投げない）
  Future<OutboxAttemptOutcome> _deliver(OutboxItem item) async {
    try {
      final images = await _uploadPhotos(item);
      await _write(item, images);
      return const OutboxAttemptOutcome.delivered();
    } catch (e) {
      return classifyOutboxError(e);
    }
  }

  /// [item] の写真を上げ、写真の列の値（すべての写真の上げる先。項目の並び）を返す。写真が無い（null）なら null。
  ///
  /// 端末のコピー（local）がキューの状態の写真のフォルダにすべてあることを確かめてから、順に決めたパスへ上げる
  /// （もう上がっていれば成功）。コピーが無ければ、上げずに [FileSystemException]（送れなかった・photoMissing）。
  /// もうストレージにある写真（stored）は上げない
  Future<List<String>?> _uploadPhotos(OutboxItem item) async {
    final photos = item.photos;
    if (photos == null) return null;
    final snapshot = _snapshot;
    if (snapshot.uid != item.uid) {
      throw StateError('写真のフォルダが項目のアカウントのものではありません');
    }
    final uploads = <({File file, String path})>[];
    for (final photo in photos) {
      if (photo is! OutboxLocalPhoto) continue;
      final file = snapshot.photoFile(photo.photoId);
      if (file == null || !await file.exists()) {
        throw FileSystemException(
          '送信キューの写真のコピーがありません',
          file?.path ?? photo.fileName,
        );
      }
      uploads.add((file: file, path: photo.uploadPathFor(item.uid)));
    }
    if (uploads.isNotEmpty) {
      final storage = _ref.read(recordPhotoStorageProvider);
      for (final upload in uploads) {
        await storage.uploadToPath(upload.file, upload.path);
      }
    }
    return [for (final photo in photos) photo.uploadPathFor(item.uid)];
  }

  /// [item] を記録の表へ書く（[images] は写真の列の値。写真が無ければ null）
  Future<void> _write(OutboxItem item, List<String>? images) async {
    switch (item.operation) {
      case OutboxOperation.create:
        final columns = _createColumns(item);
        await _create(item, columns, images);
        if (item.attempts >= 2) {
          // 前の試行が届いていたら、23505 の読み直しで前の行が返る。この回の中身に合わせる（計画上の判断 20）
          await _update(
            item.kind,
            item.recordId,
            _withRecordedAtAndImages(columns, item, images),
          );
        }
      case OutboxOperation.update:
        final changes = _withRecordedAtAndImages(item.values, item, images);
        // 変える列が無ければ、送らずに届いたとする
        if (changes.isEmpty) return;
        await _update(item.kind, item.recordId, changes);
      case OutboxOperation.delete:
        await _delete(item.kind, item.recordId);
    }
  }

  /// 作成の日時。選んだ日時があればそれ、無ければ 1 回目は送らない（サーバーの時刻）、2 回目からは押した時刻
  static DateTime? _createRecordedAt(OutboxItem item) =>
      item.recordedAt ?? (item.attempts >= 2 ? item.pressedAt : null);

  /// 作成で送る列（values から読む。日時・写真を除く）。読めない・作成で送れない列がある（体重・運動。
  /// 食事の推定の列は repository が確かめる）なら [ArgumentError]（送れなかった・invalid。黙って落とさない）
  static Map<String, Object?> _createColumns(OutboxItem item) {
    final values = item.values;
    switch (item.kind) {
      case RecordKind.weight:
        _requireOnlyKeys(values, const {'weight', 'notes'});
        return {
          'weight': _requiredDouble(values, 'weight'),
          'notes': _optionalString(values, 'notes'),
        };
      case RecordKind.meal:
        return {
          'meal_type': _requiredString(values, 'meal_type'),
          'notes': _optionalString(values, 'notes'),
          // 推定の列（mealEstimationColumns の結果）。推定の列でないキーは repository が ArgumentError にする
          for (final entry in values.entries)
            if (entry.key != 'meal_type' && entry.key != 'notes')
              entry.key: entry.value,
        };
      case RecordKind.exercise:
        _requireOnlyKeys(
          values,
          const {'exercise_type', 'memo', 'duration', 'calories'},
        );
        return {
          'exercise_type': _requiredString(values, 'exercise_type'),
          'memo': _optionalString(values, 'memo'),
          'duration': _optionalInt(values, 'duration'),
          'calories': _optionalDouble(values, 'calories'),
        };
    }
  }

  /// [columns] に、日時（項目に recordedAt があれば recorded_at）と写真の列（[images] が null でなければ images。
  /// 空なら null）を足す
  static Map<String, Object?> _withRecordedAtAndImages(
    Map<String, Object?> columns,
    OutboxItem item,
    List<String>? images,
  ) {
    final recordedAt = item.recordedAt;
    return {
      ...columns,
      if (recordedAt != null) 'recorded_at': recordedAt,
      if (images != null) 'images': images.isEmpty ? null : images,
    };
  }

  Future<void> _create(
    OutboxItem item,
    Map<String, Object?> columns,
    List<String>? images,
  ) async {
    final recordedAt = _createRecordedAt(item);
    switch (item.kind) {
      case RecordKind.weight:
        await _ref.read(weightRepositoryProvider).createWeightRecord(
              id: item.recordId,
              clientId: item.clientId,
              weight: columns['weight']! as double,
              notes: columns['notes'] as String?,
              recordedAt: recordedAt,
            );
      case RecordKind.meal:
        final estimate = <String, dynamic>{
          for (final entry in columns.entries)
            if (entry.key != 'meal_type' && entry.key != 'notes')
              entry.key: entry.value,
        };
        await _ref.read(mealRepositoryProvider).createMealRecord(
              id: item.recordId,
              clientId: item.clientId,
              mealType: columns['meal_type']! as String,
              notes: columns['notes'] as String?,
              images: images == null || images.isEmpty ? null : images,
              estimateColumns: estimate.isEmpty ? null : estimate,
              recordedAt: recordedAt,
            );
      case RecordKind.exercise:
        await _ref.read(exerciseRepositoryProvider).createExerciseRecord(
              id: item.recordId,
              clientId: item.clientId,
              exerciseType: columns['exercise_type']! as String,
              memo: columns['memo'] as String?,
              duration: columns['duration'] as int?,
              calories: columns['calories'] as double?,
              recordedAt: recordedAt,
            );
    }
  }

  Future<void> _update(
    RecordKind kind,
    String recordId,
    Map<String, Object?> changes,
  ) async {
    switch (kind) {
      case RecordKind.weight:
        await _ref
            .read(weightRepositoryProvider)
            .updateWeightRecordColumns(recordId, changes);
      case RecordKind.meal:
        await _ref
            .read(mealRepositoryProvider)
            .updateMealRecordColumns(recordId, changes);
      case RecordKind.exercise:
        await _ref
            .read(exerciseRepositoryProvider)
            .updateExerciseRecordColumns(recordId, changes);
    }
  }

  Future<void> _delete(RecordKind kind, String recordId) async {
    switch (kind) {
      case RecordKind.weight:
        await _ref.read(weightRepositoryProvider).deleteWeightRecord(recordId);
      case RecordKind.meal:
        await _ref.read(mealRepositoryProvider).deleteMealRecord(recordId);
      case RecordKind.exercise:
        await _ref
            .read(exerciseRepositoryProvider)
            .deleteExerciseRecord(recordId);
    }
  }

  // ============================================
  // 届いたあと
  // ============================================

  /// 届いて complete したあと: その種類の記録を読み直し、リマインダーを予約し直し（待たない）、
  /// deleteOnSuccess をストレージから消してみる（待たない）
  void _afterDelivered(OutboxItem item) {
    if (_disposed) return;
    try {
      reloadRecordProviders(_ref, item.kind);
    } catch (e) {
      debugPrint('[OutboxSender] 記録を読み直せませんでした: $e');
    }
    try {
      final sync = _ref.read(recordReminderSyncProvider);
      unawaited(
        _quietly(
          () => sync.refresh(reason: reminderRefreshReason),
          'リマインダーを予約し直せませんでした',
        ),
      );
    } catch (e) {
      debugPrint('[OutboxSender] リマインダーを予約し直せませんでした: $e');
    }
    try {
      _deleteReleasedUploads(item);
    } catch (e) {
      debugPrint('[OutboxSender] 記録から外した写真を消せませんでした: $e');
    }
  }

  /// 届いた [item] の deleteOnSuccess（記録から外した写真）をストレージから消してみる（待たない。消えなければ残る）。
  /// [item] とまだキューにある項目の写真が使うパスは消さない
  void _deleteReleasedUploads(OutboxItem item) {
    if (item.deleteOnSuccess.isEmpty) return;
    final inUse = <String>{
      for (final photo in item.photos ?? const <OutboxPhoto>[])
        photo.uploadPathFor(item.uid),
      for (final other in _snapshot.items)
        for (final photo in other.photos ?? const <OutboxPhoto>[])
          photo.uploadPathFor(other.uid),
    };
    final paths = [
      for (final path in item.deleteOnSuccess)
        if (!inUse.contains(path)) path,
    ];
    if (paths.isEmpty) return;
    final storage = _ref.read(recordPhotoStorageProvider);
    for (final path in paths) {
      unawaited(
        _quietly(() => storage.delete(path), '写真 $path を消せませんでした'),
      );
    }
  }

  /// [action] を走らせ、失敗はログに出すだけにする
  static Future<void> _quietly(
    Future<void> Function() action,
    String message,
  ) async {
    try {
      await action();
    } catch (e) {
      debugPrint('[OutboxSender] $message: $e');
    }
  }

  // ============================================
  // attemptSoon で待っている人
  // ============================================

  /// 項目 [itemId] を待っている人（どの回の終わりで返す人も）に [outcome] を返す
  void _resolveItem(String itemId, OutboxAttemptOutcome outcome) {
    final waiters = _waiters.remove(itemId);
    if (waiters == null) return;
    for (final waiter in waiters) {
      waiter.complete(outcome);
    }
  }

  /// 待っている人すべてに [outcome] を返す
  void _resolveAll(OutboxAttemptOutcome outcome) {
    final waiters = [for (final list in _waiters.values) ...list];
    _waiters.clear();
    for (final waiter in waiters) {
      waiter.complete(outcome);
    }
  }

  /// 回 [round] の終わり: この回までに頼まれ、まだ返していない人に返す（その回でその項目を試さなかった）。
  /// [uid] はその回のアカウント（分からなければ null）、[stopReason] はその回をやめた理由
  void _settleWaiters(int round, String? uid, String? stopReason) {
    if (_waiters.isEmpty) return;
    OutboxSnapshot? snapshot;
    if (!_disposed) {
      try {
        snapshot = _snapshot;
      } catch (e) {
        debugPrint('[OutboxSender] キューの状態を読めませんでした: $e');
      }
    }
    for (final itemId in _waiters.keys.toList()) {
      final waiters = _waiters[itemId]!;
      final settled = [
        for (final waiter in waiters)
          if (waiter.round <= round) waiter,
      ];
      if (settled.isEmpty) continue;
      waiters.removeWhere((waiter) => waiter.round <= round);
      if (waiters.isEmpty) _waiters.remove(itemId);
      final outcome = _outcomeWithoutAttempt(itemId, uid, stopReason, snapshot);
      for (final waiter in settled) {
        waiter.complete(outcome);
      }
    }
  }

  /// その回で試さなかった項目 [itemId] の、attemptSoon の結果（[stopReason] はその回をやめた理由）。
  ///
  /// その回のアカウントの読み込み済みのキューで見る: 項目が無い → delivered、送れなかった → failed（その理由）、
  /// ほか → retry（回をやめた理由、無ければ最後の理由）。キューが見られない（アカウントが違う・読み込めていない）→
  /// retry（回をやめた理由、無ければ auth）
  static OutboxAttemptOutcome _outcomeWithoutAttempt(
    String itemId,
    String? uid,
    String? stopReason,
    OutboxSnapshot? snapshot,
  ) {
    if (snapshot == null ||
        uid == null ||
        snapshot.uid != uid ||
        !snapshot.loaded) {
      return OutboxAttemptOutcome.retry(stopReason ?? OutboxFailureReason.auth);
    }
    for (final item in snapshot.items) {
      if (item.id != itemId) continue;
      return item.state == OutboxState.failed
          ? OutboxAttemptOutcome.failed(
              item.lastReason ?? OutboxFailureReason.invalid)
          : OutboxAttemptOutcome.retry(
              stopReason ?? item.lastReason ?? OutboxFailureReason.unknown);
    }
    return const OutboxAttemptOutcome.delivered();
  }

  // ============================================
  // 間隔のタイマー
  // ============================================

  /// 間隔を最初の段に戻す（掛かっているタイマーは止める。次の回の終わりに掛け直す）
  void _restartIntervals() {
    _intervalIndex = 0;
    _cancelTimer();
  }

  /// 回の終わり: 未送信（待ち・送信中）が残っていて前面なら、今の段のタイマーを掛けて段を 1 つ進める。
  /// 残っていなければ段を最初に戻す。例外は投げない
  void _scheduleRetry() {
    if (_disposed || !_started) return;
    final bool unsent;
    try {
      final snapshot = _snapshot;
      unsent = snapshot.uid != null &&
          (!snapshot.loaded ||
              snapshot.items.any((item) => item.state != OutboxState.failed));
    } catch (e) {
      debugPrint('[OutboxSender] キューの状態を読めませんでした（タイマーは掛けません）: $e');
      return;
    }
    if (!unsent) {
      _intervalIndex = 0;
      return;
    }
    if (!_foreground) return;
    final index = math.min(_intervalIndex, _intervals.length - 1);
    _intervalIndex = math.min(index + 1, _intervals.length - 1);
    _cancelTimer();
    late final Timer timer;
    timer = _createTimer(_intervals[index], () {
      if (!identical(_timer, timer)) return;
      _timer = null;
      if (_disposed || !_started || !_foreground) return;
      unawaited(_requestRound());
    });
    _timer = timer;
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  // ============================================
  // 小さな部品
  // ============================================

  OutboxQueue get _queue => _ref.read(outboxQueueProvider.notifier);

  OutboxSnapshot get _snapshot => _ref.read(outboxQueueProvider);

  void _dispose() {
    _disposed = true;
    _started = false;
    _epoch++;
    _cancelTimer();
    _resolveAll(const OutboxAttemptOutcome.retry(OutboxFailureReason.auth));
  }
}

/// attemptSoon で待っている人（[round] の回の終わりまでに返す）
class _Waiter {
  _Waiter(this.round);

  final int round;
  final _completer = Completer<OutboxAttemptOutcome>();

  Future<OutboxAttemptOutcome> get future => _completer.future;

  void complete(OutboxAttemptOutcome outcome) {
    if (!_completer.isCompleted) _completer.complete(outcome);
  }
}

// ============================================
// values の読み取り（読めなければ ArgumentError。送る前に分かる誤りなので送れなかった・invalid）。
// メッセージに値は出さない（ログに記録の中身を残さない）
// ============================================

/// [values] のキーが [allowed] のどれかであること
void _requireOnlyKeys(Map<String, Object?> values, Set<String> allowed) {
  for (final key in values.keys) {
    if (!allowed.contains(key)) {
      throw ArgumentError('values に作成で送れない列 $key があります');
    }
  }
}

double _requiredDouble(Map<String, Object?> values, String key) {
  final value = values[key];
  if (value is num && value.isFinite) return value.toDouble();
  throw ArgumentError('values の $key が数ではありません');
}

double? _optionalDouble(Map<String, Object?> values, String key) {
  final value = values[key];
  if (value == null) return null;
  if (value is num && value.isFinite) return value.toDouble();
  throw ArgumentError('values の $key が数ではありません');
}

int? _optionalInt(Map<String, Object?> values, String key) {
  final value = values[key];
  if (value == null) return null;
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.roundToDouble()) {
    return value.toInt();
  }
  throw ArgumentError('values の $key が整数ではありません');
}

String _requiredString(Map<String, Object?> values, String key) {
  final value = values[key];
  if (value is String && value.isNotEmpty) return value;
  throw ArgumentError('values の $key がありません');
}

String? _optionalString(Map<String, Object?> values, String key) {
  final value = values[key];
  if (value == null) return null;
  if (value is String) return value;
  throw ArgumentError('values の $key が文字列ではありません');
}
