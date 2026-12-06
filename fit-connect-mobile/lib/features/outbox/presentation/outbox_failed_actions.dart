import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_dialog.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart'
    show recordOutboxStorageFailedText, showRecordToast;

/// 記録のタブで、送れなかった行を押したとき（フェーズ10.4 計画上の判断 8。タブへの組み込みは Task 11〜13）。
///
/// [showOutboxFailedDialog] を開き、選んだ操作を行う:
/// - 直して送る → [onFix]（タブが同じ編集のシートを開く。保存で項目にまとめて待ちに戻る）。
///   [onFix] が null なら「直して送る」を出さない（一覧に元の行が無い項目 = `OutboxFailedRow`）。
///   [context] がもう画面に無ければ呼ばない。[onFix] の例外はそのまま返す
/// - もう一度送る（送れなかった削除）→ キューの `resetToPending` のあと、送る係の `sendNow`（待たない）
/// - 消す → キューの `discard`
/// - 閉じる・ダイアログの外を押して閉じた → 何もしない
///
/// `resetToPending`・`discard` が失敗したら（端末に保存できない。`OutboxStorageException`）、
/// タブのページの messenger でトースト「端末に保存できませんでした。もう一度お試しください。」を出す
/// （`sendNow` は呼ばない）。この例外は外に出さない。
///
/// messenger・キュー・送る係は、ダイアログを開く前に読んでおく（ダイアログの間にタブが作り直されても、
/// 選んだ操作は行い、トーストはページに出る。[ref] はダイアログのあとでは使わない）
Future<void> handleOutboxFailedTap(
  BuildContext context,
  WidgetRef ref, {
  required OutboxItem item,
  Future<void> Function()? onFix,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final queue = ref.read(outboxQueueProvider.notifier);
  final sender = ref.read(outboxSenderProvider);

  final action = await showOutboxFailedDialog(
    context,
    item: item,
    canFix: onFix != null,
  );
  switch (action) {
    case null:
      return;
    case OutboxFailedAction.fix:
      if (onFix == null || !context.mounted) return;
      await onFix();
    case OutboxFailedAction.retry:
      final reset = await _changeQueue(
        messenger,
        () => queue.resetToPending(item.id),
      );
      if (reset) unawaited(_sendNowQuietly(sender));
    case OutboxFailedAction.discard:
      await _changeQueue(messenger, () => queue.discard(item.id));
  }
}

/// キューの書き換え [change] を行う。失敗したら [messenger] にトーストを出して false（例外は外に出さない）
Future<bool> _changeQueue(
  ScaffoldMessengerState? messenger,
  Future<void> Function() change,
) async {
  try {
    await change();
    return true;
  } catch (e) {
    debugPrint('[outbox] 送れなかった項目を書き換えられませんでした: $e');
    if (messenger != null && messenger.mounted) {
      showRecordToast(messenger, recordOutboxStorageFailedText);
    }
    return false;
  }
}

/// 送る係の「今すぐ送る」（待たずに呼ぶ。送る係は例外を投げない約束だが、念のためログに出して捨てる）
Future<void> _sendNowQuietly(OutboxSender sender) async {
  try {
    await sender.sendNow();
  } catch (e) {
    debugPrint('[outbox] もう一度送れませんでした: $e');
  }
}
