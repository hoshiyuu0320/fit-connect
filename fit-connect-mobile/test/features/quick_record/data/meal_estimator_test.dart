import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/quick_record/data/meal_estimator.dart';

import '../fakes.dart';

/// MealEstimator（記録のシートの AI 推定）が、estimate-meal-nutrition の呼び出しへ何を渡すかのテスト。
/// 呼び出し（MealEstimationApi.estimate）は差し替える（Edge Function には出ない）
void main() {
  late List<Map<String, Object?>> calls;
  Object? error;

  setUp(() {
    calls = [];
    error = null;
  });

  final estimator = MealEstimator(
    estimate: ({
      required String mealType,
      required String content,
      List<String> imagePaths = const [],
      String inputKind = 'unset',
    }) async {
      calls.add({
        'mealType': mealType,
        'content': content,
        'imagePaths': imagePaths,
        'inputKind': inputKind,
      });
      final failure = error;
      if (failure != null) throw failure;
      return fakeMealEstimation;
    },
  );

  test('推定の入力の種類はいつも photo（写真があってもなくても）。区分・内容・写真のパスはそのまま渡す', () async {
    final withPhoto = await estimator.estimate(
      mealType: 'dinner',
      content: '鮭の塩焼き',
      imagePaths: ['user-1/ai/photo-1.jpg'],
    );
    await estimator.estimate(mealType: 'snack', content: 'ヨーグルト');

    expect(withPhoto, same(fakeMealEstimation));
    expect(MealEstimator.inputKind, 'photo');
    expect(calls, [
      {
        'mealType': 'dinner',
        'content': '鮭の塩焼き',
        'imagePaths': ['user-1/ai/photo-1.jpg'],
        'inputKind': 'photo',
      },
      {
        'mealType': 'snack',
        'content': 'ヨーグルト',
        'imagePaths': <String>[],
        'inputKind': 'photo',
      },
    ]);
  });

  test('推定の失敗は、変えずにそのまま投げる', () async {
    final failure = StateError('estimate failed');
    error = failure;

    await expectLater(
      estimator.estimate(mealType: 'lunch', content: 'カレー'),
      throwsA(same(failure)),
    );
  });
}
