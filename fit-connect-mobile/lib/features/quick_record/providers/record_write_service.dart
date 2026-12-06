import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/messages/providers/message_sent_effects.dart';
import 'package:fit_connect_mobile/features/messages/providers/messages_provider.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_reload.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';

part 'record_write_service.g.dart';

/// 記録のシートの作成・編集・削除で、送信キューの項目の 1 回目の結果を待つ長さ（フェーズ10.4 計画上の判断 17。
/// 写真があっても同じ）。過ぎたら「送信待ち」を返してシートを閉じさせる（送信は打ち切らずに続ける）
const Duration recordQueueWait = Duration(seconds: 5);

/// 記録タブの記録のシートの保存・送信（アプリで1つ。フェーズ10.2 設計 §5、フェーズ10.4 設計 D2）。
///
/// 記録タブのページは作り直されるので、画面の外の処理（キューに入れる・送る・リマインダーの予約し直し）は、
/// ページの WidgetRef でなく、この keepAlive の provider の Ref で行う
@Riverpod(keepAlive: true)
RecordWriteService recordWriteService(Ref ref) => RecordWriteService(ref);

/// 項目のアカウント（キューの uid）と顧客（記録の client_id）
typedef _Target = ({String uid, String clientId});

/// 記録の作成・編集・削除と「トレーナーにも送る」（記録のシートから呼ぶ）。
///
/// 作成・編集・削除（フェーズ10.4。送信キュー〈Outbox〉に通す）:
/// 1. 項目を作る（項目の id は新しい UUID v4、アカウントはキューの uid、顧客は今の顧客、押した時刻は今〈UTC〉）。
///    食事の写真は、キューの [OutboxQueue.addPhoto] で項目の写真にする（選んだ写真は端末へコピーする）
/// 2. キューに入れる（[OutboxQueue.enqueue]。送る前に端末のファイルに書く。同じ記録の前の項目にはまとめる）。
///    失敗（端末に書けない [OutboxStorageException]・ログインが変わった [StateError]）はそのまま投げる
/// 3. リマインダーを予約し直す（[queuedReminderReason]。待たない）
/// 4. 送るものが無ければ（送信待ちの作成と削除が消し合った）届いたとする
/// 5. 送る係に、この項目を先に試させ（[OutboxSender.attemptSoon]）、[queueWait] まで待つ:
///    - 届いた → [RecordSubmitOutcome.delivered]（今までどおり閉じて「記録しました」など）
///    - もう一度・待つ長さを過ぎた → [RecordSubmitOutcome.queued]（閉じて「送信待ちにしました」。送信は続く）
///    - 送れなかった（拒否など）→ 今回足した項目なら捨て、前からある項目にまとめたなら「送れませんでした」で残し
///      （計画上の判断 3）、元の例外をそのまま投げる（シートは [recordWriteFailureText] で中に出し、入力を残す）
///
/// 届いたあとの読み直し・リマインダー・記録から外した写真の削除は、送る係が行う（ここではしない）。
/// ログインしていない・顧客が分からないときは、キューに入れずに [StateError]。
///
/// 「トレーナーにも送る」（[sendToTrainer]）は 10.2 のまま（キューに通さない）:
/// 記録はサーバー（parse-message-tags）が作るので、送れたあとの処理（[runMessageSentEffects]）を動かし、
/// [refreshDelay] のあとに読み直す。失敗はそのまま投げる（拒否は [recordWriteRejectionOf] で見分けられる）。
///
/// 依存（キュー・送る係・メッセージの repository・ログイン・顧客とトレーナーの id）は、使うときに読む
/// （keepAlive の中で watch しない）。画面のテストでは、`implements` した偽物に差し替える
/// （`recordWriteServiceProvider.overrideWithValue`）
class RecordWriteService {
  /// [refreshDelay] は、テストで遅れた読み直しを待たないためのもの（省略時は [defaultRefreshDelay]）。
  /// [queueWait] は、送信キューの項目の 1 回目の結果を待つ長さ（省略時は [recordQueueWait]。テストでは短くする）。
  /// [now] は今の時刻を返す関数（省略時は [DateTime.now]。押した時刻・キューに入れた時刻になる）
  RecordWriteService(
    this._ref, {
    this.refreshDelay = defaultRefreshDelay,
    this.queueWait = recordQueueWait,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now {
    _ref.onDispose(_dispose);
  }

  /// 「トレーナーにも送る」で送れたあと、記録を読み直すまで待つ長さの既定（設計 §11 の 4）。
  /// 記録はサーバーが送信の webhook のあとで作るので、送った直後に読んでもまだ無い
  static const defaultRefreshDelay = Duration(seconds: 3);

  /// キューに入れたあとにリマインダーを予約し直すときの理由（ログに出る。届いたあとは送る係が record_saved で）
  static const queuedReminderReason = 'record_queued';

  /// シートの中で送れなかった（拒否など）あとに予約し直すときの理由（送信待ちでなくなった作成を、
  /// 記録済みとして数えないように。計画に足した判断）
  static const rejectedReminderReason = 'record_rejected';

  static const _uuid = Uuid();

  final Ref _ref;

  /// 「トレーナーにも送る」で送れたあと、その種類の記録を読み直すまで待つ長さ
  final Duration refreshDelay;

  /// 作成・編集・削除で、送信キューの項目の 1 回目の結果を待つ長さ
  final Duration queueWait;

  final DateTime Function() _now;

  /// 送れたメッセージの id。送れたあとの処理（リマインダー・記録の連続の先取り・遅れた読み直し）を、
  /// 1 通につき 1 回だけにするために覚えておく（PaginatedMessages と同じ考え）
  final _handledSentIds = <String>{};

  /// 待っている遅れた読み直し（provider が破棄されたら止める）
  final _delayedReloads = <Timer>{};

  /// provider が破棄されたか（このあとは読み直す先が無いので、送れたあとの処理をしない）
  bool _disposed = false;

  // ============================================
  // 作成（直接記録。source = 'manual'）
  // ============================================

  /// 体重を直接記録する。
  ///
  /// [id] は端末で決めた記録の id（UUID v4。同じ入力の送り直しは同じ id。届いていた前の試行の行が成功になる）。
  /// [recordedAt] が null なら「今」（1 回目は日時を送らずサーバーの時刻、送り直しからは押した時刻。設計 D3）
  Future<RecordSubmitOutcome> createWeight({
    required String id,
    required WeightDraft draft,
    DateTime? recordedAt,
  }) async {
    final pressedAt = _now();
    final target = await _target();
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: RecordKind.weight,
      operation: OutboxOperation.create,
      recordId: id,
      values: {'weight': draft.weightKg, 'notes': draft.note},
      recordedAt: recordedAt,
    ));
  }

