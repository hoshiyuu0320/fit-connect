import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 記録タブの体重・食事・運動のサブタブの上に置く「〇〇を記録」（フェーズ10.2 設計 §4.1）。
///
/// 控えめなピル（surfaceSecondary の面）を横幅いっぱいに、先頭に Lucide の `plus`。
/// FAB は DS に無いので使わない。押すと記録のシートを開く（呼び出し側）
class RecordEntryButton extends StatelessWidget {
  const RecordEntryButton({
    super.key,
    required this.kind,
    required this.onPressed,
  });

  final RecordKind kind;
  final VoidCallback onPressed;

  /// 文言（「体重を記録」「食事を記録」「運動を記録」。作成のシートの題名と同じ）
  static String labelFor(RecordKind kind) => switch (kind) {
        RecordKind.weight => '体重を記録',
        RecordKind.meal => '食事を記録',
        RecordKind.exercise => '運動を記録',
      };

  @override
  Widget build(BuildContext context) {
    return FcButton.pill(
      label: labelFor(kind),
      icon: LucideIcons.plus,
      iconPosition: FcIconPosition.start,
      quiet: true,
      expand: true,
      onPressed: onPressed,
    );
  }
}

// ============================================
// Previews
// ============================================

class _PreviewEntryButtons extends StatelessWidget {
  const _PreviewEntryButtons();

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal,
            vertical: AppSpacing.xxl,
          ),
          children: [
            for (final kind in RecordKind.values) ...[
              RecordEntryButton(kind: kind, onPressed: () {}),
              const SizedBox(height: AppSpacing.cardGap),
            ],
          ],
        ),
      ),
    );
  }
}

@Preview(name: 'RecordEntryButton - 体重・食事・運動')
Widget previewRecordEntryButton() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewEntryButtons(),
    );

@Preview(name: 'RecordEntryButton - ダーク')
Widget previewRecordEntryButtonDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewEntryButtons(),
    );

@Preview(name: 'RecordEntryButton - 文字 2.0')
Widget previewRecordEntryButtonLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewEntryButtons(),
    );
