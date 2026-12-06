import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/meal_records/data/meal_estimation_api.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';
import 'package:fit_connect_mobile/features/meal_records/utils/meal_estimation_payload.dart';

/// 推定の結果（合計は確認の画面で直した値: 推定は 640 kcal、直して 700 kcal）
const _estimation = MealEstimationResult(
  foods: [
    EstimatedFood(
        name: '鶏むね肉のグリル', calories: 320, proteinG: 30, fatG: 10, carbsG: 4),
    EstimatedFood(name: 'ごはん', calories: 280, proteinG: 4, fatG: 1, carbsG: 62),
  ],
  totals: EstimationTotals(calories: 700, proteinG: 38.5, fatG: 18, carbsG: 82),
);

const _foodsJson = [
  {
    'name': '鶏むね肉のグリル',
    'calories': 320.0,
    'protein_g': 30.0,
    'fat_g': 10.0,
    'carbs_g': 4.0,
  },
  {
    'name': 'ごはん',
    'calories': 280.0,
    'protein_g': 4.0,
    'fat_g': 1.0,
    'carbs_g': 62.0,
  },
];

/// 食事の記録へ直接書くときに送ってよい推定の列（Task 1 の createMealRecord の estimateColumns）
const _estimateColumnNames = {
  'calories',
  'protein_g',
  'fat_g',
  'carbs_g',
  'ai_foods',
  'estimated_by_ai',
  'ai_source',
};

void main() {
  group('mealEstimationSource', () {
    test('画面から読み取ったアプリ名があれば screenshot:<アプリ名>（写真があっても）', () {
      expect(
        mealEstimationSource(appName: 'あすけん', hasImages: true),
        'screenshot:あすけん',
      );
      // 今のチャットと同じく、アプリ名が unknown でもそのまま入れる
      expect(
        mealEstimationSource(appName: 'unknown', hasImages: true),
        'screenshot:unknown',
      );
    });

    test('アプリ名が無く写真があれば photo、どちらも無ければ text', () {
      expect(mealEstimationSource(hasImages: true), 'photo');
      expect(mealEstimationSource(appName: '', hasImages: true), 'photo');
      expect(mealEstimationSource(hasImages: false), 'text');
      expect(mealEstimationSource(appName: '', hasImages: false), 'text');
    });
  });

  test('mealEstimationMetadata: meal_estimation に食品・直した合計・source（今のチャットと同じ形）',
      () {
    final metadata = mealEstimationMetadata(_estimation, source: 'photo');

    expect(metadata, {
      'meal_estimation': {
        'foods': _foodsJson,
        'calories': 700.0,
        'protein_g': 38.5,
        'fat_g': 18.0,
        'carbs_g': 82.0,
        'source': 'photo',
      },
    });
    // キーの並びも今と同じ（送り直しの id を決める下書きの比較が jsonEncode の文字列を使う）
    expect(
      jsonEncode(metadata),
      '{"meal_estimation":{"foods":[{"name":"鶏むね肉のグリル","calories":320.0,'
      '"protein_g":30.0,"fat_g":10.0,"carbs_g":4.0},{"name":"ごはん",'
      '"calories":280.0,"protein_g":4.0,"fat_g":1.0,"carbs_g":62.0}],'
      '"calories":700.0,"protein_g":38.5,"fat_g":18.0,"carbs_g":82.0,'
      '"source":"photo"}}',
    );
  });

  group('mealEstimationColumns', () {
    test(
        'parse-message-tags の createMealRecord と同じ列（ai_foods は食品の一覧、estimated_by_ai は true）',
        () {
      final columns =
          mealEstimationColumns(_estimation, source: 'screenshot:あすけん');

      expect(columns, {
        'calories': 700.0,
        'protein_g': 38.5,
        'fat_g': 18.0,
        'carbs_g': 82.0,
        'ai_foods': _foodsJson,
        'estimated_by_ai': true,
        'ai_source': 'screenshot:あすけん',
      });
      // 直接書く記録に送ってよい列だけ
      expect(columns!.keys.toSet(), _estimateColumnNames);
      // メッセージで送ったときにサーバーが作る列と同じ値（metadata の meal_estimation から作る）
      final estimation = mealEstimationMetadata(_estimation,
          source: 'screenshot:あすけん')['meal_estimation'] as Map;
      expect(columns['ai_foods'], estimation['foods']);
      expect(columns['calories'], estimation['calories']);
      expect(columns['ai_source'], estimation['source']);
      // JSON にできる（PostgREST へ送る本文）
      expect(() => jsonEncode(columns), returnsNormally);
    });

    test('食品が無ければ（サーバーは推定を使わない）null', () {
      const noFoods = MealEstimationResult(
        foods: [],
        totals:
            EstimationTotals(calories: 589, proteinG: 45, fatG: 12, carbsG: 60),
        appName: 'あすけん',
      );
      expect(mealEstimationColumns(noFoods, source: 'screenshot:あすけん'), isNull);
    });
  });

  group('mealEstimationErrorText', () {
    MealEstimationException error(MealEstimationErrorCode code) =>
        MealEstimationException(code, 'detail');

    test('推定の失敗の種類ごとの知らせ（今の食事のフォームと同じ）', () {
      expect(
        mealEstimationErrorText(error(MealEstimationErrorCode.rateLimit)),
        '本日の推定の上限に達しました。写真なしのテキスト推定は引き続き利用できます',
      );
      expect(
        mealEstimationErrorText(
            error(MealEstimationErrorCode.monthlyQuotaExceeded)),
        '今月の推定（写真）の上限に達しました。テキスト推定は引き続き利用できます',
      );
      expect(
        mealEstimationErrorText(
            error(MealEstimationErrorCode.freeQuotaExceeded)),
        '今月の推定の利用枠を使い切りました。来月また利用できます',
      );
      expect(
        mealEstimationErrorText(error(MealEstimationErrorCode.network)),
        '通信エラーが発生しました',
      );
      expect(
        mealEstimationErrorText(error(MealEstimationErrorCode.forbidden)),
        '推定の機能が利用できません',
      );
      expect(
        mealEstimationErrorText(error(MealEstimationErrorCode.invalidInput)),
        '入力内容が不正です',
      );
      expect(
        mealEstimationErrorText(error(MealEstimationErrorCode.emptyResult)),
        '画像から食事を識別できませんでした。テキストで補足して再試行してください',
      );
      expect(
        mealEstimationErrorText(
            error(MealEstimationErrorCode.estimationFailed)),
        '推定に失敗しました。内容を変えてお試しください',
      );
    });

    test('推定の失敗でない例外（時間切れ・通信の失敗など）は通信エラーの知らせ', () {
      expect(
        mealEstimationErrorText(TimeoutException('upload')),
        '通信エラーが発生しました',
      );
      expect(
        mealEstimationErrorText(const SocketException('offline')),
        '通信エラーが発生しました',
      );
      expect(mealEstimationErrorText(StateError('x')), '通信エラーが発生しました');
    });
  });
}
