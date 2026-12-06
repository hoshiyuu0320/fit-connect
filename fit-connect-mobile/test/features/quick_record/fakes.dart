import 'dart:async';
import 'dart:io';

import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/quick_record/data/meal_estimator.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';

// 記録のシートの画面のテスト用の偽物（Supabase・ストレージ・Edge Function には出ない）。
//
// ProviderScope の overrides で差し替える:
//   recordWriteServiceProvider.overrideWithValue(FakeRecordWriteService())
//   recordPhotoStorageProvider.overrideWithValue(FakeRecordPhotoStorage())
//   mealEstimatorProvider.overrideWithValue(FakeMealEstimator())
//
// どれも同じ考え:
// - 呼ばれた引数を、呼ばれた順に残す（失敗した試行も含む）
// - 失敗させられる（保存・推定は nextError で次の 1 回だけ。写真は failingFiles のファイルを上げない。
//   決めたパスへ上げる uploadToPath は uploadToPathErrors のパスで例外を投げる）
// - Completer（hold）で、終わるまで返さないようにできる（「保存中」「推定しています…」の画面を確かめる）
// - 保存の作成・編集・削除は outcome を返す（既定は届いた。送信待ちを確かめるときは queued にする）

/// [FakeRecordWriteService.sendToTrainer] に渡された内容
typedef SentToTrainer = ({
  String messageId,
  RecordKind kind,
  String text,
  List<String> tags,
  List<String>? imagePaths,
  Map<String, dynamic>? metadata,
});

/// 呼ばれた内容を残すだけの [RecordWriteService]
class FakeRecordWriteService implements RecordWriteService {
  /// 呼ばれた操作の名前（呼ばれた順。失敗した試行も含む。'createWeight'・'sendToTrainer' など）
  final log = <String>[];

  /// 渡すと、次の呼び出し 1 回だけがこの例外で失敗する（呼び出しの初めに取り出して空にする）。
  /// 通信の失敗（`SocketException`）・時間切れ（`TimeoutException`）・拒否（`PostgrestException` の 42501）の代わり
  Object? nextError;

  /// 渡すと、呼び出しはこれが終わるまで返らない（保存中の画面を確かめる）
  Completer<void>? hold;

  /// 作成・編集・削除が（失敗しなければ）返す結果。既定は届いた。送信待ちのトーストを確かめるときは queued
  RecordSubmitOutcome outcome = RecordSubmitOutcome.delivered;

  final createWeightCalls =
      <({String id, WeightDraft draft, DateTime? recordedAt})>[];

  /// 食事の作成。[photos] は渡された写真、imagePaths はそのパスの並び（[pathsOfPhotos]）
  final createMealCalls = <({
    String id,
    MealDraft draft,
    List<OutboxPhotoInput> photos,
    List<String> imagePaths,
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  })>[];

  final createExerciseCalls =
      <({String id, ExerciseDraft draft, DateTime? recordedAt})>[];

  final updateWeightCalls = <({
    WeightRecord original,
    WeightDraft draft,
    DateTime? recordedAt,
  })>[];

  /// 食事の編集。[photos] は渡された写真、imagePaths はそのパスの並び（[pathsOfPhotos]）
  final updateMealCalls = <({
    MealRecord original,
    MealDraft draft,
    List<OutboxPhotoInput> photos,
    List<String> imagePaths,
    DateTime? recordedAt,
  })>[];

  final updateExerciseCalls = <({
    ExerciseRecord original,
    ExerciseDraft draft,
    DateTime? recordedAt,
  })>[];

  final deleteCalls =
      <({RecordKind kind, String id, List<String> imagePaths})>[];

  final sendCalls = <SentToTrainer>[];

  @override
  Duration get refreshDelay => Duration.zero;

  @override
  Duration get queueWait => recordQueueWait;

  /// 写真 [photos] のパスの並び（stored はバケット相対パス、file はファイルのパス）
  static List<String> pathsOfPhotos(List<OutboxPhotoInput> photos) => [
        for (final photo in photos)
          switch (photo) {
            OutboxStoredPhotoInput(:final path) => path,
            OutboxFilePhotoInput(:final file) => file.path,
          },
      ];

  /// 呼び出し 1 回分（[nextError] を取り出し、[hold] を待ち、例外があれば投げる）
  Future<void> _call(String name) async {
    log.add(name);
    final error = nextError;
    nextError = null;
    final gate = hold;
    if (gate != null) await gate.future;
    if (error != null) throw error;
  }

