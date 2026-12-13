import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';

/// meal_records の 1 行（PostgREST が返す形）
Map<String, dynamic> _row({Object? aiSource, bool withAiSource = true}) => {
      'id': '00000000-0000-0000-0000-000000000001',
      'client_id': '00000000-0000-0000-0000-000000000002',
      'meal_type': 'breakfast',
      'notes': '鮭とごはん',
      'images': ['00000000-0000-0000-0000-000000000002/ai/photo-1.jpg'],
      'calories': 520,
      'protein_g': 28.5,
      'fat_g': 12,
      'carbs_g': 70,
      'estimated_by_ai': true,
      'ai_foods': [
        {
          'name': '鮭の塩焼き',
          'calories': 520,
          'protein_g': 28.5,
          'fat_g': 12,
          'carbs_g': 70,
        },
      ],
      if (withAiSource) 'ai_source': aiSource,
      'recorded_at': '2026-12-05T22:30:00Z',
      'source': 'manual',
      'message_id': null,
      'created_at': '2026-12-05T22:30:00Z',
      'updated_at': '2026-12-05T22:30:00Z',
    };

void main() {
  group('MealRecord.aiSource（ai_source）', () {
    test('推定の入力経路を読む。推定していない・列が無い行は null', () {
      expect(MealRecord.fromJson(_row(aiSource: 'photo')).aiSource, 'photo');
      expect(
        MealRecord.fromJson(_row(aiSource: 'screenshot:あすけん')).aiSource,
        'screenshot:あすけん',
      );
      expect(MealRecord.fromJson(_row()).aiSource, isNull);
      expect(MealRecord.fromJson(_row(withAiSource: false)).aiSource, isNull);
    });

    test('toJson は ai_source に書く', () {
      final record = MealRecord.fromJson(_row(aiSource: 'text'));

      expect(record.toJson()['ai_source'], 'text');
    });

    test('copyWith は渡さなければ引き継ぎ、渡せば置き換える', () {
      final record = MealRecord.fromJson(_row(aiSource: 'photo'));

      expect(record.copyWith(notes: '鮭').aiSource, 'photo');
      expect(record.copyWith(aiSource: 'text').aiSource, 'text');
    });
  });
}
