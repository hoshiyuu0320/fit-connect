import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:fit_connect_mobile/features/exercise_records/data/exercise_repository.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_instance.dart';
import '../../../shared/fake_supabase_rest_server.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _exercisePath = '/rest/v1/exercise_records';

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

/// exercise_records の1行（PostgREST の応答）。[recordedAt] は端末のローカル時刻で渡す
Map<String, dynamic> _exerciseRow({
  String id = 'exercise-1',
  String exerciseType = 'walking',
  required DateTime recordedAt,
}) =>
    {
      'id': id,
      'client_id': _clientId,
      'exercise_type': exerciseType,
      'memo': null,
      'images': null,
      'duration': null,
      'distance': null,
      'calories': null,
      'recorded_at': _utc(recordedAt),
      'source': 'manual',
      'message_id': null,
      'created_at': '2026-11-29T00:00:00Z',
      'updated_at': '2026-11-29T00:00:00Z',
    };

/// 今週の絞り込み: [端末のローカルの今週の月曜 0:00, 翌週の月曜 0:00)（半開区間）
List<String> _thisWeekFilters(DateTime now) {
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
  return ['gte.${_utc(monday)}', 'lt.${_utc(nextMonday)}'];
}

// ExerciseRepository は既定で SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、PostgREST へ送る recorded_at の値（読み取りの範囲）を確かめる。
// 直接記録の書き込み（作成・更新・削除）は、偽サーバーへ向けた client を注入して確かめる。
//
// recorded_at は timestamptz で、DB のセッションの時間帯は UTC。時差の無い文字列
// （'2026-11-23T00:00:00.000'）は UTC として読まれるので、日本の端末では「今週」が月曜 9:00 から
// になる。期待値は端末のローカル時刻 → UTC の変換で作る（'...Z'）ので、どの時間帯の端末で
// 回しても同じことを確かめる。
void main() {
  final server = setUpFakeSupabaseInstance();

  group('ExerciseRepository.getExerciseRecords（期間の始まり）', () {
    for (final period in _periods) {
      test('${period.label}: 期間の始まり（端末のローカルの 0:00）を時差付きの UTC で送る', () async {
        server().respond(_exercisePath, []);

        // 日付の変わり目をまたいでも落ちないように、呼び出しの前後のどちらかと一致すればよい
        final before = _utc(period.getStartDate());
        await ExerciseRepository().getExerciseRecords(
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

  group('ExerciseRepository.getWeeklyExerciseData（週のデータ）', () {
    test('始まりと終わりを時差付きの UTC で送り、返った記録を端末のローカルの日付ごとにまとめる', () async {
      final start = DateTime(2026, 11, 23);
      final end = DateTime(2026, 11, 29, 23, 59, 59);
      server().respond(_exercisePath, [
        // 0:00〜8:59 の記録（日本の端末では UTC で前日になる時刻）も、その日にまとめる
        _exerciseRow(
          id: 'exercise-1',
          exerciseType: 'running',
          recordedAt: DateTime(2026, 11, 23, 8, 59),
        ),
        _exerciseRow(
          id: 'exercise-2',
          exerciseType: 'walking',
          recordedAt: DateTime(2026, 11, 23, 0, 30),
        ),
        _exerciseRow(
          id: 'exercise-3',
          exerciseType: 'strength_training',
          recordedAt: DateTime(2026, 11, 29, 23, 30),
        ),
      ]);

      final data = await ExerciseRepository().getWeeklyExerciseData(
        clientId: _clientId,
        startDate: start,
        endDate: end,
      );

      expect(data, {
        DateTime(2026, 11, 23): ['running', 'walking'],
        DateTime(2026, 11, 29): ['strength_training'],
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

  group('ExerciseRepository.getWeeklyExerciseCount（今週の件数）', () {
    test('端末のローカルの今週（月曜 0:00 から7日）を、時差付きの UTC・半開区間で送り、件数を返す', () async {
      server().respond(_exercisePath, [
        {'id': 'exercise-1'},
        {'id': 'exercise-2'},
      ]);

      // 日付の変わり目をまたいでも落ちないように、呼び出しの前後のどちらかと一致すればよい
      final before = _thisWeekFilters(DateTime.now());
      final count = await ExerciseRepository().getWeeklyExerciseCount(
        _clientId,
      );
      final after = _thisWeekFilters(DateTime.now());

      expect(count, 2);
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
  group('ExerciseRepository の直接記録の書き込み', () {
    late FakeSupabaseRestServer writes;
    late SupabaseClient client;
    late ExerciseRepository repository;

    setUp(() async {
      writes = await FakeSupabaseRestServer.start();
      client = writes.client();
      repository =
          ExerciseRepository(client: client, writeTimeout: _writeTimeout);
    });

    tearDown(() async {
      await client.dispose();
      await writes.close();
    });

    test('待つ上限の既定は recordWriteTimeout（20 秒）', () {
      expect(
        ExerciseRepository(client: client).writeTimeout,
        recordWriteTimeout,
      );
    });

    test(
        '作成: 端末で決めた id・client_id・種類・内容・時間・消費カロリー・source=manual を送り、'
        '日時（「今」）・message_id・created_at・updated_at は送らない。一覧と同じ列で読む', () async {
      writes.respond(
        _exercisePath,
        {
          ..._exerciseRow(
            id: _recordId,
            exerciseType: 'strength_training',
            recordedAt: DateTime(2026, 12, 5, 19, 30),
          ),
          'messages': null,
        },
        status: 201,
        method: 'POST',
      );

      final record = await repository.createExerciseRecord(
        id: _recordId,
        clientId: _clientId,
        exerciseType: 'strength_training',
        memo: 'スクワット',
        duration: 30,
        calories: 200,
      );

      expect(record.id, _recordId);
      expect(record.sourceMessage, isNull);
      final request = writes.requests.single;
      expect(request.method, 'POST');
      expect(request.path, _exercisePath);
      // 一覧の取得と同じく、元のメッセージを embed して読む（直接記録の行では null）
      expect(request.query['select'], '*,messages(tags,content)');
      // 「今」はサーバーの now() にする（端末の時計に頼らない）
      expect(request.body, {
        'id': _recordId,
        'client_id': _clientId,
        'exercise_type': 'strength_training',
        'memo': 'スクワット',
        'duration': 30,
        'calories': 200.0,
        'source': 'manual',
      });
    });

    test('作成: 日時を選んだときは、端末のローカルの日時を時差付きの UTC（末尾 Z）で送る', () async {
      // 日本の端末では UTC で前日の 15:30 になる時刻
      final recordedAt = DateTime(2026, 11, 29, 0, 30);
      writes.respond(
        _exercisePath,
        _exerciseRow(id: _recordId, recordedAt: recordedAt),
        status: 201,
        method: 'POST',
      );

      await repository.createExerciseRecord(
        id: _recordId,
        clientId: _clientId,
        exerciseType: 'cardio',
        recordedAt: recordedAt,
      );

      final body = writes.requests.single.body! as Map<String, dynamic>;
      // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
      expect(body['recorded_at'], endsWith('Z'));
      expect(body['recorded_at'], _utc(recordedAt));
    });

    test('作成: 送り直しが主キーの重複（23505）なら、前の試行の行を同じ列（embed 付き）で読み直して返す', () async {
      writes
        ..respond(
          _exercisePath,
          {
            'code': '23505',
            'details': 'Key (id)=($_recordId) already exists.',
            'hint': null,
            'message':
                'duplicate key value violates unique constraint "exercise_records_pkey"',
          },
          status: 409,
          method: 'POST',
        )
        ..respond(
          _exercisePath,
          [
            {
              ..._exerciseRow(
                id: _recordId,
                exerciseType: 'cardio',
                recordedAt: DateTime(2026, 12, 5, 19, 30),
              ),
              'messages': null,
            },
          ],
          method: 'GET',
        );

      final record = await repository.createExerciseRecord(
        id: _recordId,
        clientId: _clientId,
        exerciseType: 'cardio',
        duration: 20,
      );

      expect(record.id, _recordId);
      expect(writes.requests.map((r) => r.method), ['POST', 'GET']);
      final read = writes.requests[1];
      expect(read.query['id'], 'eq.$_recordId');
      expect(read.query['client_id'], 'eq.$_clientId');
      expect(read.query['select'], '*,messages(tags,content)');
    });

    test('作成: 応答が無ければ、上限（writeTimeout）で TimeoutException', () async {
      writes.hang(_exercisePath, method: 'POST');

      await expectLater(
        repository.createExerciseRecord(
          id: _recordId,
          clientId: _clientId,
          exerciseType: 'cardio',
          duration: 20,
        ),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('更新: 渡した列だけを送り（null は空にする）、行は id で絞って、一覧と同じ列で読む', () async {
      writes.respond(
        _exercisePath,
        _exerciseRow(id: _recordId, recordedAt: DateTime(2026, 12, 5, 19, 30)),
        method: 'PATCH',
      );

      await repository.updateExerciseRecordColumns(_recordId, {
        'exercise_type': 'cardio',
        'memo': null,
        'calories': null,
        'duration': 45,
      });

      final request = writes.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _exercisePath);
      expect(request.query['id'], 'eq.$_recordId');
      expect(request.query['select'], '*,messages(tags,content)');
      expect(request.body, {
        'exercise_type': 'cardio',
        'memo': null,
        'calories': null,
        'duration': 45,
      });
    });

    test('更新: 渡した記録日時を時差付きの UTC で書く', () async {
      final recordedAt = DateTime(2026, 11, 29, 8, 59);
      writes.respond(
        _exercisePath,
        _exerciseRow(id: _recordId, recordedAt: recordedAt),
        method: 'PATCH',
      );

      await repository.updateExerciseRecordColumns(
        _recordId,
        {'recorded_at': recordedAt},
      );

      final request = writes.requests.single;
      expect(request.query['id'], 'eq.$_recordId');
      expect(request.body, {'recorded_at': _utc(recordedAt)});
    });

    test('削除: 行を id で絞って DELETE する', () async {
      writes.respond(_exercisePath, null, status: 204, method: 'DELETE');

      await repository.deleteExerciseRecord(_recordId);

      final request = writes.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, _exercisePath);
      expect(request.query['id'], 'eq.$_recordId');
    });
  });
}
