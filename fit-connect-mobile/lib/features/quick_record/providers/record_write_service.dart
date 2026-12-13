import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/messages/providers/message_sent_effects.dart';
import 'package:fit_connect_mobile/features/messages/providers/messages_provider.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';

part 'record_write_service.g.dart';

/// 記録タブの記録のシートの保存・送信（アプリで1つ。フェーズ10.2 設計 §5）。
///
/// 記録タブのページは作り直されるので、画面の外の処理（保存・送信・保存のあとの読み直し・
/// リマインダーの予約し直し）は、ページの WidgetRef でなく、この keepAlive の provider の Ref で行う
@Riverpod(keepAlive: true)
RecordWriteService recordWriteService(Ref ref) => RecordWriteService(ref);

/// 記録の作成・更新・削除と「トレーナーにも送る」（記録のシートから呼ぶ）。
///
/// - 失敗（通信の失敗・時間切れ・DB の書き込みのガードの拒否・顧客が分からないなど）は、変えずにそのまま投げる。
///   画面は [recordWriteRejectionOf] で拒否かどうかを見分けて知らせ、入力を残す。
///   失敗したときは、保存のあとの処理も写真の削除もしない
/// - 保存のあと（作成・更新・削除が通ったとき）は、その種類の記録を読む provider（family はまるごと）と
///   記録の連続を読み直し、リマインダーを予約し直す（記録は DB にもう入っているので、タグからの推定は要らない）
/// - 「トレーナーにも送る」は、記録をサーバー（parse-message-tags）が作るので、送れたあとの処理
///   （[runMessageSentEffects]）を動かし、[refreshDelay] のあとに読み直す
///
/// 依存（repository・写真の保存・ログイン・顧客とトレーナーの id）は、使うときに読む（keepAlive の中で watch しない）。
/// 画面のテストでは、`implements` した偽物に差し替える（`recordWriteServiceProvider.overrideWithValue`）
class RecordWriteService {
  /// [refreshDelay] は、テストで遅れた読み直しを待たないためのもの（省略時は [defaultRefreshDelay]）
  RecordWriteService(this._ref, {this.refreshDelay = defaultRefreshDelay}) {
    _ref.onDispose(_dispose);
  }

  /// 「トレーナーにも送る」で送れたあと、記録を読み直すまで待つ長さの既定（設計 §11 の 4）。
  /// 記録はサーバーが送信の webhook のあとで作るので、送った直後に読んでもまだ無い
  static const defaultRefreshDelay = Duration(seconds: 3);

  /// 保存のあとにリマインダーを予約し直すときの理由（ログに出る）
  static const reminderRefreshReason = 'record_saved';

  final Ref _ref;

  /// 「トレーナーにも送る」で送れたあと、その種類の記録を読み直すまで待つ長さ
  final Duration refreshDelay;

  /// 送れたメッセージの id。送れたあとの処理（リマインダー・記録の連続の先取り・遅れた読み直し）を、
  /// 1 通につき 1 回だけにするために覚えておく（PaginatedMessages と同じ考え）
  final _handledSentIds = <String>{};

  /// 待っている遅れた読み直し（provider が破棄されたら止める）
  final _delayedReloads = <Timer>{};

  /// provider が破棄されたか（このあとは読み直す先が無いので、保存のあとの処理をしない）
  bool _disposed = false;

  // ============================================
  // 作成（直接記録。source = 'manual'）
  // ============================================

  /// 体重を直接記録する。
  ///
  /// [id] は端末で決めた記録の id（UUID v4。同じ入力の送り直しは同じ id。届いていた前の試行の行が成功になる）。
  /// [recordedAt] が null なら「今」（日時は送らず、サーバーの時刻になる）。
  /// 顧客が分からなければ、送らずに [StateError]
  Future<void> createWeight({
    required String id,
    required WeightDraft draft,
    DateTime? recordedAt,
  }) async {
    final clientId = _requireClientId();
    await _ref.read(weightRepositoryProvider).createWeightRecord(
          id: id,
          clientId: clientId,
          weight: draft.weightKg,
          notes: draft.note,
          recordedAt: recordedAt,
        );
    _afterSave(RecordKind.weight);
  }

