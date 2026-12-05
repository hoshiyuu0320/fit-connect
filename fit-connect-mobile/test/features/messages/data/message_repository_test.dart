import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient;

import 'package:fit_connect_mobile/features/messages/data/message_repository.dart';

import '../../../shared/fake_supabase_rest_server.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _trainerId = '11111111-1111-1111-1111-111111111111';
const _messageId = '33333333-3333-4333-8333-333333333333';
const _messagesPath = '/rest/v1/messages';
const _canEditPath = '/rest/v1/rpc/can_edit_message';

/// messages の 1 行（PostgREST が返す形）
Map<String, dynamic> _row({
  String id = _messageId,
  String content = '#体重 62.4kg',
  String createdAt = '2026-11-28T10:00:00Z',
}) =>
    {
      'id': id,
      'sender_id': _clientId,
      'receiver_id': _trainerId,
      'sender_type': 'client',
      'receiver_type': 'trainer',
      'content': content,
      'image_urls': null,
      'tags': ['#体重'],
      'reply_to_message_id': null,
      'created_at': createdAt,
      'read_at': null,
      'edited_at': null,
      'is_edited': false,
      'updated_at': createdAt,
      'metadata': null,
    };

/// 同じ id の 2 回目の INSERT で PostgREST が返す本文（409）
Map<String, dynamic> _duplicateKey({String constraint = 'messages_pkey'}) => {
      'code': '23505',
      'details': 'Key (id)=($_messageId) already exists.',
      'hint': null,
      'message': 'duplicate key value violates unique constraint "$constraint"',
    };

