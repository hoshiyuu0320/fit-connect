import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 一覧の行の補足に出す、送信キューのラベル（フェーズ10.4 計画 Task 6。行への組み込みは記録のタブ）。
///
/// - 文字で出し、アイコンを添える（色だけで伝えない）: 送信待ち・変更を送信待ち・削除を送信待ちは clock と
///   textSecondary、送れませんでしたは alertCircle と error
/// - 文字はキャプション（12。出どころのラベル「メッセージから」と同じ）。アイコンは文字と同じ大きさで、
///   文字の拡大に合わせて大きくなる（文の中の部品として折り返す。行数・高さを固定しない）
/// - 読み上げはラベルの文字だけ（アイコンは読まない）。行の読み上げにラベルを足すのはタブ
///   （例「12月5日（金）7:30、61.1 kg。送信待ち。編集する」）
class OutboxRowStatusLabel extends StatelessWidget {
  const OutboxRowStatusLabel({super.key, required this.label});

  final OutboxRowLabel label;

  /// ラベルのアイコン（Lucide）
  static IconData iconOf(OutboxRowLabel label) => label == OutboxRowLabel.failed
      ? LucideIcons.alertCircle
      : LucideIcons.clock;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final color =
        label == OutboxRowLabel.failed ? colors.error : colors.textSecondary;
    final style = AppTextStyles.caption(context).copyWith(color: color);
    return Text.rich(
      TextSpan(
        children: [
          // 文の中の部品は、文字の拡大に合わせて大きくなる（Icon 自体は拡大しない）
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
              child: Icon(iconOf(label), size: style.fontSize, color: color),
            ),
          ),
          TextSpan(text: label.text),
        ],
      ),
      style: style,
    );
  }
}

// ============================================
// Previews
// ============================================

class _PreviewRowStatusLabels extends StatelessWidget {
  const _PreviewRowStatusLabels();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
          child: FcCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final label in OutboxRowLabel.values)
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                    child: OutboxRowStatusLabel(label: label),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

@Preview(name: 'OutboxRowStatusLabel - 4つのラベル')
Widget previewOutboxRowStatusLabelAll() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewRowStatusLabels(),
  );
}

@Preview(name: 'OutboxRowStatusLabel - ダーク・文字 2.0')
Widget previewOutboxRowStatusLabelDarkLarge() {
  return const FcPreviewApp(
    brightness: Brightness.dark,
    textScale: 2.0,
    home: _PreviewRowStatusLabels(),
  );
}
