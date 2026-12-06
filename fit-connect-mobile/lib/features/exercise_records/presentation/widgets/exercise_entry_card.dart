import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 記録一覧の運動 1 件ぶんのカード（運動の記録・プランの完了で共通）。
/// 正本は `record-screens.js` の `ExRecord`。
///
/// 上から: 見出し（アイコン + 種別、右に日時）→ 題名（17 / 500）→ ノート（16・任意）→
/// 補足（13・textSecondary・任意。「消費 320 kcal · メッセージから」）。
/// 種類ごとのカード色・絵文字は使わず、アイコンと言葉で区別する。
///
/// [onTap] を渡すとカード全体が押せる（直接記録した運動の記録の編集）。押せるカードは日時の右に
/// 矢印（chevron）を出し、読み上げはカード全体を 1 つのボタン（[semanticLabel]）にまとめる。
/// 押せないカード（メッセージから入った記録・プランの完了）は今のまま。
///
/// [status]（送信キューのラベル「送信待ち」など）を渡すと、補足の行の先頭に置いて補足と並べる
/// （幅が足りなければ補足を次の行へ折り返す。`FcListRow` の status と同じ）
class ExerciseEntryCard extends StatelessWidget {
  const ExerciseEntryCard({
    super.key,
    required this.icon,
    required this.type,
    required this.time,
    required this.title,
    this.note,
    this.meta,
    this.status,
    this.onTap,
    this.semanticLabel,
  });

  /// 見出しのアイコン（筋トレ = dumbbell、有酸素 = footprints）
  final IconData icon;

  /// 種別（「有酸素」「筋トレ」「プランの完了」など）
  final String type;

  /// 右上の日時（「9月12日（土）18:20」。プランの完了は日付だけ）
  final String time;

  /// 題名（「ランニング 5.0 km · 30分」）
  final String title;

  /// 任意のノート（利用者のメモ・完了報告の感想）
  final String? note;

  /// 補足（「消費 320 kcal · メッセージから」）
  final String? meta;

  /// 補足の行の先頭に置く状態の表示（送信キューのラベル。`OutboxRowStatusLabel`）。色だけで伝えず、
  /// 文字（とアイコン）で出す Widget を渡す。
  ///
  /// 読み上げ: 中の文字は [semanticLabel] に入れて渡す（押せないカードでも、渡せば 1 つの読み上げにまとめる）
  final Widget? status;

  /// 押したとき（直接記録した運動の記録の編集を開く）。null なら押せない
  final VoidCallback? onTap;

  /// カード全体の読み上げ（カードの中身をまとめたもの）。
  ///
  /// - 押せるカード: ボタンの読み上げ（例「筋トレ、12月5日（金）19:30、スクワット。編集する」）
  /// - 押せないカード: 渡したときだけ、ボタンにせずに 1 つの読み上げにまとめる（[status] のあるカード。
  ///   例「…。削除を送信待ち」）
  ///
  /// null なら中の文字をそのまま読む（メッセージから入った記録・プランの完了）
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final noteText = note?.trim();
    final metaText = meta?.trim();
    final metaLine = metaText == null || metaText.isEmpty ? null : metaText;
    final status = this.status;
    final tappable = onTap != null;

    final card = FcCard(
      onTap: onTap,
      semanticLabel: tappable ? semanticLabel : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          FcCardHead(
            icon: icon,
            label: type,
            note: tappable ? null : time,
            trailing: tappable ? _TimeWithChevron(time: time) : null,
            bottomSpacing: 4,
          ),
          Text(title, style: AppTextStyles.exerciseName(context)),
          if (noteText != null && noteText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                noteText,
                style: AppTextStyles.body(context).copyWith(height: 1.6),
              ),
            ),
          if (status != null)
            // 状態を先頭に、補足を横に並べる。入らなければ補足を次の行へ（どちらも中で折り返す）
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs),
              child: Wrap(
                spacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  status,
                  if (metaLine != null)
                    Text(metaLine, style: AppTextStyles.supplement(context)),
                ],
              ),
            )
          else if (metaLine != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(metaLine, style: AppTextStyles.supplement(context)),
            ),
        ],
      ),
    );

    final label = semanticLabel;
    if (tappable || label == null) return card;
    // 押せないカードの読み上げを 1 つにまとめる（ボタンにはしない。FcListRow の押せない行と同じ）
    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: card,
    );
  }
}

