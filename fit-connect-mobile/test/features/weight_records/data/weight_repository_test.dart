import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:fit_connect_mobile/features/weight_records/data/weight_repository.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_instance.dart';
import '../../../shared/fake_supabase_rest_server.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _weightPath = '/rest/v1/weight_records';

/// 書き込みの時間切れの確認を待たせない
const _writeTimeout = Duration(milliseconds: 300);

/// weight_records の1行（PostgREST の応答）
Map<String, dynamic> _weightRow({
  double weight = 64.8,
  String? notes = '朝イチ',
  String source = 'manual',
  String recordedAt = '2026-12-05T22:30:00Z',
}) =>
    {
      'id': _recordId,
      'client_id': _clientId,
      'weight': weight,
      'notes': notes,
      'recorded_at': recordedAt,
      'source': source,
      'message_id': null,
      'created_at': recordedAt,
      'updated_at': recordedAt,
    };

/// 期間の始まりに使う絞り込み（今日・今週・今月・3ヶ月）
const _periods = [
  PeriodFilter.today,
  PeriodFilter.week,
  PeriodFilter.month,
  PeriodFilter.threeMonths,
];

/// 時差付きの UTC の ISO 文字列（'...Z'）。端末のローカル時刻から期待値を作るのに使う
String _utc(DateTime local) => local.toUtc().toIso8601String();

