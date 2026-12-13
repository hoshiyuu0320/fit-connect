import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:fit_connect_mobile/features/meal_records/data/meal_repository.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_instance.dart';
import '../../../shared/fake_supabase_rest_server.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _mealPath = '/rest/v1/meal_records';

/// 書き込みの時間切れの確認を待たせない
const _writeTimeout = Duration(milliseconds: 300);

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

// MealRepository は既定で SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、PostgREST へ送る recorded_at の値（読み取りの範囲）を確かめる。
// 直接記録の書き込み（作成・更新・削除）は、偽サーバーへ向けた client を注入して確かめる。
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

  // 直接記録の書き込みは、テストごとの偽のサーバーへ向けた client を注入して確かめる
  // （メソッド付きの応答の登録が、Supabase.instance を使う上の読み取りのテストに残らないように）
  group('MealRepository の直接記録の書き込み', () {
    late FakeSupabaseRestServer writes;
    late SupabaseClient client;
    late MealRepository repository;

    setUp(() async {
      writes = await FakeSupabaseRestServer.start();
      client = writes.client();
      repository = MealRepository(client: client, writeTimeout: _writeTimeout);
    });

    tearDown(() async {
      await client.dispose();
      await writes.close();
    });

    test('待つ上限の既定は recordWriteTimeout（20 秒）', () {
      expect(MealRepository(client: client).writeTimeout, recordWriteTimeout);
    });

    test(
        '作成: 端末で決めた id・client_id・区分・内容・写真・source=manual を送り、'
        '日時（「今」）・推定の列・message_id・created_at・updated_at は送らない', () async {
      writes.respond(
        _mealPath,
        _mealRow(id: _recordId, recordedAt: DateTime(2026, 12, 5, 7, 30)),
        status: 201,
        method: 'POST',
      );

      final record = await repository.createMealRecord(
        id: _recordId,
        clientId: _clientId,
        mealType: 'breakfast',
        notes: '鮭とごはん',
        images: ['$_clientId/photo-1.jpg'],
      );

      expect(record.id, _recordId);
      final request = writes.requests.single;
      expect(request.method, 'POST');
      expect(request.path, _mealPath);
      expect(request.query['select'], '*');
      // 「今」はサーバーの now() にする（端末の時計に頼らない）。推定していなければ推定の列は既定のまま
      expect(request.body, {
        'id': _recordId,
        'client_id': _clientId,
        'meal_type': 'breakfast',
        'notes': '鮭とごはん',
        'images': ['$_clientId/photo-1.jpg'],
        'source': 'manual',
      });
    });

    test('作成: 日時を選んだときは、端末のローカルの日時を時差付きの UTC（末尾 Z）で送る', () async {
      // 日本の端末では UTC で前日の 15:30 になる時刻
      final recordedAt = DateTime(2026, 11, 29, 0, 30);
      writes.respond(
        _mealPath,
        _mealRow(id: _recordId, recordedAt: recordedAt),
        status: 201,
        method: 'POST',
      );

      final record = await repository.createMealRecord(
        id: _recordId,
        clientId: _clientId,
        mealType: 'snack',
        recordedAt: recordedAt,
      );

      final body = writes.requests.single.body! as Map<String, dynamic>;
      // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
      expect(body['recorded_at'], endsWith('Z'));
      expect(body['recorded_at'], _utc(recordedAt));
      expect(record.recordedAt.isAtSameMomentAs(recordedAt), isTrue);
    });

    test('作成: AI で推定したときは、推定の列をそのまま足し、ai_source も読む', () async {
      final estimate = <String, dynamic>{
        'calories': 520.0,
        'protein_g': 28.5,
        'fat_g': 12.0,
        'carbs_g': 70.0,
        'ai_foods': [
          {
            'name': '鮭の塩焼き',
            'calories': 200.0,
            'protein_g': 22.0,
            'fat_g': 11.0,
            'carbs_g': 0.0,
          },
          {
            'name': 'ごはん',
            'calories': 320.0,
            'protein_g': 6.5,
            'fat_g': 1.0,
            'carbs_g': 70.0,
          },
        ],
        'estimated_by_ai': true,
        'ai_source': 'photo',
      };
      writes.respond(
        _mealPath,
        {
          ..._mealRow(id: _recordId, recordedAt: DateTime(2026, 12, 5, 7, 30)),
          ...estimate,
        },
        status: 201,
        method: 'POST',
      );

      final record = await repository.createMealRecord(
        id: _recordId,
        clientId: _clientId,
        mealType: 'breakfast',
        images: ['$_clientId/ai/photo-1.jpg'],
        estimateColumns: estimate,
      );

      expect(writes.requests.single.body, {
        'id': _recordId,
        'client_id': _clientId,
        'meal_type': 'breakfast',
        'notes': null,
        'images': ['$_clientId/ai/photo-1.jpg'],
        'source': 'manual',
        ...estimate,
      });
      expect(record.estimatedByAi, isTrue);
      expect(record.calories, 520);
      expect(record.aiFoods?.map((f) => f.name), ['鮭の塩焼き', 'ごはん']);
      expect(record.aiSource, 'photo');
    });

    test(
        '作成: 推定の列ではないキー（source・message_id など）が estimateColumns にあれば ArgumentError（送らない）',
        () async {
      for (final column in ['source', 'message_id', 'notes', 'recorded_at']) {
        await expectLater(
          repository.createMealRecord(
            id: _recordId,
            clientId: _clientId,
            mealType: 'lunch',
            estimateColumns: {'calories': 500.0, column: null},
          ),
          throwsArgumentError,
          reason: column,
        );
      }
      expect(writes.requests, isEmpty);
    });

    test('作成: 応答が無ければ、上限（writeTimeout）で TimeoutException', () async {
      writes.hang(_mealPath, method: 'POST');

      await expectLater(
        repository.createMealRecord(
          id: _recordId,
          clientId: _clientId,
          mealType: 'lunch',
          notes: 'うどん',
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('更新: 渡した列だけを送り（null は空にする）、行は id で絞る', () async {
      writes.respond(
        _mealPath,
        _mealRow(id: _recordId, recordedAt: DateTime(2026, 12, 5, 7, 30)),
        method: 'PATCH',
      );

      await repository.updateMealRecordColumns(_recordId, {
        'meal_type': 'lunch',
        'notes': null,
        'images': ['$_clientId/photo-2.jpg'],
      });

      final request = writes.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _mealPath);
      expect(request.query['id'], 'eq.$_recordId');
      expect(request.body, {
        'meal_type': 'lunch',
        'notes': null,
        'images': ['$_clientId/photo-2.jpg'],
      });
    });

    test('更新: 渡した記録日時を時差付きの UTC で書く', () async {
      final recordedAt = DateTime(2026, 11, 29, 8, 59);
      writes.respond(
        _mealPath,
        _mealRow(id: _recordId, recordedAt: recordedAt),
        method: 'PATCH',
      );

      await repository.updateMealRecordColumns(
        _recordId,
        {'recorded_at': recordedAt},
      );

      final request = writes.requests.single;
      expect(request.query['id'], 'eq.$_recordId');
      expect(request.body, {'recorded_at': _utc(recordedAt)});
    });

    test('削除: 行を id で絞って DELETE する', () async {
      writes.respond(_mealPath, null, status: 204, method: 'DELETE');

      await repository.deleteMealRecord(_recordId);

      final request = writes.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, _mealPath);
      expect(request.query['id'], 'eq.$_recordId');
    });
  });
}
