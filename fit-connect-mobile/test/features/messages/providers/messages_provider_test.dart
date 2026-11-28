import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/messages/data/message_repository.dart';
import 'package:fit_connect_mobile/features/messages/models/message_model.dart';
import 'package:fit_connect_mobile/features/messages/providers/messages_provider.dart';
import 'package:fit_connect_mobile/features/messages/providers/paginated_messages_state.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';

import '../../record_reminders/fake_record_reminder_sync.dart';
import '../messages_test_support.dart';

/// 端末の今の時刻（記録の連続の先取りが、送ってからの時間を数える起点）。日本時間 11-23 23:59:50
final _deviceNow = DateTime.parse('2026-11-23T23:59:50+09:00');

/// サーバーが付けた送信時刻（messages.created_at）。端末の時計より 15 秒進んでいて、日本時間ではもう 11-24
final _serverCreatedAt = DateTime.parse('2026-11-24T00:00:05+09:00');

/// PaginatedMessages.sendMessage が、送れたメッセージのタグを記録のリマインダーと
/// 記録の連続の先取りへ渡すテスト。
///
/// 送信の本体（sendMessage）は本物を使い、読み込み（build）・リポジトリ・ログイン・
/// 予約し直し・端末の時計を偽物に差し替える（Supabase には出ない）。
class _EmptyMessages extends PaginatedMessages {
  @override
  Future<PaginatedMessagesState> build() async => PaginatedMessagesState.empty;
}

/// 送信・読み込み・Realtime の購読だけを扱うリポジトリ（ほかのメソッドは呼ばれない）。
/// 送れたメッセージは受け取った id の行で、送信時刻（created_at）は [_serverCreatedAt]
class _FakeMessageRepository implements MessageRepository {
  /// 渡すと送信がこの例外で失敗する
  Object? sendError;

  /// 渡すと、送信の応答をこれが完了するまで返さない（Realtime の INSERT を先に届けるため）
  Completer<void>? holdResponse;

  /// 送信で受け取った id（失敗した試行も含む）
  final sentIds = <String>[];

  /// 購読で受け取った「INSERT が届いたとき」のコールバック（Realtime の代わりに呼ぶ）
  void Function(Message message)? deliverInsert;

  @override
  Future<Message> sendMessage({
    required String id,
    required String senderId,
    required String receiverId,
    required String senderType,
    required String receiverType,
    String? content,
    List<String>? imageUrls,
    List<String>? tags,
    String? replyToMessageId,
    Map<String, dynamic>? metadata,
  }) async {
    sentIds.add(id);
    final hold = holdResponse;
    if (hold != null) await hold.future;
    final error = sendError;
    if (error != null) throw error;
    return _sentRow(id: id, content: content ?? '', tags: tags);
  }

  @override
  Future<List<Message>> fetchMessages({
    required String userId,
    required String otherUserId,
    int limit = 30,
    DateTime? before,
  }) async =>
      [];