// WeightRepository は既定で SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、PostgREST へ送る recorded_at の値（読み取りの範囲）を確かめる。
// 書き込み（直接記録・ヘルスケアの取り込み）は、偽サーバーへ向けた client を注入して確かめる。
//
// recorded_at は timestamptz で、DB のセッションの時間帯は UTC。時差の無い文字列
// （'2026-11-29T00:00:00.000'）は UTC として読まれるので、日本の端末では境目が 9:00 にずれる。
// 期待値は端末のローカル時刻 → UTC の変換で作る（'...Z'）ので、どの時間帯の端末で回しても
// 同じことを確かめる（UTC の端末でも、Z の無い文字列は一致しない）。
void main() {
  final server = setUpFakeSupabaseInstance();

  group('WeightRepository.getWeightRecords（期間の始まり）', () {
    for (final period in _periods) {
      test('${period.label}: 期間の始まり（端末のローカルの 0:00）を時差付きの UTC で送る', () async {
        server().respond(_weightPath, []);

        // 日付の変わり目をまたいでも落ちないように、呼び出しの前後のどちらかと一致すればよい
        final before = _utc(period.getStartDate());
        await WeightRepository().getWeightRecords(
          clientId: _clientId,
          period: period,
        );
        final after = _utc(period.getStartDate());

        final request = server().requests.single;
        expect(request.method, 'GET');
        expect(request.path, _weightPath);
        expect(request.query['client_id'], 'eq.$_clientId');
        expect(
          request.uri.queryParametersAll['recorded_at'],
          anyOf(equals(['gte.$before']), equals(['gte.$after'])),
        );
      });
    }

    test('全期間: recorded_at で絞らない', () async {
      server().respond(_weightPath, []);

      await WeightRepository().getWeightRecords(
        clientId: _clientId,
        period: PeriodFilter.all,
      );

      final request = server().requests.single;
      expect(request.query['client_id'], 'eq.$_clientId');
      expect(request.uri.queryParametersAll['recorded_at'], isNull);
    });
  });

  // 書き込みは、テストごとの偽のサーバーへ向けた client を注入して確かめる
  // （メソッド付きの応答の登録が、Supabase.instance を使う上の読み取りのテストに残らないように）
  group('WeightRepository の書き込み', () {
    late FakeSupabaseRestServer writes;
    late SupabaseClient client;
    late WeightRepository repository;

    setUp(() async {
      writes = await FakeSupabaseRestServer.start();
      client = writes.client();
      repository =
          WeightRepository(client: client, writeTimeout: _writeTimeout);
    });

    tearDown(() async {
      await client.dispose();
      await writes.close();
    });

    group('直接記録', () {
      test('待つ上限の既定は recordWriteTimeout（20 秒）', () {
        expect(
          WeightRepository(client: client).writeTimeout,
          recordWriteTimeout,
        );
      });

      test(
          '作成: 端末で決めた id・client_id・体重・ひとこと・source=manual を送り、'
          '日時（「今」）・message_id・created_at・updated_at は送らない', () async {
        writes.respond(_weightPath, _weightRow(), status: 201, method: 'POST');

        final record = await repository.createWeightRecord(
          id: _recordId,
          clientId: _clientId,
          weight: 64.8,
          notes: '朝イチ',
        );

        expect(record.id, _recordId);
        expect(record.weight, 64.8);
        expect(record.source, 'manual');
        final request = writes.requests.single;
        expect(request.method, 'POST');
        expect(request.path, _weightPath);
        expect(request.query['select'], '*');
        // 「今」はサーバーの now() にする（端末の時計に頼らない）
        expect(request.body, {
          'id': _recordId,
          'client_id': _clientId,
          'weight': 64.8,
          'notes': '朝イチ',
          'source': 'manual',
        });
      });

      test('作成: 日時を選んだときは、端末のローカルの日時を時差付きの UTC（末尾 Z）で送る', () async {
        // 日本の端末では UTC で前日の 15:30 になる時刻
        final recordedAt = DateTime(2026, 12, 5, 0, 30);
        writes.respond(
          _weightPath,
          _weightRow(recordedAt: _utc(recordedAt)),
          status: 201,
          method: 'POST',
        );

        await repository.createWeightRecord(
          id: _recordId,
          clientId: _clientId,
          weight: 64.8,
          recordedAt: recordedAt,
        );

        final body = writes.requests.single.body! as Map<String, dynamic>;
        // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
        expect(body['recorded_at'], endsWith('Z'));
        expect(body['recorded_at'], _utc(recordedAt));
      });

      test('作成: 送り直しが主キーの重複（23505）なら、前の試行の行を読み直して返す（二重に作らない）', () async {
        writes
          ..respond(
            _weightPath,
            {
              'code': '23505',
              'details': 'Key (id)=($_recordId) already exists.',
              'hint': null,
              'message':
                  'duplicate key value violates unique constraint "weight_records_pkey"',
            },
            status: 409,
            method: 'POST',
          )
          ..respond(_weightPath, [_weightRow()], method: 'GET');

        final record = await repository.createWeightRecord(
          id: _recordId,
          clientId: _clientId,
          weight: 64.8,
          notes: '朝イチ',
        );

        expect(record.id, _recordId);
        expect(writes.requests.map((r) => r.method), ['POST', 'GET']);
        expect(writes.requests[1].query['id'], 'eq.$_recordId');
        expect(writes.requests[1].query['client_id'], 'eq.$_clientId');
      });

      test('作成: 応答が無ければ、上限（writeTimeout）で TimeoutException', () async {
        writes.hang(_weightPath, method: 'POST');

        await expectLater(
          repository.createWeightRecord(
            id: _recordId,
            clientId: _clientId,
            weight: 64.8,
          ),
          throwsA(isA<TimeoutException>()),
        );
      });

      test('更新: 渡した列だけを送り（null は空にする）、行は id で絞る', () async {
        writes.respond(
          _weightPath,
          _weightRow(weight: 64.6, notes: null),
          method: 'PATCH',
        );

        final record = await repository.updateWeightRecordColumns(
          _recordId,
          {'weight': 64.6, 'notes': null},
        );

        expect(record.weight, 64.6);
        expect(record.notes, isNull);
        final request = writes.requests.single;
        expect(request.method, 'PATCH');
        expect(request.path, _weightPath);
        expect(request.query['id'], 'eq.$_recordId');
        expect(request.body, {'weight': 64.6, 'notes': null});
      });

      test('更新: 渡した記録日時を時差付きの UTC で書く', () async {
        final recordedAt = DateTime(2026, 12, 5, 8, 59);
        writes.respond(
          _weightPath,
          _weightRow(recordedAt: _utc(recordedAt)),
          method: 'PATCH',
        );

        await repository.updateWeightRecordColumns(
          _recordId,
          {'recorded_at': recordedAt},
        );

        expect(writes.requests.single.body, {'recorded_at': _utc(recordedAt)});
      });

      test('削除: 行を id で絞って DELETE する', () async {
        writes.respond(_weightPath, null, status: 204, method: 'DELETE');

        await repository.deleteWeightRecord(_recordId);

        final request = writes.requests.single;
        expect(request.method, 'DELETE');
        expect(request.path, _weightPath);
        expect(request.query['id'], 'eq.$_recordId');
      });
    });

    // ヘルスケアの取り込み（health_sync_provider）の書き込みは、直接記録を入れても変えない
    group('ヘルスケアの取り込み（今のまま）', () {
      test(
          'createWeightRecordWithSource: 渡した source と日時（時差付きの UTC）を送り、id は送らない',
          () async {
        final recordedAt = DateTime(2026, 12, 5, 7, 0);
        writes.respond(
          _weightPath,
          _weightRow(source: 'healthkit', recordedAt: _utc(recordedAt)),
          status: 201,
          method: 'POST',
        );

        final record = await repository.createWeightRecordWithSource(
          clientId: _clientId,
          weight: 64.8,
          recordedAt: recordedAt,
          source: 'healthkit',
        );

        expect(record.source, 'healthkit');
        final request = writes.requests.single;
        expect(request.method, 'POST');
        expect(request.query['select'], '*');
        expect(request.body, {
          'client_id': _clientId,
          'weight': 64.8,
          'notes': null,
          'recorded_at': _utc(recordedAt),
          'source': 'healthkit',
        });
      });

      test('updateWeightRecord: 渡した項目だけを送り、null の項目は送らない', () async {
        final recordedAt = DateTime(2026, 12, 5, 7, 0);
        writes.respond(
          _weightPath,
          _weightRow(source: 'healthkit', weight: 64.2),
          method: 'PATCH',
        );

        await repository.updateWeightRecord(
          id: _recordId,
          weight: 64.2,
          recordedAt: recordedAt,
        );

        final request = writes.requests.single;
        expect(request.method, 'PATCH');
        expect(request.query['id'], 'eq.$_recordId');
        expect(request.body, {'weight': 64.2, 'recorded_at': _utc(recordedAt)});
      });
    });
  });
}