/// 押せるカードの見出しの右側（日時と矢印）。
///
/// 日時は [FcCardHead] の補足と同じ書き方（13 / textSecondary・右寄せ・幅は行の半分まで。長ければ折り返す）。
/// 矢印は一覧の行（`FcListRow`）と同じ chevron（16 / textSecondary）。読み上げはカードがまとめるので出さない
class _TimeWithChevron extends StatelessWidget {
  const _TimeWithChevron({required this.time});

  final String time;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * 0.5,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              time,
              textAlign: TextAlign.end,
              style: AppTextStyles.supplement(context),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          ExcludeSemantics(
            child: Icon(
              LucideIcons.chevronRight,
              size: 16,
              color: colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================
// Previews
// ============================================

Widget _previewApp(Brightness brightness, double textScale, Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: c!,
    ),
    home: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ),
  );
}

/// メッセージから入った記録（押せない）・直接記録した記録（押せる。日時の右に矢印）・プランの完了（押せない）
Widget _previewCards() => Column(
      children: [
        const ExerciseEntryCard(
          icon: LucideIcons.footprints,
          type: '有酸素',
          time: '9月12日（土）18:20',
          title: 'ランニング 5.0 km · 30分',
          meta: '消費 320 kcal · メッセージから',
        ),
        const SizedBox(height: 16),
        ExerciseEntryCard(
          icon: LucideIcons.dumbbell,
          type: '筋トレ',
          time: '9月11日（金）21:00',
          title: 'スクワット 3セット',
          meta: '消費 200 kcal',
          onTap: () {},
          semanticLabel: '筋トレ、9月11日（金）21:00、スクワット 3セット、消費 200 kcal。編集する',
        ),
        const SizedBox(height: 16),
        const ExerciseEntryCard(
          icon: LucideIcons.dumbbell,
          type: 'プランの完了',
          time: '9月9日（水）',
          title: '全身 · 4種目',
          note: 'スクワットのフォームを意識できました。',
          meta: '消費 280 kcal',
        ),
      ],
    );

@Preview(name: 'ExerciseEntryCard - 通常')
Widget previewExerciseEntryCard() =>
    _previewApp(Brightness.light, 1, _previewCards());

@Preview(name: 'ExerciseEntryCard - ダーク')
Widget previewExerciseEntryCardDark() =>
    _previewApp(Brightness.dark, 1, _previewCards());

@Preview(name: 'ExerciseEntryCard - 文字拡大 1.35')
Widget previewExerciseEntryCardLargeText() =>
    _previewApp(Brightness.light, 1.35, _previewCards());

@Preview(name: 'ExerciseEntryCard - 文字 2.0（押せるカードの日時と矢印が折り返す）')
Widget previewExerciseEntryCardExtraLargeText() =>
    _previewApp(Brightness.light, 2.0, _previewCards());

/// 補足の行の先頭に状態の表示（送信キューのラベル）を置いたカード。押せるカード（送信待ち）と、
/// 押せないカード（削除を送信待ち。矢印なし。読み上げは 1 つにまとめる）
Widget _previewStatusCards() => Column(
      children: [
        ExerciseEntryCard(
          icon: LucideIcons.dumbbell,
          type: '筋トレ',
          time: '12月5日（金）19:30',
          title: 'スクワット 3セット',
          meta: '消費 200 kcal',
          status: const OutboxRowStatusLabel(label: OutboxRowLabel.pending),
          onTap: () {},
          semanticLabel: '筋トレ、12月5日（金）19:30、スクワット 3セット、消費 200 kcal。送信待ち。編集する',
        ),
        const SizedBox(height: AppSpacing.cardGap),
        const ExerciseEntryCard(
          icon: LucideIcons.footprints,
          type: '有酸素',
          time: '12月4日（木）7:10',
          title: 'ランニング · 30分',
          meta: '消費 320 kcal',
          status: OutboxRowStatusLabel(label: OutboxRowLabel.pendingDelete),
          semanticLabel: '有酸素、12月4日（木）7:10、ランニング · 30分、消費 320 kcal。削除を送信待ち',
        ),
      ],
    );

@Preview(name: 'ExerciseEntryCard - 状態の表示（送信キューのラベル）')
Widget previewExerciseEntryCardStatus() =>
    _previewApp(Brightness.light, 1, _previewStatusCards());

@Preview(name: 'ExerciseEntryCard - 状態の表示（ダーク・文字 2.0）')
Widget previewExerciseEntryCardStatusDarkLarge() =>
    _previewApp(Brightness.dark, 2.0, _previewStatusCards());