/// MessageRepository の送信（端末で決めた id・時間切れ・送り直しの重複）を、本物の SupabaseClient を
/// 偽サーバーへ向けて確かめる
void main() {
  late FakeSupabaseRestServer server;
  late SupabaseClient client;
  late MessageRepository repository;

  setUp(() async {
    server = await FakeSupabaseRestServer.start();
    client = server.client();
    repository = MessageRepository(
      client: client,
      // 時間切れの確認を待たせない
      timeout: const Duration(milliseconds: 300),
    );
  });

  tearDown(() async {
    await client.dispose();
    await server.close();
  });

  Future<void> send({String id = _messageId}) => repository.sendMessage(
        id: id,
        senderId: _clientId,
        receiverId: _trainerId,
        senderType: 'client',
        receiverType: 'trainer',
        content: '#体重 62.4kg',
        tags: ['#体重'],
      );

  test('待つ上限の既定は 20 秒', () {
    expect(MessageRepository.sendTimeout, const Duration(seconds: 20));
    expect(MessageRepository(client: client).timeout,
        MessageRepository.sendTimeout);
  });

  group('sendMessage', () {
    test('端末で決めた id を INSERT の本文に入れ、登録された行を返す', () async {
      server.respond(_messagesPath, _row(), status: 201, method: 'POST');

      final message = await repository.sendMessage(
        id: _messageId,
        senderId: _clientId,
        receiverId: _trainerId,
        senderType: 'client',
        receiverType: 'trainer',
        content: '#体重 62.4kg',
        tags: ['#体重'],
      );

      expect(message.id, _messageId);
      final insert = server.requests.single;
      expect(insert.method, 'POST');
      expect(insert.path, _messagesPath);
      final body = insert.body! as Map<String, dynamic>;
      expect(body['id'], _messageId);
      expect(body['sender_id'], _clientId);
      expect(body['receiver_id'], _trainerId);
      expect(body['content'], '#体重 62.4kg');
      expect(body['tags'], ['#体重']);
      expect(body['is_edited'], false);
    });

    test('応答が無いまま上限を過ぎたら TimeoutException（待ち続けない）', () async {
      server.hang(_messagesPath, method: 'POST');

      await expectLater(send(), throwsA(isA<TimeoutException>()));
      expect(server.requests.map((r) => r.method), ['POST']);
    });

    test('主キー（messages_pkey）の重複（23505）なら、前の試行が登録した行を読んで、送れた結果として返す', () async {
      // 前の試行がもう登録していた（応答の前に時間切れになった）。既存の行の送信時刻は前の試行のもの
      server
        ..respond(_messagesPath, _duplicateKey(), status: 409, method: 'POST')
        ..respond(
          _messagesPath,
          [_row(createdAt: '2026-11-28T09:59:00Z')],
          method: 'GET',
        );

      final message = await repository.sendMessage(
        id: _messageId,
        senderId: _clientId,
        receiverId: _trainerId,
        senderType: 'client',
        receiverType: 'trainer',
        content: '#体重 62.4kg',
        tags: ['#体重'],
      );

      expect(message.id, _messageId);
      expect(message.createdAt.toUtc(), DateTime.utc(2026, 11, 28, 9, 59));
      expect(server.requests.map((r) => r.method), ['POST', 'GET']);
      // 読むのは同じ id の、自分が送った行だけ
      final read = server.requests[1];
      expect(read.path, _messagesPath);
      expect(read.query['id'], 'eq.$_messageId');
      expect(read.query['sender_id'], 'eq.$_clientId');
    });

    test('重複の行が読めない（自分の送信でない・見えない）ときは、重複のエラーをそのまま投げる', () async {
      server
        ..respond(_messagesPath, _duplicateKey(), status: 409, method: 'POST')
        ..respond(_messagesPath, <Object>[], method: 'GET');

      await expectLater(
        send(),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '23505')),
      );
    });

    test('主キー以外の一意制約の重複は、送れた扱いにせずそのまま投げる（読み直さない）', () async {
      server.respond(
        _messagesPath,
        _duplicateKey(constraint: 'messages_other_key'),
        status: 409,
        method: 'POST',
      );

      await expectLater(
        send(),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '23505')),
      );
      expect(server.requests.map((r) => r.method), ['POST']);
    });

    test('ほかのエラー（ガードの拒否など）はそのまま投げる（読み直さない）', () async {
      server.respond(
        _messagesPath,
        {
          'code': '42501',
          'details': null,
          'hint': null,
          'message': 'MESSAGES_RECEIVER_NOT_COUNTERPART',
        },
        status: 403,
        method: 'POST',
      );

      await expectLater(
        send(),
        throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );
      expect(server.requests.map((r) => r.method), ['POST']);
    });

    test('重複の行を読み直す問い合わせも、応答が無ければ時間切れにする', () async {
      server
        ..respond(_messagesPath, _duplicateKey(), status: 409, method: 'POST')
        ..hang(_messagesPath, method: 'GET');

      await expectLater(send(), throwsA(isA<TimeoutException>()));
      expect(server.requests.map((r) => r.method), ['POST', 'GET']);
    });
  });

  group('editMessage', () {
    test('編集できるかの確認に応答が無ければ TimeoutException（入力エリアが本文を残す）', () async {
      server.hang(_canEditPath);

      await expectLater(
        repository.editMessage(messageId: _messageId, newContent: '訂正'),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('更新に応答が無ければ TimeoutException', () async {
      server
        ..respond(_canEditPath, true)
        ..hang(_messagesPath, method: 'PATCH');

      await expectLater(
        repository.editMessage(messageId: _messageId, newContent: '訂正'),
        throwsA(isA<TimeoutException>()),
      );
      expect(server.requests.map((r) => r.method), ['POST', 'PATCH']);
    });

    test('編集できる時間を過ぎていたら null（更新しない）', () async {
      server.respond(_canEditPath, false);

      expect(
        await repository.editMessage(messageId: _messageId, newContent: '訂正'),
        isNull,
      );
      expect(server.requests.map((r) => r.path), [_canEditPath]);
    });

    test('編集できるとき: 本文と、edited_at（今の時刻・時差付きの UTC）を書く', () async {
      // edited_at は timestamptz。時差の無い文字列は UTC として読まれ、日本の端末では 9 時間先になる
      // （DB の書き込みガードは本文が変わると now() で上書きするが、送る値も時差付きの UTC にそろえる）
      server
        ..respond(_canEditPath, true)
        ..respond(_messagesPath, _row(content: '訂正'), method: 'PATCH');

      final before = DateTime.now();
      final edited = await repository.editMessage(
        messageId: _messageId,
        newContent: '訂正',
      );
      final after = DateTime.now();

      expect(edited, isNotNull);
      expect(server.requests.map((r) => r.method), ['POST', 'PATCH']);
      final update = server.requests[1];
      expect(update.path, _messagesPath);
      expect(update.query['id'], 'eq.$_messageId');
      final body = update.body! as Map<String, dynamic>;
      expect(body['content'], '訂正');
      expect(body['is_edited'], true);
      final sent = body['edited_at'] as String;
      // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
      expect(sent, endsWith('Z'));
      final sentAt = DateTime.parse(sent);
      expect(sentAt.isBefore(before), isFalse);
      expect(sentAt.isAfter(after), isFalse);
    });
  });
}
