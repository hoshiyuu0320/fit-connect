import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;

import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';

/// [kind] の記録の表を読む provider（family はまるごと）と、記録の連続を読み直す
/// （記録を書いたあと。記録のシートの保存〈RecordWriteService〉と、送信キューの送る係〈OutboxSender〉が呼ぶ）。
///
/// 記録タブの一覧・件数・カレンダー、ホームの今日のまとめ・最新の体重は、これらを読む。
/// サマリの栄養の推移（nutritionTrendProvider）と目標の値（goal_provider の達成率など）は、
/// 体重・食事の一覧や最新の体重を watch しているので、あわせて作り直される
void reloadRecordProviders(Ref ref, RecordKind kind) {
  switch (kind) {
    case RecordKind.weight:
      ref
        ..invalidate(weightRecordsProvider)
        ..invalidate(latestWeightRecordProvider)
        ..invalidate(weightStatsProvider);
    case RecordKind.meal:
      ref
        ..invalidate(mealRecordsProvider)
        ..invalidate(mealRecordCountsProvider)
        ..invalidate(todayMealCountProvider);
    case RecordKind.exercise:
      ref
        ..invalidate(exerciseRecordsProvider)
        ..invalidate(weeklyExerciseCountProvider)
        ..invalidate(exerciseTypeCountsProvider)
        ..invalidate(weeklyExerciseDataProvider)
        ..invalidate(exerciseRecordCountsProvider)
        ..invalidate(exerciseTotalCaloriesProvider);
  }
  ref.invalidate(recordStreakProvider);
}
