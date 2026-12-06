import 'package:fit_connect_mobile/features/meal_records/data/meal_estimation_api.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';

// ============================================
// 食事の推定（estimate-meal-nutrition の結果）を、記録に載せる形にする。
//
// - メッセージで送るとき: metadata の `meal_estimation`（[mealEstimationMetadata]）。
//   parse-message-tags の createMealRecord が、これから食事の記録の推定の列を作る
// - 記録の表へ直接書くとき: 推定の列（[mealEstimationColumns]）。createMealRecord と同じ条件・同じ形
// ============================================

/// 推定の入力の経路（meal_records.ai_source・metadata の `source`）。
///
/// 画面から読み取ったアプリ名 [appName] があれば `screenshot:<アプリ名>`、写真があれば（[hasImages]）
/// `photo`、どちらも無ければ `text`
String mealEstimationSource({String? appName, required bool hasImages}) {
  if (appName != null && appName.isNotEmpty) return 'screenshot:$appName';
  if (hasImages) return 'photo';
  return 'text';
}

/// メッセージの metadata に入れる推定（`{'meal_estimation': {foods, calories, protein_g, fat_g, carbs_g, source}}`）。
///
/// 合計（calories など）は [estimation] の totals（確認の画面で直した値）。[source] は [mealEstimationSource]
Map<String, dynamic> mealEstimationMetadata(
  MealEstimationResult estimation, {
  required String source,
}) {
  return {
    'meal_estimation': {
      'foods': _foodsJson(estimation),
      'calories': estimation.totals.calories,
      'protein_g': estimation.totals.proteinG,
      'fat_g': estimation.totals.fatG,
      'carbs_g': estimation.totals.carbsG,
      'source': source,
    },
  };
}

/// 食事の記録へ直接書くときの推定の列（calories・protein_g・fat_g・carbs_g・ai_foods・
/// estimated_by_ai・ai_source）。
///
/// parse-message-tags の createMealRecord が metadata の推定から作る列と同じ形にする
/// （ai_foods は食品の一覧〈name・calories・protein_g・fat_g・carbs_g〉、estimated_by_ai は true）。
/// createMealRecord が推定を使うのは食品が 1 つ以上あるとき（calories は数値）だけなので、
/// 食品が無ければ null（推定の列を書かない）
Map<String, dynamic>? mealEstimationColumns(
  MealEstimationResult estimation, {
  required String source,
}) {
  if (estimation.foods.isEmpty) return null;
  return {
    'calories': estimation.totals.calories,
    'protein_g': estimation.totals.proteinG,
    'fat_g': estimation.totals.fatG,
    'carbs_g': estimation.totals.carbsG,
    'ai_foods': _foodsJson(estimation),
    'estimated_by_ai': true,
    'ai_source': source,
  };
}

List<Map<String, dynamic>> _foodsJson(MealEstimationResult estimation) =>
    estimation.foods.map((food) => food.toJson()).toList();

/// 推定できなかったときの知らせ（推定の失敗の種類ごと）。
///
/// [MealEstimationException] 以外（写真を上げる途中の時間切れなど）は通信の失敗として扱う
/// （[MealEstimationApi.estimate] も、関数の応答でない失敗は通信の失敗にする）
String mealEstimationErrorText(Object error) {
  final code = error is MealEstimationException
      ? error.code
      : MealEstimationErrorCode.network;
  switch (code) {
    case MealEstimationErrorCode.rateLimit:
      return '本日の推定の上限に達しました。写真なしのテキスト推定は引き続き利用できます';
    case MealEstimationErrorCode.monthlyQuotaExceeded:
      return '今月の推定（写真）の上限に達しました。テキスト推定は引き続き利用できます';
    case MealEstimationErrorCode.freeQuotaExceeded:
      return '今月の推定の利用枠を使い切りました。来月また利用できます';
    case MealEstimationErrorCode.network:
      return '通信エラーが発生しました';
    case MealEstimationErrorCode.forbidden:
      return '推定の機能が利用できません';
    case MealEstimationErrorCode.invalidInput:
      return '入力内容が不正です';
    case MealEstimationErrorCode.emptyResult:
      return '画像から食事を識別できませんでした。テキストで補足して再試行してください';
    case MealEstimationErrorCode.estimationFailed:
      return '推定に失敗しました。内容を変えてお試しください';
  }
}
