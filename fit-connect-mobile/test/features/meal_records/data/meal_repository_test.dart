import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/meal_records/data/meal_repository.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_instance.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _mealPath = '/rest/v1/meal_records';

/// 期間の始まりに使う絞り込み（今日・今週・今月・3ヶ月）
const _periods = [
  PeriodFilter.today,
  PeriodFilter.week,
  PeriodFilter.month,
  PeriodFilter.threeMonths,
];

/// 時差付きの UTC の ISO 文字列（'...Z'）。端末のローカル時刻から期待値を作るのに使う
String _utc(DateTime local) => local.toUtc().toIso8601String();

/// meal_records の1行（PostgREST の応答）。[recordedAt] は端末のローカル時刻で渡す
Map<String, dynamic> _mealRow({
  String id = 'meal-1',
  String mealType = 'breakfast',
  required DateTime recordedAt,
}) =>
    {
      'id': id,
      'client_id': _clientId,
      'meal_type': mealType,
      'notes': null,
      'images': null,
      'calories': null,
      'recorded_at': _utc(recordedAt),
      'source': 'manual',
      'message_id': null,
      'created_at': '2026-11-29T00:00:00Z',
      'updated_at': '2026-11-29T00:00:00Z',
    };

/// 今日の絞り込み: [端末のローカルの今日 0:00, 明日 0:00)（半開区間）
List<String> _todayFilters(DateTime now) => [
      'gte.${_utc(DateTime(now.year, now.month, now.day))}',
      'lt.${_utc(DateTime(now.year, now.month, now.day + 1))}',
    ];

// MealRepository は SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、PostgREST へ送る recorded_at の値（読み取りの範囲と書き込む値）を確かめる。
//
// recorded_at は timestamptz で、DB のセッションの時間帯は UTC。時差の無い文字列
// （'2026-11-29T00:00:00.000'）は UTC として読まれるので、日本の端末では境目が 9:00 にずれ、
// 「今日の食事」に 0:00〜8:59 の記録が出なくなる。期待値は端末のローカル時刻 → UTC の変換で
// 作る（'...Z'）ので、どの時間帯の端末で回しても同じことを確かめる。
void main() {
  final server = setUpFakeSupabaseInstance();

  group('MealRepository.getMealRecords（期間の始まり）', () {
    for (final period in _periods) {
      test('${period.label}: 期間の始まり（端末のローカルの 0:00）を時差付きの UTC で送る', () async {
        server().respond(_mealPath, []);

        // 日付の変わり目をまたいでも落ちないように、呼び出しの前後のどちらかと一致すればよい
        final before = _utc(period.getStartDate());
        await MealRepository().getMealRecords(
          clientId: _clientId,
          period: period,
        );
        final after = _utc(period.getStartDate());

        final request = server().requests.single;
        expect(request.method, 'GET');
        expect(request.query['client_id'], 'eq.$_clientId');
        expect(
          request.uri.queryParametersAll['recorded_at'],
          anyOf(equals(['gte.$before']), equals(['gte.$after'])),
        );
      });
    }
  });

  group('MealRepository.getMealRecordCounts（カレンダーの件数）', () {
    test('始まりと終わりを時差付きの UTC で送り、返った記録を端末のローカルの日付ごとに数える', () async {
      // 週のカレンダーと同じ形: 月曜 0:00 〜 日曜 23:59:59（端末のローカル）
      final start = DateTime(2026, 11, 23);
      final end = DateTime(2026, 11, 29, 23, 59, 59);
      server().respond(_mealPath, [
        // 0:00〜8:59 の記録（日本の端末では UTC で前日になる時刻）も、その日に数える
        _mealRow(id: 'meal-1', recordedAt: DateTime(2026, 11, 23, 0, 30)),
        _mealRow(id: 'meal-2', recordedAt: DateTime(2026, 11, 23, 8, 59)),
        _mealRow(id: 'meal-3', recordedAt: DateTime(2026, 11, 29, 23, 30)),
      ]);

      final counts = await MealRepository().getMealRecordCounts(
        clientId: _clientId,
        startDate: start,
        endDate: end,
      );

      expect(counts, {
        DateTime(2026, 11, 23): 2,
        DateTime(2026, 11, 29): 1,
      });
      final request = server().requests.single;
      expect(request.method, 'GET');
      expect(request.query['client_id'], 'eq.$_clientId');
      expect(
        request.uri.queryParametersAll['recorded_at'],
        unorderedEquals(['gte.${_utc(start)}', 'lte.${_utc(end)}']),
      );
    });
  });

  group('MealRepository.getTodayMealCount（今日の件数）', () {
    test('端末のローカルの今日を、時差付きの UTC・半開区間で送り、件数を返す', () async {
      server().respond(_mealPath, [
        {'id': 'meal-1'},
        {'id': 'meal-2'},
        {'id': 'meal-3'},
      ]);

      // 日付の変わり目をまたいでも落ちないように、呼び出しの前後のどちらかと一致すればよい
      final before = _todayFilters(DateTime.now());
      final count = await MealRepository().getTodayMealCount(_clientId);
      final after = _todayFilters(DateTime.now());

      expect(count, 3);
      final request = server().requests.single;
      expect(request.method, 'GET');
      expect(request.query['select'], 'id');
      expect(request.query['client_id'], 'eq.$_clientId');
      expect(
        request.uri.queryParametersAll['recorded_at'],
        anyOf(unorderedEquals(before), unorderedEquals(after)),
      );
    });
  });

  group('MealRepository の書き込み（recorded_at）', () {
    test('作成: 渡した記録日時（端末のローカル）を時差付きの UTC で書く', () async {
      // 日本の端末では UTC で前日の 15:30 になる時刻
      final recordedAt = DateTime(2026, 11, 29, 0, 30);
      server().respond(_mealPath, _mealRow(recordedAt: recordedAt));

      await MealRepository().createMealRecord(
        clientId: _clientId,
        mealType: 'breakfast',
        recordedAt: recordedAt,
      );

      final request = server().requests.single;
      expect(request.method, 'POST');
      expect(request.path, _mealPath);
      final body = request.body as Map<String, dynamic>;
      expect(body['recorded_at'], _utc(recordedAt));
      expect(body['client_id'], _clientId);
      expect(body['meal_type'], 'breakfast');
      expect(body['source'], 'manual');
    });

    test('作成: 記録日時を省くと、今の時刻を時差付きの UTC で書く', () async {
      server().respond(_mealPath, _mealRow(recordedAt: DateTime.now()));

      final before = DateTime.now();
      await MealRepository().createMealRecord(
        clientId: _clientId,
        mealType: 'lunch',
      );
      final after = DateTime.now();

      final body = server().requests.single.body as Map<String, dynamic>;
      final sent = body['recorded_at'] as String;
      // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
      expect(sent, endsWith('Z'));
      final sentAt = DateTime.parse(sent);
      expect(sentAt.isBefore(before), isFalse);
      expect(sentAt.isAfter(after), isFalse);
    });

    test('更新: 渡した記録日時を時差付きの UTC で書く（行は id で絞る）', () async {
      final recordedAt = DateTime(2026, 11, 29, 8, 59);
      server().respond(
        _mealPath,
        _mealRow(id: 'meal-9', recordedAt: recordedAt),
      );

      await MealRepository().updateMealRecord(
        id: 'meal-9',
        recordedAt: recordedAt,
      );

      final request = server().requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _mealPath);
      expect(request.query['id'], 'eq.meal-9');
      expect(request.body, {'recorded_at': _utc(recordedAt)});
    });
  });
}