  /// 食事を直接記録する。
  ///
  /// [imagePaths] は上げ終えた写真のバケット相対パス（画面の順。無ければ写真の列は null）。
  /// [estimateColumns] は AI で推定したときの列（`mealEstimationColumns` の結果）。null なら推定の列は
  /// 1 つも送らない（estimated_by_ai などは DB の既定のまま）。
  /// [id]・[recordedAt]・顧客が分からないときは [createWeight] と同じ
  Future<void> createMeal({
    required String id,
    required MealDraft draft,
    List<String> imagePaths = const [],
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  }) async {
    final clientId = _requireClientId();
    await _ref.read(mealRepositoryProvider).createMealRecord(
          id: id,
          clientId: clientId,
          mealType: draft.mealType,
          notes: draft.content,
          images: _imagesColumn(imagePaths),
          estimateColumns: estimateColumns,
          recordedAt: recordedAt,
        );
    _afterSave(RecordKind.meal);
  }

  /// 運動を直接記録する（時間は分、消費カロリーは kcal）。
  /// [id]・[recordedAt]・顧客が分からないときは [createWeight] と同じ
  Future<void> createExercise({
    required String id,
    required ExerciseDraft draft,
    DateTime? recordedAt,
  }) async {
    final clientId = _requireClientId();
    await _ref.read(exerciseRepositoryProvider).createExerciseRecord(
          id: id,
          clientId: clientId,
          exerciseType: draft.exerciseType,
          memo: draft.content,
          duration: draft.minutes,
          calories: draft.kcal?.toDouble(),
          recordedAt: recordedAt,
        );
    _afterSave(RecordKind.exercise);
  }

  // ============================================
  // 更新（直接記録の編集）。元の行と下書きを比べ、変えた列だけを送る。空にした項目は null。
  // 元の行の文字は下書きと同じ形に読んで比べる（前後の空白を除き、空なら null）。
  // 変えた列が無ければ何も送らずに成功（保存のあとの処理もしない）
  // ============================================

  /// 体重の記録を直す（体重・ひとこと・日時）。
  /// [recordedAt] が null、または元の日時と同じ時刻なら、日時は変えない
  Future<void> updateWeight({
    required WeightRecord original,
    required WeightDraft draft,
    DateTime? recordedAt,
  }) async {
    final before = WeightDraft(weightKg: original.weight, note: original.notes);
    final changes = <String, Object?>{
      if (draft.weightKg != before.weightKg) 'weight': draft.weightKg,
      if (draft.note != before.note) 'notes': draft.note,
      ..._recordedAtChange(original.recordedAt, recordedAt),
    };
    if (changes.isEmpty) return;

    await _ref
        .read(weightRepositoryProvider)
        .updateWeightRecordColumns(original.id, changes);
    _afterSave(RecordKind.weight);
  }

  /// 食事の記録を直す（区分・内容・写真・日時。AI の推定の値は直さない）。
  ///
  /// [imagePaths] は直したあとの写真（画面の順。足した写真は上げ終えたパス）。写真が無いことは、
  /// 元の行の null と空の配列を同じとみなし、送るときは null にする。並びが違うだけでも変更として送る。
  /// 直せたら、元にあって今は無い写真をストレージから消す（失敗は無視）。
  /// [recordedAt] は [updateWeight] と同じ
  Future<void> updateMeal({
    required MealRecord original,
    required MealDraft draft,
    required List<String> imagePaths,
    DateTime? recordedAt,
  }) async {
    final before = MealDraft(mealType: original.mealType, content: original.notes);
    final originalImages = original.images ?? const <String>[];
    final changes = <String, Object?>{
      if (draft.mealType != before.mealType) 'meal_type': draft.mealType,
      if (draft.content != before.content) 'notes': draft.content,
      if (!listEquals(originalImages, imagePaths))
        'images': _imagesColumn(imagePaths),
      ..._recordedAtChange(original.recordedAt, recordedAt),
    };
    if (changes.isEmpty) return;

    await _ref
        .read(mealRepositoryProvider)
        .updateMealRecordColumns(original.id, changes);
    _afterSave(RecordKind.meal);
    _deletePhotos([
      for (final path in originalImages)
        if (!imagePaths.contains(path)) path,
    ]);
  }

  /// 運動の記録を直す（種類・内容・時間・消費カロリー・日時）。
  /// 下書きに無い列（距離・写真）は送らない。[recordedAt] は [updateWeight] と同じ
  Future<void> updateExercise({
    required ExerciseRecord original,
    required ExerciseDraft draft,
    DateTime? recordedAt,
  }) async {
    final before = ExerciseDraft(
      exerciseType: original.exerciseType,
      content: original.memo,
      minutes: original.duration,
    );
    // 消費カロリーの列は小数（numeric）なので、下書きの整数を小数にして比べる・送る
    final calories = draft.kcal?.toDouble();
    final changes = <String, Object?>{
      if (draft.exerciseType != before.exerciseType)
        'exercise_type': draft.exerciseType,
      if (draft.content != before.content) 'memo': draft.content,
      if (draft.minutes != before.minutes) 'duration': draft.minutes,
      if (calories != original.calories) 'calories': calories,
      ..._recordedAtChange(original.recordedAt, recordedAt),
    };
    if (changes.isEmpty) return;

    await _ref
        .read(exerciseRepositoryProvider)
        .updateExerciseRecordColumns(original.id, changes);
    _afterSave(RecordKind.exercise);
  }

