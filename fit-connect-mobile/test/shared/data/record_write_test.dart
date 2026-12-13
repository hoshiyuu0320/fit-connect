import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'package:fit_connect_mobile/shared/data/record_write.dart';

import '../fake_supabase_rest_server.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _table = 'weight_records';
const _path = '/rest/v1/weight_records';

/// 時間切れの確認を待たせない
const _timeout = Duration(milliseconds: 300);

/// weight_records の 1 行（PostgREST が返す形）
Map<String, dynamic> _row({
  double weight = 64.8,
  String? notes = '朝イチ',
  String recordedAt = '2026-12-05T22:30:00Z',
}) =>
    {
      'id': _recordId,
      'client_id': _clientId,
      'weight': weight,
      'notes': notes,
      'recorded_at': recordedAt,
      'source': 'manual',
      'message_id': null,
      'created_at': recordedAt,
      'updated_at': recordedAt,
    };

/// 端末で決めた id の行（INSERT の本文）
Map<String, dynamic> _insertRow() => {
      'id': _recordId,
      'client_id': _clientId,
      'weight': 64.8,
      'notes': '朝イチ',
      'source': 'manual',
    };

/// 同じ id の 2 回目の INSERT で PostgREST が返す本文（409）
Map<String, dynamic> _duplicateKey(
        {String constraint = 'weight_records_pkey'}) =>
    {
      'code': '23505',
      'details': 'Key (id)=($_recordId) already exists.',
      'hint': null,
      'message': 'duplicate key value violates unique constraint "$constraint"',
    };

/// DB の書き込みのガード（5.14）の拒否で PostgREST が返す本文（403）
Map<String, dynamic> _guardRejection(String code) => {
      'code': '42501',
      'details': 'table=weight_records',
      'hint': 'ガードの説明',
      'message': code,
    };

