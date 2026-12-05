import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/exercise_records/data/exercise_repository.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_instance.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _exercisePath = '/rest/v1/exercise_records';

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

// ExerciseRepository は SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、PostgREST へ送る recorded_at の値（読み取りの範囲と書き込む値）を確かめる。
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

  group('ExerciseRepository の書き込み（recorded_at）', () {
    test('作成: 渡した記録日時（端末のローカル）を時差付きの UTC で書く', () async {
      // 日本の端末では UTC で前日の 15:30 になる時刻
      final recordedAt = DateTime(2026, 11, 29, 0, 30);
      server().respond(_exercisePath, _exerciseRow(recordedAt: recordedAt));

      await ExerciseRepository().createExerciseRecord(
        clientId: _clientId,
        exerciseType: 'walking',
        recordedAt: recordedAt,
      );

      final request = server().requests.single;
      expect(request.method, 'POST');
      expect(request.path, _exercisePath);
      final body = request.body as Map<String, dynamic>;
      expect(body['recorded_at'], _utc(recordedAt));
      expect(body['client_id'], _clientId);
      expect(body['exercise_type'], 'walking');
      expect(body['source'], 'manual');
    });

    test('作成: 記録日時を省くと、今の時刻を時差付きの UTC で書く', () async {
      server().respond(_exercisePath, _exerciseRow(recordedAt: DateTime.now()));

      final before = DateTime.now();
      await ExerciseRepository().createExerciseRecord(
        clientId: _clientId,
        exerciseType: 'running',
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
        _exercisePath,
        _exerciseRow(id: 'exercise-9', recordedAt: recordedAt),
      );

      await ExerciseRepository().updateExerciseRecord(
        id: 'exercise-9',
        recordedAt: recordedAt,
      );

      final request = server().requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _exercisePath);
      expect(request.query['id'], 'eq.exercise-9');
      expect(request.body, {'recorded_at': _utc(recordedAt)});
    });
  });
}