  // ============================================
  // 削除
  // ============================================

  /// [kind] の記録 [id] を消す。もう無い行（前の試行で消えていた）でも成功で、保存のあとの処理も動かす。
  /// 消せたら [imagePaths]（食事の記録の写真）をストレージから消す（失敗は無視）
  Future<void> deleteRecord({
    required RecordKind kind,
    required String id,
    List<String> imagePaths = const [],
  }) async {
    switch (kind) {
      case RecordKind.weight:
        await _ref.read(weightRepositoryProvider).deleteWeightRecord(id);
      case RecordKind.meal:
        await _ref.read(mealRepositoryProvider).deleteMealRecord(id);
      case RecordKind.exercise:
        await _ref.read(exerciseRepositoryProvider).deleteExerciseRecord(id);
    }
    _afterSave(kind);
    _deletePhotos(imagePaths);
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
  // 保存のあとの処理
  // ============================================

  /// 作成・更新・削除が通ったあと: その種類の記録と記録の連続を読み直し、リマインダーを予約し直す（待たない）
  void _afterSave(RecordKind kind) {
    if (_disposed) return;
    _reload(kind);
    unawaited(
      _ref.read(recordReminderSyncProvider).refresh(reason: reminderRefreshReason),
    );
  }

  /// [kind] の記録の表を読む provider（family はまるごと）と、記録の連続を読み直す。
  ///
  /// 記録タブの一覧・件数・カレンダー、ホームの今日のまとめ・最新の体重は、これらを読む。
  /// サマリの栄養の推移（nutritionTrendProvider）と目標の値（goal_provider の達成率など）は、
  /// 体重・食事の一覧や最新の体重を watch しているので、あわせて作り直される
  void _reload(RecordKind kind) {
    switch (kind) {
      case RecordKind.weight:
        _ref
          ..invalidate(weightRecordsProvider)
          ..invalidate(latestWeightRecordProvider)
          ..invalidate(weightStatsProvider);
      case RecordKind.meal:
        _ref
          ..invalidate(mealRecordsProvider)
          ..invalidate(mealRecordCountsProvider)
          ..invalidate(todayMealCountProvider);
      case RecordKind.exercise:
        _ref
          ..invalidate(exerciseRecordsProvider)
          ..invalidate(weeklyExerciseCountProvider)
          ..invalidate(exerciseTypeCountsProvider)
          ..invalidate(weeklyExerciseDataProvider)
          ..invalidate(exerciseRecordCountsProvider)
          ..invalidate(exerciseTotalCaloriesProvider);
    }
    _ref.invalidate(recordStreakProvider);
  }

  /// [refreshDelay] のあとに [kind] の記録を読み直す（送ったあと。サーバーが記録を作るのを待つ）
  void _scheduleReload(RecordKind kind) {
    late final Timer timer;
    timer = Timer(refreshDelay, () {
      _delayedReloads.remove(timer);
      if (!_disposed) _reload(kind);
    });
    _delayedReloads.add(timer);
  }

  /// 記録から外れた写真 [paths] をストレージから消す（待たない。失敗は無視し、消えなかった写真は残る）
  void _deletePhotos(List<String> paths) {
    if (_disposed || paths.isEmpty) return;
    final storage = _ref.read(recordPhotoStorageProvider);
    for (final path in paths) {
      unawaited(_deletePhotoQuietly(storage, path));
    }
  }

  static Future<void> _deletePhotoQuietly(
    RecordPhotoStorage storage,
    String path,
  ) async {
    try {
      await storage.delete(path);
    } catch (e) {
      debugPrint('[RecordWriteService] 写真 $path を消せませんでした: $e');
    }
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

  /// 食事の写真の列の値。写真が無ければ null（meal_records.images は NULL 可の text[] で既定値が無い。
  /// 空の配列も入るが、写真なしは作成・更新とも null にそろえる）
  static List<String>? _imagesColumn(List<String> paths) =>
      paths.isEmpty ? null : List.of(paths);

  /// 日時を変えたときの列（[next] が null、または [original] と同じ時刻なら空。値は repository が UTC で送る）
  static Map<String, Object?> _recordedAtChange(
    DateTime original,
    DateTime? next,
  ) =>
      next == null || next.isAtSameMomentAs(original)
          ? const {}
          : {'recorded_at': next};
}