  @override
  RealtimeChannel subscribeToMessages({
    required String userId,
    required String otherUserId,
    required void Function(Message message) onInsert,
    required void Function(Message message) onUpdate,
  }) {
    deliverInsert = onInsert;
    return _FakeChannel();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeChannel implements RealtimeChannel {
  @override
  Future<String> unsubscribe([Duration? timeout]) async => 'ok';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// サーバーに登録された自分のメッセージの行（送信の応答・Realtime の INSERT・送り直しで返る既存の行）
Message _sentRow({
  required String id,
  String content = '#体重 62.4kg',
  List<String>? tags = const ['#体重'],
}) =>
    testMessage(
      id: id,
      mine: true,
      content: content,
      at: _serverCreatedAt,
      tags: tags,
    );

void main() {
  late _FakeMessageRepository repository;
  late FakeRecordReminderSync sync;
  late ProviderContainer container;

  /// [messages] は読み込み（build）を偽物にするか。null なら本物の build（読み込みは空・Realtime は偽物）
  Future<ProviderContainer> makeContainer({
    PaginatedMessages Function()? messages = _EmptyMessages.new,
  }) async {
    final c = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(FakeAuth.new),
      currentTrainerIdProvider.overrideWith((ref) => testTrainerId),
      currentClientIdProvider.overrideWith((ref) => testClientId),
      messageRepositoryProvider.overrideWithValue(repository),
      if (messages != null) paginatedMessagesProvider.overrideWith(messages),
      recordReminderSyncProvider.overrideWithValue(sync),
      recordStreakTagOverlayProvider
          .overrideWith(() => RecordStreakTagOverlay(now: () => _deviceNow)),
    ]);
    addTearDown(c.dispose);
    // autoDispose なので購読して保つ
    c.listen(authNotifierProvider, (_, __) {});
    c.listen(paginatedMessagesProvider, (_, __) {});
    await c.read(authNotifierProvider.future);
    await c.read(paginatedMessagesProvider.future);
    return c;
  }

  setUp(() async {
    repository = _FakeMessageRepository();
    sync = FakeRecordReminderSync();
    container = await makeContainer();
  });

  PaginatedMessages notifier() =>
      container.read(paginatedMessagesProvider.notifier);

  List<Message> shownMessages() =>
      container.read(paginatedMessagesProvider).requireValue.messages;

  test('送れたら、送ったタグを記録のリマインダーへ渡す', () async {
    await notifier().sendMessage(
      id: 'sent-1',
      content: '#食事:夕食 カレーライス',
      tags: ['#食事:夕食'],
    );

    expect(sync.sentTags, [
      ['#食事:夕食'],
    ]);
    // 送ったメッセージは画面にも出ている（これまでどおり）
    expect(shownMessages().single.id, 'sent-1');
  });

  test('端末で決めた id をそのままリポジトリへ渡す（messages.id になる）', () async {
    await notifier().sendMessage(id: 'client-made-id', content: 'こんにちは');

    expect(repository.sentIds, ['client-made-id']);
    expect(shownMessages().single.id, 'client-made-id');
  });

  test('タグなしで送ったときは、空のタグを渡す（何も推定しない）', () async {
    await notifier().sendMessage(id: 'sent-1', content: 'こんにちは');

    expect(sync.sentTags, [<String>[]]);
  });

  test('送れなかったら渡さない（例外はそのまま投げる）', () async {
    repository.sendError = Exception('network');

    await expectLater(
      notifier()
          .sendMessage(id: 'sent-1', content: '#体重 62.4kg', tags: ['#体重']),
      throwsException,
    );

    expect(sync.sentTags, isEmpty);
    expect(sync.log, isEmpty);
    expect(container.read(recordStreakTagOverlayProvider), isNull);
    expect(shownMessages(), isEmpty);
  });

  group('送り直し（同じ id）', () {
    test('時間切れのあと同じ id で送り直して既存の行が返ったら、一覧は 1 件・送ったあとの処理は 1 回だけ', () async {
      // 1 回目: 応答の前に時間切れ（実はサーバーには届いている）
      repository.sendError = TimeoutException('no response');
      await expectLater(
        notifier().sendMessage(id: 'm-1', content: '#体重 62.4kg', tags: ['#体重']),
        throwsA(isA<TimeoutException>()),
      );
      expect(sync.sentTags, isEmpty);
      expect(container.read(recordStreakTagOverlayProvider), isNull);
      expect(shownMessages(), isEmpty);

      // 2 回目: 同じ id の INSERT は主キーの重複になり、リポジトリは既存の行を返す
      repository.sendError = null;
      await notifier()
          .sendMessage(id: 'm-1', content: '#体重 62.4kg', tags: ['#体重']);

      expect(repository.sentIds, ['m-1', 'm-1']);
      expect(shownMessages().map((m) => m.id), ['m-1']);
      expect(sync.sentTags, [
        ['#体重'],
      ]);
      expect(
        container.read(recordStreakTagOverlayProvider),
        (clientId: testClientId, jstDateKey: '2026-11-24', sentAt: _deviceNow),
      );
    });

    test('送れたあとに同じ id でもう一度送れても（既存の行が返る）、一覧に二重に並べず、送ったあとの処理も 1 回だけ', () async {
      await notifier()
          .sendMessage(id: 'm-1', content: '#体重 62.4kg', tags: ['#体重']);
      await notifier()
          .sendMessage(id: 'm-1', content: '#体重 62.4kg', tags: ['#体重']);

      expect(shownMessages().map((m) => m.id), ['m-1']);
      expect(sync.sentTags, [
        ['#体重'],
      ]);
    });

    test('別の id なら別のメッセージとして足し、送ったあとの処理もそれぞれ動かす', () async {
      await notifier().sendMessage(id: 'm-1', content: 'こんにちは');
      await notifier().sendMessage(id: 'm-2', content: 'こんにちは');

      expect(shownMessages().map((m) => m.id), ['m-1', 'm-2']);
      expect(sync.sentTags, hasLength(2));
    });
  });

  group('Realtime の INSERT と送信の応答（本物の build）', () {
    setUp(() async {
      container = await makeContainer(messages: null);
      expect(repository.deliverInsert, isNotNull, reason: 'build で購読している');
    });

    test('INSERT が応答より先に届いても、一覧は 1 件（応答の行で置き換える）', () async {
      repository.holdResponse = Completer<void>();
      final sending = notifier()
          .sendMessage(id: 'm-1', content: '#体重 62.4kg', tags: ['#体重']);
      await Future<void>.delayed(Duration.zero);
      expect(repository.sentIds, ['m-1']);

      // 応答の前に、自分の INSERT が Realtime で届く
      repository.deliverInsert!(_sentRow(id: 'm-1'));
      expect(shownMessages().map((m) => m.id), ['m-1']);

      repository.holdResponse!.complete();
      await sending;

      expect(shownMessages().map((m) => m.id), ['m-1']);
      expect(sync.sentTags, [
        ['#体重'],
      ]);
    });

    test('INSERT が応答のあとに届いても、一覧は 1 件', () async {
      await notifier()
          .sendMessage(id: 'm-1', content: '#体重 62.4kg', tags: ['#体重']);
      repository.deliverInsert!(_sentRow(id: 'm-1'));

      expect(shownMessages().map((m) => m.id), ['m-1']);
    });
  });

  group('記録の連続の先取り', () {
    test('送れたら、記録になるタグなら (今のクライアント, サーバーの送信時刻の日本時間の日付, 端末の今の時刻) を覚える',
        () async {
      await notifier().sendMessage(
        id: 'sent-1',
        content: '#体重 62.4kg',
        tags: ['#体重'],
      );

      // 日付は端末の時計（まだ 11-23）でなく、サーバーの送信時刻（もう 11-24）で決まる
      expect(
        container.read(recordStreakTagOverlayProvider),
        (clientId: testClientId, jstDateKey: '2026-11-24', sentAt: _deviceNow),
      );
    });

    test('リマインダーでは対象外の #食事:間食 も、記録になるので覚える', () async {
      await notifier().sendMessage(
        id: 'sent-1',
        content: '#食事:間食 りんご',
        tags: ['#食事:間食'],
      );

      expect(
        container.read(recordStreakTagOverlayProvider),
        (clientId: testClientId, jstDateKey: '2026-11-24', sentAt: _deviceNow),
      );
    });

    test('タグなし・記録にならないタグなら覚えない', () async {
      await notifier().sendMessage(id: 'sent-1', content: 'こんにちは');
      await notifier()
          .sendMessage(id: 'sent-2', content: 'メモ', tags: ['#メモ', '#体重']);

      expect(container.read(recordStreakTagOverlayProvider), isNull);
    });
  });
}
