import 'package:timezone/timezone.dart' as tz;

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/record_reminders/domain/reminder_planner.dart';
import 'package:fit_connect_mobile/features/record_reminders/models/reminder_kind.dart';

// 送信待ちの記録（送信キューの作成）から「今日記録した項目」を数える純関数
// （フェーズ10.4 設計 D4、計画 Task 10・計画上の判断 16）。
// 記録のリマインダーの予約し直し（RecordReminderSync）が、DB の今日の記録・送ったタグからの推定と合わせる。
//
// 今日の区切りは日本時間（reminder_planner.dart の jstDayRangeUtc）。呼び出し元は先に timezone の
// データベースを読み込んでおくこと（initializeTimeZones()。ここでは呼ばない）。

/// meal_records.meal_type → 項目（間食 snack はリマインダーの対象外。ReminderStatusRepository と同じ）
const _mealKinds = {
  'breakfast': ReminderKind.breakfast,
  'lunch': ReminderKind.lunch,
  'dinner': ReminderKind.dinner,
};

/// 送信キューの状態 [snapshot] から、[userId] が今日（[nowJst] の日本時間の日）記録したとみなす項目
/// （weight / breakfast / lunch / dinner）を返す。
///
/// 数えるのは、次をすべて満たす項目:
/// - [snapshot] の uid が [userId]（ログインしていない・ほかのアカウントのキューは空）で、項目の uid も [userId]
/// - 作成（編集・削除は届いている行を変えるもので、その行は DB の今日の記録で数える）
/// - 待ちか送信中（送れなかったものは自動では送り直さないので数えない）
/// - 日時（選んだ日時 recordedAt、無ければ「記録する」を押した時刻 pressedAt。どちらも UTC の瞬間）が
///   今日の `[00:00 JST, 翌日 00:00 JST)` の中（[jstDayRangeUtc]。DB の今日の記録と同じ区切り）
///
/// 体重は weight、食事は values の meal_type が breakfast・lunch・dinner ならその項目（間食・区分の無いものは
/// 数えない）。運動は数えない（運動のリマインダーはプランの割り当てで決まる）。
/// 読み込み前（loaded が false）の状態は項目が空なので、空を返す
Set<ReminderKind> queuedRecordedKindsToday(
  OutboxSnapshot snapshot, {
  required String userId,
  required tz.TZDateTime nowJst,
}) {
  if (snapshot.uid != userId) return <ReminderKind>{};

  final today = jstDayRangeUtc(nowJst);
  final kinds = <ReminderKind>{};
  for (final item in snapshot.items) {
    if (item.uid != userId) continue;
    if (item.operation != OutboxOperation.create) continue;
    if (!_isWaitingToSend(item.state)) continue;
    final at = item.recordedAt ?? item.pressedAt;
    if (at.isBefore(today.startUtc) || !at.isBefore(today.endUtc)) continue;
    final kind = _reminderKindOf(item);
    if (kind != null) kinds.add(kind);
  }
  return kinds;
}

/// 送信待ち（待ち・送信中）か。送れなかったものは数えない
bool _isWaitingToSend(OutboxState state) => switch (state) {
      OutboxState.pending || OutboxState.sending => true,
      OutboxState.failed => false,
    };

/// 作成の項目 [item] のリマインダーの項目（体重・朝食・昼食・夕食だけ。ほかは null）
ReminderKind? _reminderKindOf(OutboxItem item) => switch (item.kind) {
      RecordKind.weight => ReminderKind.weight,
      RecordKind.meal => _mealKinds[item.values['meal_type']],
      RecordKind.exercise => null,
    };