  /// 作成・編集・削除の呼び出し 1 回分（[_call] のあと、[outcome] を返す）
  Future<RecordSubmitOutcome> _submit(String name) async {
    await _call(name);
    return outcome;
  }

  @override
  Future<RecordSubmitOutcome> createWeight({
    required String id,
    required WeightDraft draft,
    DateTime? recordedAt,
  }) {
    createWeightCalls.add((id: id, draft: draft, recordedAt: recordedAt));
    return _submit('createWeight');
  }

  @override
  Future<RecordSubmitOutcome> createMeal({
    required String id,
    required MealDraft draft,
    List<OutboxPhotoInput> photos = const [],
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  }) {
    createMealCalls.add((
      id: id,
      draft: draft,
      photos: List.of(photos),
      imagePaths: pathsOfPhotos(photos),
      estimateColumns: estimateColumns,
      recordedAt: recordedAt,
    ));
    return _submit('createMeal');
  }

  @override
  Future<RecordSubmitOutcome> createExercise({
    required String id,
    required ExerciseDraft draft,
    DateTime? recordedAt,
  }) {
    createExerciseCalls.add((id: id, draft: draft, recordedAt: recordedAt));
    return _submit('createExercise');
  }

  @override
  Future<RecordSubmitOutcome> updateWeight({
    required WeightRecord original,
    required WeightDraft draft,
    DateTime? recordedAt,
  }) {
    updateWeightCalls
        .add((original: original, draft: draft, recordedAt: recordedAt));
    return _submit('updateWeight');
  }

  @override
  Future<RecordSubmitOutcome> updateMeal({
    required MealRecord original,
    required MealDraft draft,
    required List<OutboxPhotoInput> photos,
    DateTime? recordedAt,
  }) {
    updateMealCalls.add((
      original: original,
      draft: draft,
      photos: List.of(photos),
      imagePaths: pathsOfPhotos(photos),
      recordedAt: recordedAt,
    ));
    return _submit('updateMeal');
  }

  @override
  Future<RecordSubmitOutcome> updateExercise({
    required ExerciseRecord original,
    required ExerciseDraft draft,
    DateTime? recordedAt,
  }) {
    updateExerciseCalls
        .add((original: original, draft: draft, recordedAt: recordedAt));
    return _submit('updateExercise');
  }

  @override
  Future<RecordSubmitOutcome> deleteRecord({
    required RecordKind kind,
    required String id,
    List<String> imagePaths = const [],
  }) {
    deleteCalls.add((kind: kind, id: id, imagePaths: List.of(imagePaths)));
    return _submit('deleteRecord');
  }

  @override
  Future<void> sendToTrainer({
    required String messageId,
    required RecordKind kind,
    required String text,
    required List<String> tags,
    List<String>? imagePaths,
    Map<String, dynamic>? metadata,
  }) {
    sendCalls.add((
      messageId: messageId,
      kind: kind,
      text: text,
      tags: List.of(tags),
      imagePaths: imagePaths == null ? null : List.of(imagePaths),
      metadata: metadata,
    ));
    return _call('sendToTrainer');
  }
}

/// 上げた・消したパスを残すだけの [RecordPhotoStorage]
class FakeRecordPhotoStorage implements RecordPhotoStorage {
  FakeRecordPhotoStorage({this.userId = 'user-1'});

  /// 写真のフォルダ（本物はログイン中のユーザーの id）
  final String userId;

  /// [upload] に渡されたファイル（呼ばれた順。上がらなかった試行も含む）
  final uploadAttempts = <File>[];

  /// [uploadForEstimate] に渡されたファイル（呼ばれた順。上がらなかった試行も含む）
  final estimateUploadAttempts = <File>[];

  /// [upload] で上がった写真のパス（`{userId}/photo-<n>.jpg`。返した順）
  final uploaded = <String>[];

  /// [uploadForEstimate] で上がった写真のパス（`{userId}/ai/photo-<n>.jpg`。返した順）
  final uploadedForEstimate = <String>[];

  /// [uploadToPath] に渡されたファイルとパス（呼ばれた順。[uploadToPathErrors] で失敗した試行も含む）
  final uploadToPathAttempts = <({File file, String path})>[];

