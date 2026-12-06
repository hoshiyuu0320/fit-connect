import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 一覧に元の行が無い、送れなかった項目 [item] の行の題（種類と操作）。
///
/// 作成「体重の記録」・編集「体重の記録の変更」・削除「体重の記録の削除」（食事・運動も同じ形）
String outboxFailedRowTitle(OutboxItem item) {
  final kind = switch (item.kind) {
    RecordKind.weight => '体重',
    RecordKind.meal => '食事',
    RecordKind.exercise => '運動',
  };
  return switch (item.operation) {
    OutboxOperation.create => '$kindの記録',
    OutboxOperation.update => '$kindの記録の変更',
    OutboxOperation.delete => '$kindの記録の削除',
  };
}

/// 一覧に元の行が無い、送れなかった項目（`OutboxOverlay.failedWithoutRow`）の行
/// （フェーズ10.4 計画上の判断 8。記録のタブ〈Task 11〜13〉が一覧の中に出す）。
///
/// - 記録の履歴の行（[FcListRow]・[FcRowDensity.record]）。題は [outboxFailedRowTitle]、
///   補足の先頭にラベル「送れませんでした」（[OutboxRowStatusLabel]。alertCircle のアイコンと error の色の文字）
/// - 押せる（右に矢印。押す範囲は高さ 44 以上）。押したらタブが `handleOutboxFailedTap` を呼ぶ
///   （元の行が無いので `onFix` は渡さない =「直して送る」は出さない）
/// - 読み上げは「{題}、送れませんでした」（ボタン）
/// - 文字の拡大・狭い画面では、縮めずに折り返して縦に伸びる
class OutboxFailedRow extends StatelessWidget {
  const OutboxFailedRow({super.key, required this.item, required this.onTap});

  /// 送れなかった項目（`OutboxOverlay.failedWithoutRow` の 1 つ）
  final OutboxItem item;

  /// 押したとき（タブが `handleOutboxFailedTap(context, ref, item: item)` を呼ぶ）
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = outboxFailedRowTitle(item);
    return FcListRow(
      density: FcRowDensity.record,
      title: title,
      status: const OutboxRowStatusLabel(label: OutboxRowLabel.failed),
      onTap: onTap,
      semanticLabel: '$title、${OutboxRowLabel.failed.text}',
    );
  }
}

// ============================================
// Previews
// ============================================

final DateTime _previewPressedAt = DateTime.utc(2026, 12, 5, 22, 30);

/// 送れなかった項目（プレビュー用。作成・編集・削除）
OutboxItem _previewFailedItem(
  String id, {
  required RecordKind kind,
  required OutboxOperation operation,
  required Map<String, Object?> values,
  required String reason,
}) =>
    OutboxItem(
      id: id,
      uid: 'preview-user',
      clientId: 'preview-client',
      kind: kind,
      operation: operation,
      recordId: 'record-$id',
      values: values,
      pressedAt: _previewPressedAt,
      state: OutboxState.failed,
      attempts: 1,
      lastReason: reason,
      queuedAt: _previewPressedAt,
    );

/// 記録のタブの一覧の見本: 送信キューのラベルを補足の先頭に出した行（[FcListRow.status]）と、
/// 一覧に元の行が無い、送れなかった項目の行（[OutboxFailedRow]。作成・編集・削除）
class _PreviewOutboxRows extends StatelessWidget {
  const _PreviewOutboxRows();

  /// 送信キューのラベル付きの行（体重のタブの形）。読み上げの最後にラベルを足す
  /// （送信待ち・変更を送信待ちは「編集する」まで。削除を送信待ちの行は押せない）
  static Widget _statusRow({
    required String title,
    required OutboxRowLabel label,
    required String value,
    String? caption,
  }) {
    final editable = label == OutboxRowLabel.pending ||
        label == OutboxRowLabel.pendingUpdate;
    final spoken = [title, value, if (caption != null) caption].join('、');
    return FcListRow(
      density: FcRowDensity.record,
      title: title,
      status: OutboxRowStatusLabel(label: label),
      caption: caption,
      trailing: FcRowValue.text(value),
      onTap: label == OutboxRowLabel.pendingDelete ? null : () {},
      semanticLabel:
          editable ? '$spoken。${label.text}。編集する' : '$spoken。${label.text}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    final failedItems = [
      _previewFailedItem(
        'create',
        kind: RecordKind.weight,
        operation: OutboxOperation.create,
        values: const {'weight': 61.1},
        reason: OutboxFailureReason.invalid,
      ),
      _previewFailedItem(
        'update',
        kind: RecordKind.meal,
        operation: OutboxOperation.update,
        values: const {'notes': '鮭の定食'},
        reason: OutboxFailureReason.notFound,
      ),
      _previewFailedItem(
        'delete',
        kind: RecordKind.exercise,
        operation: OutboxOperation.delete,
        values: const {},
        reason: OutboxFailureReason.rejected,
      ),
    ];
    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal,
            vertical: AppSpacing.xxl,
          ),
          children: [
            const FcSectionTitle('送信待ち・送れなかった行'),
            const SizedBox(height: AppSpacing.md),
            FcRowsCard(
              children: [
                _statusRow(
                  title: '12月5日（金）7:30',
                  label: OutboxRowLabel.pending,
                  value: '61.1 kg',
                  caption: '朝食の前',
                ),
                _statusRow(
                  title: '12月4日（木）7:20',
                  label: OutboxRowLabel.pendingUpdate,
                  value: '61.4 kg',
                ),
                _statusRow(
                  title: '12月3日（水）7:25',
                  label: OutboxRowLabel.pendingDelete,
                  value: '61.6 kg',
                ),
                _statusRow(
                  title: '12月2日（火）7:30',
                  label: OutboxRowLabel.failed,
                  value: '61.8 kg',
                  caption: 'ジムのあと',
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxl),
            const FcSectionTitle('元の行が無い、送れなかった項目'),
            const SizedBox(height: AppSpacing.md),
            FcRowsCard(
              children: [
                for (final item in failedItems)
                  OutboxFailedRow(item: item, onTap: () {}),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

@Preview(name: 'OutboxFailedRow・送信待ちの行（FcListRow の status）- ライト')
Widget previewOutboxFailedRowLight() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewOutboxRows(),
  );
}

@Preview(name: 'OutboxFailedRow・送信待ちの行（FcListRow の status）- ダーク')
Widget previewOutboxFailedRowDark() {
  return const FcPreviewApp(
    brightness: Brightness.dark,
    home: _PreviewOutboxRows(),
  );
}

@Preview(name: 'OutboxFailedRow・送信待ちの行（FcListRow の status）- 文字 2.0')
Widget previewOutboxFailedRowLargeText() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    textScale: 2.0,
    home: _PreviewOutboxRows(),
  );
}