  /// 食事を直接記録する。
  ///
  /// [photos] は写真（画面の順。記録に入れる、もうストレージにある写真は stored、選んだ写真は file）。
  /// 無ければ写真の列は null。[estimateColumns] は AI で推定したときの列（`mealEstimationColumns` の結果）。
  /// null なら推定の列は 1 つも送らない（estimated_by_ai などは DB の既定のまま）。
  /// [id]・[recordedAt] は [createWeight] と同じ。写真をコピーできなければ [OutboxStorageException]
  Future<RecordSubmitOutcome> createMeal({
    required String id,
    required MealDraft draft,
    List<OutboxPhotoInput> photos = const [],
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  }) async {
    final pressedAt = _now();
    final target = await _target();
    final outboxPhotos = await _addPhotos(photos);
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: RecordKind.meal,
      operation: OutboxOperation.create,
      recordId: id,
      // 区分・内容は下書きの値が勝つ（推定の列に同じ名前は無い）
      values: {
        ...?estimateColumns,
        'meal_type': draft.mealType,
        'notes': draft.content,
      },
      recordedAt: recordedAt,
      photos: outboxPhotos.isEmpty ? null : outboxPhotos,
    ));
  }

  /// 運動を直接記録する（時間は分、消費カロリーは kcal）。
  /// [id]・[recordedAt] は [createWeight] と同じ
  Future<RecordSubmitOutcome> createExercise({
    required String id,
    required ExerciseDraft draft,
    DateTime? recordedAt,
  }) async {
    final pressedAt = _now();
    final target = await _target();
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: RecordKind.exercise,
      operation: OutboxOperation.create,
      recordId: id,
      values: {
        'exercise_type': draft.exerciseType,
        'memo': draft.content,
        'duration': draft.minutes,
        // 消費カロリーの列は小数（numeric）
        'calories': draft.kcal?.toDouble(),
      },
      recordedAt: recordedAt,
    ));
  }

  // ============================================
  // 更新（直接記録の編集）。元の行と下書きを比べ、変えた列だけを項目の values に入れる。空にした項目は null。
  // 元の行の文字は下書きと同じ形に読んで比べる（前後の空白を除き、空なら null）。
  // 日時・写真は values に入れず、項目の recordedAt・photos に入れる。
  // 変えたものが無ければ、キューに入れずに届いたとする
  // ============================================

  /// 体重の記録を直す（体重・ひとこと・日時）。
  /// [recordedAt] が null、または元の日時と同じ時刻なら、日時は変えない
  Future<RecordSubmitOutcome> updateWeight({
    required WeightRecord original,
    required WeightDraft draft,
    DateTime? recordedAt,
  }) async {
    final pressedAt = _now();
    final before = WeightDraft(weightKg: original.weight, note: original.notes);
    final changes = <String, Object?>{
      if (draft.weightKg != before.weightKg) 'weight': draft.weightKg,
      if (draft.note != before.note) 'notes': draft.note,
    };
    final changedAt = _changedRecordedAt(original.recordedAt, recordedAt);
    if (changes.isEmpty && changedAt == null) {
      return RecordSubmitOutcome.delivered;
    }

    final target = await _target();
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: RecordKind.weight,
      operation: OutboxOperation.update,
      recordId: original.id,
      values: changes,
      recordedAt: changedAt,
    ));
  }

  /// 食事の記録を直す（区分・内容・写真・日時。AI の推定の値は直さない）。
  ///
  /// [photos] は直したあとの写真（画面の順。記録に入っている写真は stored、足した写真は file）。
  /// 写真は、項目の写真の上げる先の並びを元の行の写真と比べる（元の行の null と空の配列は同じ。並びが違うだけでも変更）。
  /// 同じなら写真は変えない。違えば項目に写真の並びを入れ（すべて外したら空）、元にあって今は無い写真を、
  /// 届いたあとにストレージから消す（deleteOnSuccess）。[recordedAt] は [updateWeight] と同じ。
  /// 写真をコピーできなければ [OutboxStorageException]
  Future<RecordSubmitOutcome> updateMeal({
    required MealRecord original,
    required MealDraft draft,
    required List<OutboxPhotoInput> photos,
    DateTime? recordedAt,
  }) async {
    final pressedAt = _now();
    final before =
        MealDraft(mealType: original.mealType, content: original.notes);
    final changes = <String, Object?>{
      if (draft.mealType != before.mealType) 'meal_type': draft.mealType,
      if (draft.content != before.content) 'notes': draft.content,
    };
    final changedAt = _changedRecordedAt(original.recordedAt, recordedAt);
    final originalImages = original.images ?? const <String>[];
    // 写真がストレージにある元の写真のまま（同じ並び）で、ほかも変えていなければ、キューを読まずに終える
    if (changes.isEmpty &&
        changedAt == null &&
        _isSameStoredPhotos(photos, originalImages)) {
      return RecordSubmitOutcome.delivered;
    }

    final target = await _target();
    final outboxPhotos = await _addPhotos(photos);
    final paths = [
      for (final photo in outboxPhotos) photo.uploadPathFor(target.uid),
    ];
    // 送信待ちの写真のコピーをシートに出したもの（file）も、上げる先が同じなら変えていない
    final photosChanged = !listEquals(originalImages, paths);
    if (changes.isEmpty && changedAt == null && !photosChanged) {
      return RecordSubmitOutcome.delivered;
    }
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: RecordKind.meal,
      operation: OutboxOperation.update,
      recordId: original.id,
      values: changes,
      recordedAt: changedAt,
      photos: photosChanged ? outboxPhotos : null,
      deleteOnSuccess: photosChanged
          ? [
              for (final path in originalImages)
                if (!paths.contains(path)) path,
            ]
          : const [],
    ));
  }

  /// 運動の記録を直す（種類・内容・時間・消費カロリー・日時）。
  /// 下書きに無い列（距離・写真）は入れない。[recordedAt] は [updateWeight] と同じ
  Future<RecordSubmitOutcome> updateExercise({
    required ExerciseRecord original,
    required ExerciseDraft draft,
    DateTime? recordedAt,
  }) async {
    final pressedAt = _now();
    final before = ExerciseDraft(
      exerciseType: original.exerciseType,
      content: original.memo,
      minutes: original.duration,
    );
    // 消費カロリーの列は小数（numeric）なので、下書きの整数を小数にして比べる・入れる
    final calories = draft.kcal?.toDouble();
    final changes = <String, Object?>{
      if (draft.exerciseType != before.exerciseType)
        'exercise_type': draft.exerciseType,
      if (draft.content != before.content) 'memo': draft.content,
      if (draft.minutes != before.minutes) 'duration': draft.minutes,
      if (calories != original.calories) 'calories': calories,
    };
    final changedAt = _changedRecordedAt(original.recordedAt, recordedAt);
    if (changes.isEmpty && changedAt == null) {
      return RecordSubmitOutcome.delivered;
    }

    final target = await _target();
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: RecordKind.exercise,
      operation: OutboxOperation.update,
      recordId: original.id,
      values: changes,
      recordedAt: changedAt,
    ));
  }

  // ============================================
  // 削除
  // ============================================

  /// [kind] の記録 [id] を消す（もう無い行でも成功）。[imagePaths]（食事の記録の写真）は、
  /// 届いたあとにストレージから消す（deleteOnSuccess）。
  /// 送信待ちの作成（まだ届いていない）を消すと、キューの中で消し合い、何も送らずに届いたとする
  Future<RecordSubmitOutcome> deleteRecord({
    required RecordKind kind,
    required String id,
    List<String> imagePaths = const [],
  }) async {
    final pressedAt = _now();
    final target = await _target();
    return _submit(_newItem(
      target,
      pressedAt: pressedAt,
      kind: kind,
      operation: OutboxOperation.delete,
      recordId: id,
      deleteOnSuccess: [...imagePaths.toSet()],
    ));
  }

  // ============================================
  // トレーナーにも送る（タグ付きのメッセージ。記録はサーバーが作る）
  // ============================================

  /// [text] をタグ [tags] 付きのメッセージで担当のトレーナーへ送る（8.9 の送信と同じ）。
  ///
  /// [text]・[tags] は呼ぶ側が下書きから作る（`weightTagText` と `weightMessageTags` など。本文から推し量らない）。
  /// [messageId] は端末で決めたメッセージの id（記録の id とは別。同じ入力の送り直しは同じ id で、
  /// 届いていた前の試行の行が成功になる）。[imagePaths] は上げ終えた写真のバケット相対パス（無ければ null で送る）、
  /// [metadata] は AI の推定（`mealEstimationMetadata` の結果）。
  /// 送れたら、送れたあとの処理（[runMessageSentEffects]。リマインダーの推定・記録の連続の先取り）を動かし、
  /// [refreshDelay] のあとに [kind] の記録と記録の連続を読み直す（リマインダーは送れたあとの処理が予約し直す）。
  /// 同じメッセージで 2 回目に送れたとき（送り直しで既存の行が返った）は、もう動かさない。
  /// ログインしていない・担当のトレーナーが分からないときは、送らずに [StateError]
  Future<void> sendToTrainer({
    required String messageId,
    required RecordKind kind,
    required String text,
    required List<String> tags,
    List<String>? imagePaths,
    Map<String, dynamic>? metadata,
  }) async {
    final user = _ref.read(authNotifierProvider).valueOrNull;
    if (user == null) {
      throw StateError('ログインしていないので、トレーナーに送れません');
    }
    final trainerId = _ref.read(currentTrainerIdProvider);
    if (trainerId == null) {
      throw StateError('担当のトレーナーが分からないので、送れません');
    }

    final sent = await _ref.read(messageRepositoryProvider).sendMessage(
          id: messageId,
          senderId: user.id,
          receiverId: trainerId,
          senderType: 'client',
          receiverType: 'trainer',
          content: text,
          imageUrls: imagePaths == null || imagePaths.isEmpty
              ? null
              : List.of(imagePaths),
          tags: tags,
          metadata: metadata,
        );

    if (_disposed || !_handledSentIds.add(sent.id)) return;
    // 日付はサーバーが付けた送信時刻（messages.created_at）で決める
    runMessageSentEffects(_ref, tags: tags, createdAt: sent.createdAt);
    _scheduleReload(kind);
  }

  // ============================================
  // 送信キュー
  // ============================================

  OutboxQueue get _queue => _ref.read(outboxQueueProvider.notifier);

  /// 項目のアカウントと顧客。顧客が分からない・ログインしていない（キューの uid が無い）なら、
  /// キューに入れずに [StateError]。キューを読み込めなければ [OutboxStorageException]
  Future<_Target> _target() async {
    final clientId = _requireClientId();
    final snapshot = await _queue.whenLoaded();
    final uid = snapshot.uid;
    if (uid == null) {
      throw StateError('ログインしていないので、記録できません');
    }
    return (uid: uid, clientId: clientId);
  }

  /// シートの写真 [inputs] を、項目に入れる写真にする（画面の順。選んだ写真は端末へコピーする）。
  /// コピーできなければ [OutboxStorageException]（コピーし終えた分は、次の読み込みの掃除で消える）
  Future<List<OutboxPhoto>> _addPhotos(List<OutboxPhotoInput> inputs) async {
    if (inputs.isEmpty) return const [];
    final queue = _queue;
    return [for (final input in inputs) await queue.addPhoto(input)];
  }

  /// 新しい項目（id は新しい UUID v4、キューに入れた時刻は今）
  OutboxItem _newItem(
    _Target target, {
    required DateTime pressedAt,
    required RecordKind kind,
    required OutboxOperation operation,
    required String recordId,
    Map<String, Object?> values = const {},
    DateTime? recordedAt,
    List<OutboxPhoto>? photos,
    List<String> deleteOnSuccess = const [],
  }) =>
      OutboxItem(
        id: _uuid.v4(),
        uid: target.uid,
        clientId: target.clientId,
        kind: kind,
        operation: operation,
        recordId: recordId,
        values: values,
        recordedAt: recordedAt,
        pressedAt: pressedAt,
        photos: photos,
        deleteOnSuccess: deleteOnSuccess,
        queuedAt: _now(),
      );

  /// [item] をキューに入れ、この項目の 1 回目の結果を [queueWait] まで待つ（このクラスの説明の 2〜5）
  Future<RecordSubmitOutcome> _submit(OutboxItem item) async {
    final enqueued = await _queue.enqueue(item);
    _refreshReminders(queuedReminderReason);
    final itemId = enqueued.itemId;
    if (itemId == null) return RecordSubmitOutcome.delivered;

    final outcome = await _firstAttempt(itemId);
    if (outcome == null) return RecordSubmitOutcome.queued;
    if (outcome.result == OutboxAttemptResult.failed) {
      await _afterRejected(
        itemId,
        mergedIntoExisting: enqueued.mergedIntoExisting,
      );
      throw outcome.error ?? StateError('記録を送れませんでした（${outcome.reason}）');
    }
    return outcome.result == OutboxAttemptResult.delivered
        ? RecordSubmitOutcome.delivered
        : RecordSubmitOutcome.queued;
  }

  /// 送る係に項目 [itemId] を先に試させ、その 1 回の結果を [queueWait] まで待つ。
  /// 過ぎたら null（送る係はそのまま送り続ける。結果は項目の状態に残る）
  Future<OutboxAttemptOutcome?> _firstAttempt(String itemId) => _ref
      .read(outboxSenderProvider)
      .attemptSoon(itemId)
      .then<OutboxAttemptOutcome?>((outcome) => outcome)
      .timeout(queueWait, onTimeout: () => null);

  /// シートの中で送れなかった（拒否など）あと: 今回足した項目なら捨てる（[mergedIntoExisting] が false。
  /// 10.2 と同じく、閉じれば何も残らない）。前からある項目にまとめたなら「送れませんでした」のまま残す
  /// （計画上の判断 3）。捨てられなくても（端末の保存の失敗）、シートには拒否を出す（項目は送れなかったで残り、
  /// 記録のタブから消せる）。そのあとリマインダーを予約し直す（待たない）
  Future<void> _afterRejected(
    String itemId, {
    required bool mergedIntoExisting,
  }) async {
    if (!mergedIntoExisting) {
      try {
        await _queue.discard(itemId);
      } catch (e) {
        debugPrint('[RecordWriteService] 送れなかった項目 $itemId を捨てられませんでした'
            '（送れなかったで残ります）: $e');
      }
    }
    _refreshReminders(rejectedReminderReason);
  }

  /// リマインダーを予約し直す（待たない。失敗はログに出すだけ）
  void _refreshReminders(String reason) {
    if (_disposed) return;
    try {
      unawaited(_ref.read(recordReminderSyncProvider).refresh(reason: reason));
    } catch (e) {
      debugPrint('[RecordWriteService] リマインダーを予約し直せませんでした: $e');
    }
  }

  // ============================================
  // 送れたあとの読み直し（トレーナーにも送る）
  // ============================================

  /// [refreshDelay] のあとに [kind] の記録を読み直す（送ったあと。サーバーが記録を作るのを待つ）
  void _scheduleReload(RecordKind kind) {
    late final Timer timer;
    timer = Timer(refreshDelay, () {
      _delayedReloads.remove(timer);
      if (!_disposed) reloadRecordProviders(_ref, kind);
    });
    _delayedReloads.add(timer);
  }

  void _dispose() {
    _disposed = true;
    for (final timer in _delayedReloads) {
      timer.cancel();
    }
    _delayedReloads.clear();
  }

  // ============================================
  // 小さな部品
  // ============================================

  /// 今の顧客の id（記録の client_id）。分からなければ [StateError]
  String _requireClientId() {
    final clientId = _ref.read(currentClientIdProvider);
    if (clientId == null) {
      throw StateError('顧客が分からないので、記録できません');
    }
    return clientId;
  }

  /// [photos] が、もうストレージにある写真だけで、そのパスの並びが [paths] と同じか
  static bool _isSameStoredPhotos(
    List<OutboxPhotoInput> photos,
    List<String> paths,
  ) {
    if (photos.length != paths.length) return false;
    for (var i = 0; i < photos.length; i++) {
      final photo = photos[i];
      if (photo is! OutboxStoredPhotoInput || photo.path != paths[i]) {
        return false;
      }
    }
    return true;
  }

  /// 日時を変えたときの値（[next] が null、または [original] と同じ時刻なら null）
  static DateTime? _changedRecordedAt(DateTime original, DateTime? next) =>
      next == null || next.isAtSameMomentAs(original) ? null : next;
}
