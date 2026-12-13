import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/messages/providers/message_sent_effects.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';

import '../../record_reminders/fake_record_reminder_sync.dart';

/// 端末の今の時刻（記録の連続の先取りが、送ってからの時間を数える起点）。日本時間 11-23 23:59:50
final _deviceNow = DateTime.parse('2026-11-23T23:59:50+09:00');

/// サーバーが付けた送信時刻（messages.created_at）。日本時間ではもう 11-24
final _serverCreatedAt = DateTime.parse('2026-11-24T00:00:05+09:00');

/// provider の Ref（記録タブの service も、keepAlive の provider の Ref から呼ぶ）
final _refProvider = Provider<Ref>((ref) => ref);

/// メッセージを送れたあとの処理（メッセージ画面と記録タブの「トレーナーにも送る」で共通）。
/// PaginatedMessages からの呼び出し（1 通につき 1 回）は messages_provider_test.dart で確かめる
void main() {
  late FakeRecordReminderSync sync;
  late ProviderContainer container;

  setUp(() {
    sync = FakeRecordReminderSync();
    container = ProviderContainer(overrides: [
      currentClientIdProvider.overrideWith((ref) => 'client-1'),
      recordReminderSyncProvider.overrideWithValue(sync),
      recordStreakTagOverlayProvider
          .overrideWith(() => RecordStreakTagOverlay(now: () => _deviceNow)),
    ]);
    addTearDown(container.dispose);
  });

  test('記録になるタグなら、リマインダーへタグを渡し、記録の連続はサーバーの送信時刻の日付で先取りする', () {
    runMessageSentEffects(
      container.read(_refProvider),
      tags: const ['#食事:夕食'],
      createdAt: _serverCreatedAt,
    );

    expect(sync.sentTags, [
      ['#食事:夕食'],
    ]);
    expect(
      container.read(recordStreakTagOverlayProvider),
      (clientId: 'client-1', jstDateKey: '2026-11-24', sentAt: _deviceNow),
    );
  });

  test('タグなしなら、リマインダーへ空のタグを渡し（何も推定しない）、記録の連続は先取りしない', () {
    runMessageSentEffects(
      container.read(_refProvider),
      tags: const [],
      createdAt: _serverCreatedAt,
    );

    expect(sync.sentTags, [<String>[]]);
    expect(container.read(recordStreakTagOverlayProvider), isNull);
  });
}
