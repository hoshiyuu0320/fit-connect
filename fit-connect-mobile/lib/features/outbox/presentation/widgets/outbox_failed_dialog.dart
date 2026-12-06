import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 送れなかった行のダイアログで選んだ操作（「閉じる」・外を押して閉じたときは null）。
/// 項目の操作はダイアログの外（記録のタブ）で行う
enum OutboxFailedAction {
  /// 直して送る（同じ編集のシートを開き、保存で項目にまとめて待ちに戻す）
  fix,

  /// もう一度送る（送れなかった削除。`resetToPending` と `sendNow`）
  retry,

  /// 消す（`discard`。送らずに捨てる）
  discard,
}

/// 送れなかった項目 [item] のダイアログ（フェーズ10.4 計画上の判断 8）。選んだ操作を返す（閉じたら null）。
///
/// 題「送れませんでした」・本文は理由（[outboxFailureReasonText]）・操作は「消す」「閉じる」と、
/// 作成・編集なら「直して送る」、削除なら「もう一度送る」。理由が「記録が見つからない」（notFound）とき・
/// [canFix] が false のとき（一覧に元の行が無い項目）は「直して送る」を出さない
Future<OutboxFailedAction?> showOutboxFailedDialog(
  BuildContext context, {
  required OutboxItem item,
  bool canFix = true,
}) =>
    showDialog<OutboxFailedAction>(
      context: context,
      builder: (_) => OutboxFailedDialog(
        operation: item.operation,
        reason: item.lastReason,
        canFix: canFix,
      ),
    );

/// 送れなかったときのダイアログの中身（設定のログアウトの確認と同じ `AlertDialog` の形）。
///
/// - 操作の並び（左から）: 「消す」（error の色の文字）・「閉じる」（textSecondary）・主の操作（accent）。
///   幅が足りない（狭い画面・文字の拡大）ときは縦に積み、主の操作を上・「消す」を下にする（OverflowBar）
/// - 文字の拡大で高さが足りなければ、題と本文がスクロールする（操作は見えたまま）
/// - 押せる大きさは 44 以上（テーマの TextButton）
class OutboxFailedDialog extends StatelessWidget {
  const OutboxFailedDialog({
    super.key,
    required this.operation,
    this.reason,
    this.canFix = true,
  });

  /// 送れなかった項目の操作
  final OutboxOperation operation;

  /// 理由のコード（`OutboxFailureReason`。項目の lastReason）
  final String? reason;

  /// 「直して送る」を出せるか（一覧に元の行がある）
  final bool canFix;

  /// 出す操作（「閉じる」を除く。並びは画面の左から）
  static List<OutboxFailedAction> actionsFor({
    required OutboxOperation operation,
    String? reason,
    bool canFix = true,
  }) {
    if (operation == OutboxOperation.delete) {
      return const [OutboxFailedAction.discard, OutboxFailedAction.retry];
    }
    final fixable = canFix && reason != OutboxFailureReason.notFound;
    return [
      OutboxFailedAction.discard,
      if (fixable) OutboxFailedAction.fix,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final actions =
        actionsFor(operation: operation, reason: reason, canFix: canFix);
    void close([OutboxFailedAction? action]) =>
        Navigator.of(context).pop(action);

    return AlertDialog(
      scrollable: true,
      title: const Text('送れませんでした'),
      content: Text(outboxFailureReasonText(reason)),
      // 縦に積むときは、主の操作を上に（最初の「消す」が下）
      actionsOverflowDirection: VerticalDirection.up,
      actions: [
        if (actions.contains(OutboxFailedAction.discard))
          TextButton(
            onPressed: () => close(OutboxFailedAction.discard),
            style: TextButton.styleFrom(foregroundColor: colors.error),
            child: const Text('消す'),
          ),
        TextButton(
          onPressed: close,
          style: TextButton.styleFrom(foregroundColor: colors.textSecondary),
          child: const Text('閉じる'),
        ),
        if (actions.contains(OutboxFailedAction.fix))
          TextButton(
            onPressed: () => close(OutboxFailedAction.fix),
            child: const Text('直して送る'),
          ),
        if (actions.contains(OutboxFailedAction.retry))
          TextButton(
            onPressed: () => close(OutboxFailedAction.retry),
            child: const Text('もう一度送る'),
          ),
      ],
    );
  }
}

// ============================================
// Previews
// ============================================

class _PreviewFailedDialog extends StatelessWidget {
  const _PreviewFailedDialog({
    required this.operation,
    required this.reason,
  });

  final OutboxOperation operation;
  final String reason;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: OutboxFailedDialog(operation: operation, reason: reason),
    );
  }
}

@Preview(name: 'OutboxFailedDialog - 編集の拒否（直して送る）')
Widget previewOutboxFailedDialogRejected() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewFailedDialog(
      operation: OutboxOperation.update,
      reason: OutboxFailureReason.rejected,
    ),
  );
}

@Preview(name: 'OutboxFailedDialog - 日時の範囲の外')
Widget previewOutboxFailedDialogOutOfRange() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewFailedDialog(
      operation: OutboxOperation.create,
      reason: OutboxFailureReason.recordedAtOutOfRange,
    ),
  );
}

@Preview(name: 'OutboxFailedDialog - 記録が見つからない（直して送るなし）')
Widget previewOutboxFailedDialogNotFound() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewFailedDialog(
      operation: OutboxOperation.update,
      reason: OutboxFailureReason.notFound,
    ),
  );
}

@Preview(name: 'OutboxFailedDialog - 削除（もう一度送る）・ダーク・文字 2.0')
Widget previewOutboxFailedDialogDeleteDarkLarge() {
  return const FcPreviewApp(
    brightness: Brightness.dark,
    textScale: 2.0,
    home: _PreviewFailedDialog(
      operation: OutboxOperation.delete,
      reason: OutboxFailureReason.rejected,
    ),
  );
}
