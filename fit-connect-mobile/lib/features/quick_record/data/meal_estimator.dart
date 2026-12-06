import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fit_connect_mobile/features/meal_records/data/meal_estimation_api.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';
import 'package:fit_connect_mobile/features/meal_records/utils/meal_estimation_payload.dart';

part 'meal_estimator.g.dart';

/// [MealEstimationApi.estimate] と同じ形の関数（[MealEstimator] のテストで差し替える）
typedef MealEstimationCall = Future<MealEstimationResult> Function({
  required String mealType,
  required String content,
  List<String> imagePaths,
  String inputKind,
});

/// 記録のシート（食事）の AI 推定（Edge Function の estimate-meal-nutrition）。
///
/// 推定の入力の種類（`input_kind`）は、いつも `photo`。関数が読み分けるのは `photo`・`screenshot` の 2 つ
/// （ほかは photo 扱い）で、記録のシートにはスクリーンショットの取り込みのモードが無い。写真が無いときも、
/// 画像なしの `photo`（チャットの料理のモードで写真を付けないときと同じ）。
/// 記録の `ai_source`（`photo`・`text`）は、推定の側でなく呼ぶ側が [mealEstimationSource] で決める。
///
/// 画面のテストでは偽物に差し替える（`mealEstimatorProvider.overrideWithValue`）
class MealEstimator {
  /// [estimate] はテストで差し替えるためのもの（省略時は [MealEstimationApi.estimate]）
  const MealEstimator({MealEstimationCall estimate = MealEstimationApi.estimate})
      : _estimate = estimate;

  /// 推定の入力の種類（記録のシートはいつもこれ）
  static const inputKind = 'photo';

  final MealEstimationCall _estimate;

  /// 区分 [mealType]（breakfast・lunch・dinner・snack）・内容 [content]・写真 [imagePaths]
  /// （`RecordPhotoStorage.uploadForEstimate` で上げたバケット相対パス）から推定する。
  ///
  /// 失敗は [MealEstimationException]（文言は [mealEstimationErrorText]）
  Future<MealEstimationResult> estimate({
    required String mealType,
    required String content,
    List<String> imagePaths = const [],
  }) =>
      _estimate(
        mealType: mealType,
        content: content,
        imagePaths: imagePaths,
        inputKind: inputKind,
      );
}

/// 記録のシートの食事の AI 推定（アプリで1つ）
@Riverpod(keepAlive: true)
MealEstimator mealEstimator(Ref ref) => const MealEstimator();
