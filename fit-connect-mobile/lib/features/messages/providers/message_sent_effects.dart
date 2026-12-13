import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;

import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';

/// メッセージを送れたあとの処理（メッセージ画面の送信と、記録タブの「トレーナーにも送る」で共通）。
///
/// - 記録のリマインダー: 送ったタグ [tags] から今日記録した項目を推定し、今日の分を止める（予約し直しは待たない）
/// - 記録の連続: 記録になるタグなら、記録の作成を待たずに今日を記録済みとして見せる（送ってから 60 秒だけ）。
///   日付はサーバーが付けた送信時刻 [createdAt]（messages.created_at）で決める
///
/// 送れたときだけ、同じメッセージにつき 1 回だけ呼ぶこと（送り直しで同じ行が返ったときは呼ばない）。
/// その見張りは呼び出し側が持つ（メッセージ画面は PaginatedMessages）
void runMessageSentEffects(
  Ref ref, {
  required List<String> tags,
  required DateTime createdAt,
}) {
  ref.read(recordReminderSyncProvider).onMessageSent(tags);
  ref
      .read(recordStreakTagOverlayProvider.notifier)
      .onMessageSent(tags, createdAt: createdAt);
}