  /// [uploadToPath] で上がったパス（返した順）。同じパスへ何度上げても成功で、そのたびに残す
  /// （本物も、同じパスにもうあれば重複として成功を返す）
  final uploadedToPath = <String>[];

  /// [delete] に渡されたパス（呼ばれた順。[deleteError] で失敗した試行も含む）
  final deleted = <String>[];

  /// ここにあるファイル（[File.path]）は上がらない（null を返す。本物の失敗・時間切れと同じ）。
  /// [hold] を待ったあとに見るので、待っている間に変えてもよい
  final failingFiles = <String>{};

  /// ここにあるパスへの [uploadToPath] は、その例外を投げる（呼ぶたびに。消せば上がる）。
  /// 通信の失敗（`SocketException`）・時間切れ（`TimeoutException`）・拒否（`StorageException`）・
  /// 写真のコピーが無い（`PathNotFoundException`）の代わり。[hold] を待ったあとに見るので、待っている間に変えてもよい
  final uploadToPathErrors = <String, Object>{};

  /// 渡すと、[upload]・[uploadForEstimate]・[uploadToPath] はこれが終わるまで返らない（上げている途中を確かめる）
  Completer<void>? hold;

  /// 渡すと [delete] がこの例外を投げる（本物は投げないが、呼び出し側の守りを確かめる）
  Object? deleteError;

  /// 上がった写真の通し番号（パスを毎回別にする。本物は UUID）
  var _uploadCount = 0;

  @override
  Future<String?> upload(File file) async {
    uploadAttempts.add(file);
    final path = await _upload(file, folder: userId);
    if (path != null) uploaded.add(path);
    return path;
  }

  @override
  Future<String?> uploadForEstimate(File file) async {
    estimateUploadAttempts.add(file);
    final path = await _upload(file, folder: '$userId/ai');
    if (path != null) uploadedForEstimate.add(path);
    return path;
  }

  Future<String?> _upload(File file, {required String folder}) async {
    final gate = hold;
    if (gate != null) await gate.future;
    if (failingFiles.contains(file.path)) return null;
    _uploadCount++;
    return '$folder/photo-$_uploadCount.jpg';
  }

  @override
  Future<void> uploadToPath(File file, String path) async {
    uploadToPathAttempts.add((file: file, path: path));
    final gate = hold;
    if (gate != null) await gate.future;
    final error = uploadToPathErrors[path];
    if (error != null) throw error;
    uploadedToPath.add(path);
  }

  @override
  Future<void> delete(String path) async {
    deleted.add(path);
    final error = deleteError;
    if (error != null) throw error;
  }
}

/// 偽の推定が既定で返す結果（食品 2 つ。合計 520 kcal・P 28.5 g・F 12 g・C 70 g）
const fakeMealEstimation = MealEstimationResult(
  foods: [
    EstimatedFood(
      name: '鮭の塩焼き',
      calories: 200,
      proteinG: 22,
      fatG: 11,
      carbsG: 0,
    ),
    EstimatedFood(
      name: 'ごはん',
      calories: 320,
      proteinG: 6.5,
      fatG: 1,
      carbsG: 70,
    ),
  ],
  totals: EstimationTotals(
    calories: 520,
    proteinG: 28.5,
    fatG: 12,
    carbsG: 70,
  ),
);

/// 決めた結果を返すだけの [MealEstimator]
class FakeMealEstimator implements MealEstimator {
  FakeMealEstimator({this.result = fakeMealEstimation});

  /// 推定の結果（呼ぶたびにこれを返す）
  MealEstimationResult result;

  /// 呼ばれた内容（呼ばれた順。失敗した試行も含む）
  final calls =
      <({String mealType, String content, List<String> imagePaths})>[];

  /// 渡すと、次の呼び出し 1 回だけがこの例外で失敗する（`MealEstimationException` など）
  Object? nextError;

  /// 渡すと、推定はこれが終わるまで返らない（「推定しています…」の画面を確かめる）
  Completer<void>? hold;

  @override
  Future<MealEstimationResult> estimate({
    required String mealType,
    required String content,
    List<String> imagePaths = const [],
  }) async {
    calls.add((
      mealType: mealType,
      content: content,
      imagePaths: List.of(imagePaths),
    ));
    final error = nextError;
    nextError = null;
    final gate = hold;
    if (gate != null) await gate.future;
    if (error != null) throw error;
    return result;
  }
}