/// 記録の書き込みの共通部分（端末で決めた id・送り直しの重複・直せる列・時間切れ・拒否の見分け）を、
/// 本物の SupabaseClient を偽のサーバーへ向けて確かめる
void main() {
  late FakeSupabaseRestServer server;
  late SupabaseClient client;

  setUp(() async {
    server = await FakeSupabaseRestServer.start();
    client = server.client();
  });

  tearDown(() async {
    await client.dispose();
    await server.close();
  });

  test('待つ上限は 20 秒', () {
    expect(recordWriteTimeout, const Duration(seconds: 20));
  });

  group('insertOwnRecord', () {
    Future<Map<String, dynamic>> insert({
      Map<String, dynamic>? row,
      String columns = '*',
    }) =>
        insertOwnRecord(
          client: client,
          table: _table,
          row: row ?? _insertRow(),
          columns: columns,
          timeout: _timeout,
        );

    test('行をそのまま INSERT し、登録された行を返す', () async {
      server.respond(_path, _row(), status: 201, method: 'POST');

      final row = await insert();

      expect(row['id'], _recordId);
      final request = server.requests.single;
      expect(request.method, 'POST');
      expect(request.path, _path);
      expect(request.query['select'], '*');
      expect(request.body, _insertRow());
    });

    test('id か client_id が無いときは ArgumentError（送らない）', () async {
      await expectLater(
        insert(row: {..._insertRow()}..remove('id')),
        throwsArgumentError,
      );
      await expectLater(
        insert(row: {..._insertRow(), 'id': ''}),
        throwsArgumentError,
      );
      await expectLater(
        insert(row: {..._insertRow()}..remove('client_id')),
        throwsArgumentError,
      );
      expect(server.requests, isEmpty);
    });

    test('主キー（<table>_pkey）の重複（23505）なら、同じ id・client_id の行を同じ列で読み直して返す',
        () async {
      // 前の試行がもう登録していた（応答の前に時間切れになった）。登録済みの行は前の試行のもの
      server
        ..respond(_path, _duplicateKey(), status: 409, method: 'POST')
        ..respond(
          _path,
          [_row(recordedAt: '2026-12-05T22:29:00Z')],
          method: 'GET',
        );

      final row = await insert(columns: '*, messages(tags, content)');

      expect(row['id'], _recordId);
      expect(row['recorded_at'], '2026-12-05T22:29:00Z');
      expect(server.requests.map((r) => r.method), ['POST', 'GET']);
      final read = server.requests[1];
      expect(read.path, _path);
      expect(read.query['id'], 'eq.$_recordId');
      expect(read.query['client_id'], 'eq.$_clientId');
      // INSERT と同じ列で読む（運動の記録は元のメッセージを embed して返す）
      expect(read.query['select'], '*,messages(tags,content)');
      expect(server.requests[0].query['select'], '*,messages(tags,content)');
    });

    test('読み直しで行が無ければ、元の重複のエラーを投げる', () async {
      server
        ..respond(_path, _duplicateKey(), status: 409, method: 'POST')
        ..respond(_path, <Object>[], method: 'GET');

      await expectLater(
        insert(),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '23505')),
      );
      expect(server.requests.map((r) => r.method), ['POST', 'GET']);
    });

    test('主キー以外の一意制約の重複（23505）は、読み直さずにそのまま投げる', () async {
      server.respond(
        _path,
        _duplicateKey(constraint: 'weight_records_other_key'),
        status: 409,
        method: 'POST',
      );

      await expectLater(
        insert(),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '23505')),
      );
      expect(server.requests.map((r) => r.method), ['POST']);
    });

    test('ガードの拒否（42501）は、読み直さずにそのまま投げる', () async {
      server.respond(
        _path,
        _guardRejection('RECORDS_SOURCE_FORBIDDEN'),
        status: 403,
        method: 'POST',
      );

      await expectLater(
        insert(),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '42501')
            .having((e) => e.message, 'message', 'RECORDS_SOURCE_FORBIDDEN')),
      );
      expect(server.requests.map((r) => r.method), ['POST']);
    });

    test('INSERT に応答が無ければ TimeoutException（待ち続けない）', () async {
      server.hang(_path, method: 'POST');

      await expectLater(insert(), throwsA(isA<TimeoutException>()));
      expect(server.requests.map((r) => r.method), ['POST']);
    });

    test('重複の行を読み直す問い合わせも、応答が無ければ TimeoutException', () async {
      server
        ..respond(_path, _duplicateKey(), status: 409, method: 'POST')
        ..hang(_path, method: 'GET');

      await expectLater(insert(), throwsA(isA<TimeoutException>()));
      expect(server.requests.map((r) => r.method), ['POST', 'GET']);
    });
  });

  group('recordEditableColumns', () {
    test('DB の書き込みのガード（5.14）で顧客が直せる列と同じ', () {
      expect(recordEditableColumns, {
        'weight_records': {'weight', 'notes', 'recorded_at'},
        'meal_records': {
          'meal_type',
          'notes',
          'images',
          'calories',
          'protein_g',
          'fat_g',
          'carbs_g',
          'estimated_by_ai',
          'ai_foods',
          'ai_source',
          'recorded_at',
        },
        'exercise_records': {
          'exercise_type',
          'memo',
          'images',
          'duration',
          'distance',
          'calories',
          'recorded_at',
        },
      });
    });
  });

  group('updateOwnRecordColumns', () {
    Future<Map<String, dynamic>> update(
      Map<String, Object?> changes, {
      String table = _table,
    }) =>
        updateOwnRecordColumns(
          client: client,
          table: table,
          id: _recordId,
          changes: changes,
          timeout: _timeout,
        );

    test('渡した列だけを PATCH で送り、id で絞って、直したあとの行を返す。null はそのまま送る（列を空にする）', () async {
      server.respond(_path, _row(weight: 64.6, notes: null), method: 'PATCH');

      final row = await update({'weight': 64.6, 'notes': null});

      expect(row['weight'], 64.6);
      final request = server.requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _path);
      expect(request.query['id'], 'eq.$_recordId');
      expect(request.query['select'], '*');
      expect(request.body, {'weight': 64.6, 'notes': null});
      expect(
          (request.body! as Map<String, dynamic>).containsKey('notes'), isTrue);
    });

    test('日時（DateTime）は時差付きの UTC（末尾 Z）で送る', () async {
      // 日本の端末では UTC で前日の 15:30 になる時刻
      final recordedAt = DateTime(2026, 12, 5, 0, 30);
      server.respond(_path, _row(), method: 'PATCH');

      await update({'recorded_at': recordedAt});

      final sent = (server.requests.single.body!
          as Map<String, dynamic>)['recorded_at'] as String;
      // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
      expect(sent, endsWith('Z'));
      expect(sent, recordedAt.toUtc().toIso8601String());
      expect(DateTime.parse(sent).isAtSameMomentAs(recordedAt), isTrue);
    });

    test('直す列が無いときは ArgumentError（送らない）', () async {
      await expectLater(update({}), throwsArgumentError);
      expect(server.requests, isEmpty);
    });

    test('直せない列（source・message_id・client_id など）を含むときは ArgumentError（送らない）',
        () async {
      for (final column in [
        'source',
        'message_id',
        'client_id',
        'id',
        'created_at',
        'updated_at',
      ]) {
        await expectLater(
          update({'weight': 64.6, column: null}),
          throwsArgumentError,
          reason: column,
        );
      }
      // ほかの表の直せる列も、その表では直せない
      await expectLater(update({'meal_type': 'lunch'}), throwsArgumentError);
      // 直せる列の決まりが無い表
      await expectLater(
        update({'weight': 64.6}, table: 'sleep_records'),
        throwsArgumentError,
      );
      expect(server.requests, isEmpty);
    });

    test('応答が無ければ TimeoutException', () async {
      server.hang(_path, method: 'PATCH');

      await expectLater(
        update({'weight': 64.6}),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('ガードの拒否はそのまま投げる', () async {
      server.respond(
        _path,
        _guardRejection('RECORDS_UPDATE_FORBIDDEN'),
        status: 403,
        method: 'PATCH',
      );

      await expectLater(
        update({'weight': 64.6}),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );
    });
  });

  group('deleteOwnRecord', () {
    Future<void> delete() => deleteOwnRecord(
          client: client,
          table: _table,
          id: _recordId,
          timeout: _timeout,
        );

    test('id で絞って DELETE する。消えた行が 0 でも成功（前の試行で消えていた）', () async {
      // PostgREST は返す行を頼まない DELETE に、消えた件数によらず 204（本文なし）を返す
      server.respond(_path, null, status: 204, method: 'DELETE');

      await delete();

      final request = server.requests.single;
      expect(request.method, 'DELETE');
      expect(request.path, _path);
      expect(request.query['id'], 'eq.$_recordId');
    });

    test('応答が無ければ TimeoutException', () async {
      server.hang(_path, method: 'DELETE');

      await expectLater(delete(), throwsA(isA<TimeoutException>()));
    });

    test('ガードの拒否（メッセージ・ヘルスケアの行）はそのまま投げる', () async {
      server.respond(
        _path,
        _guardRejection('RECORDS_DELETE_FORBIDDEN'),
        status: 403,
        method: 'DELETE',
      );

      await expectLater(
        delete(),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );
    });
  });

  group('recordWriteRejectionOf', () {
    test('42501 と固定のコード: そのコードの拒否', () {
      for (final code in [
        'RECORDS_SOURCE_FORBIDDEN',
        'RECORDS_MESSAGE_ID_FORBIDDEN',
        'RECORDS_UPDATE_FORBIDDEN',
        'RECORDS_COLUMN_LOCKED',
        'RECORDS_DELETE_FORBIDDEN',
      ]) {
        final rejection = recordWriteRejectionOf(
          PostgrestException(message: code, code: '42501'),
        );
        expect(rejection, isNotNull, reason: code);
        expect(rejection!.code, code);
        expect(rejection.isRecordedAtOutOfRange, isFalse, reason: code);
      }
    });

    test('42501 と日時の範囲の外: isRecordedAtOutOfRange', () {
      final rejection = recordWriteRejectionOf(
        const PostgrestException(
          message: 'RECORDS_RECORDED_AT_OUT_OF_RANGE',
          code: '42501',
        ),
      );

      expect(rejection?.code, 'RECORDS_RECORDED_AT_OUT_OF_RANGE');
      expect(rejection?.isRecordedAtOutOfRange, isTrue);
    });

    test('42501 と RLS の文: 拒否だが、コードは null', () {
      final rejection = recordWriteRejectionOf(
        const PostgrestException(
          message:
              'new row violates row-level security policy for table "weight_records"',
          code: '42501',
        ),
      );

      expect(rejection, isNotNull);
      expect(rejection!.code, isNull);
      expect(rejection.isRecordedAtOutOfRange, isFalse);
    });

    test('42501 でない失敗は拒否ではない（null。通信の失敗・時間切れは送り直せる）', () {
      expect(
        recordWriteRejectionOf(PostgrestException(
          message: _duplicateKey()['message'] as String,
          code: '23505',
        )),
        isNull,
      );
      expect(
        recordWriteRejectionOf(TimeoutException('記録', _timeout)),
        isNull,
      );
      expect(
        recordWriteRejectionOf(const SocketException('Connection refused')),
        isNull,
      );
      expect(recordWriteRejectionOf(StateError('other')), isNull);
    });

    test('偽のサーバーの 403（ガードの拒否の本文）から、固定のコードを読み取る', () async {
      server.respond(
        _path,
        _guardRejection('RECORDS_RECORDED_AT_OUT_OF_RANGE'),
        status: 403,
        method: 'POST',
      );

      final error = await insertOwnRecord(
        client: client,
        table: _table,
        row: _insertRow(),
        timeout: _timeout,
      ).then<Object?>((_) => null, onError: (Object e) => e);

      final rejection = recordWriteRejectionOf(error!);
      expect(rejection?.code, 'RECORDS_RECORDED_AT_OUT_OF_RANGE');
      expect(rejection?.isRecordedAtOutOfRange, isTrue);
    });
  });
}
