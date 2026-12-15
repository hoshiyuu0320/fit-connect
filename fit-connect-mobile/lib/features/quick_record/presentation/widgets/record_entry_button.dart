import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:pocket_buddy/core/theme/app_colors.dart';
import 'package:pocket_buddy/core/theme/app_spacing.dart';
import 'package:pocket_buddy/core/theme/app_text_styles.dart';
import 'package:pocket_buddy/features/quick_record/models/record_drafts.dart';
import 'package:pocket_buddy/shared/widgets/fc/fc.dart';
import 'package:pocket_buddy/shared/widgets/fc/fc_previews.dart';

/// 記録タブの体重・食事・運動のサブタブの右下に浮かべる「＋ 〇〇を記録」（ピル型の拡張 FAB）。
///
/// - 高さ 52・角丸 26（完全なピル）。先頭に Lucide の `plus`（20）、間 8、文言 15 / 500
///   （[AppTextStyles.actionLabel]）。左右の余白 20
/// - 面は actionFill、文字とアイコンは onAction（ライト・ダークとも [AppColors.of] の値）。グラデーションなし
/// - 影は **浮いたボタンだけの例外** として、薄い影 1 つ（`colors.shadow`・ぼかし 16・下へ 4）。濃い影は付けない
/// - [extended] が false のときは 52×52 の円（`plus` だけ）。幅と文言の不透明度を 180ms・ease-out で動かす。
///   「動きを減らす」のときは動かさずに切り替える
/// - 読み上げはどちらの状態でも全文（「食事を記録」）のボタン。円のときは長押しで同じ文言のツールチップ
/// - 文言は 1 行で折り返さない（文字拡大は 2.0 倍で頭打ち）。右端を基準に左へ伸び、
///   画面幅 − 左右の余白 × 2 を超えるときは「…」で切る
/// - 押せる範囲は 52×52 以上（どちらの状態でも 44 を満たす）
///
/// 置き場所とスクロールでの縮み・広がりは [RecordEntryFabLayout] が持つ。押すと記録のシートを開く（呼び出し側）
class RecordEntryButton extends StatelessWidget {
  const RecordEntryButton({
    super.key,
    required this.kind,
    required this.onPressed,
    this.extended = true,
  });

  final RecordKind kind;
  final VoidCallback onPressed;

  /// true で文言つきのピル、false で `plus` だけの円
  final bool extended;

  /// ボタンの高さ（円のときの直径）
  static const double height = 52;

  /// 文言つきのときの左右の余白
  static const double _horizontalPadding = 20;

  /// アイコンと文言の間
  static const double _gap = 8;

  /// アイコンの大きさ
  static const double _iconSize = 20;

  /// 文言の文字拡大の上限（高さ 52 に 1 行で収まる範囲）
  static const double _maxLabelScale = 2.0;

  /// ピル ⇄ 円の切り替えの長さ
  static const Duration resizeDuration = Duration(milliseconds: 180);

  /// 文言（「体重を記録」「食事を記録」「運動を記録」。作成のシートの題名と同じ）
  static String labelFor(RecordKind kind) => switch (kind) {
        RecordKind.weight => '体重を記録',
        RecordKind.meal => '食事を記録',
        RecordKind.exercise => '運動を記録',
      };

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final label = labelFor(kind);
    final reduceMotion = AppMotion.reduceOf(context);
    final maxWidth = math.max(
      height,
      MediaQuery.sizeOf(context).width -
          AppSpacing.pageHorizontalOf(context) * 2,
    );
    final labelStyle = AppTextStyles.actionLabel(
      context,
    ).copyWith(color: colors.onAction, height: 1.4);
    // 円のとき、アイコンが中央に来る左右の余白
    const collapsedPadding = (height - _iconSize) / 2;

    final face = DecoratedBox(
      decoration: BoxDecoration(
        color: colors.actionFill,
        borderRadius: BorderRadius.circular(height / 2),
        // 浮いたボタンだけの例外の薄い影（1 つだけ）
        boxShadow: [
          BoxShadow(
            color: colors.shadow,
            offset: const Offset(0, 4),
            blurRadius: 16,
          ),
        ],
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: height,
          maxWidth: maxWidth,
          minHeight: height,
          maxHeight: height,
        ),
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: extended ? 1 : 0),
          duration: reduceMotion ? Duration.zero : resizeDuration,
          curve: Curves.easeOut,
          builder: (context, t, _) {
            final side = lerpDouble(collapsedPadding, _horizontalPadding, t)!;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: side),
                Icon(LucideIcons.plus, size: _iconSize, color: colors.onAction),
                Flexible(
                  child: ClipRect(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      widthFactor: t,
                      child: Opacity(
                        opacity: t,
                        child: Padding(
                          padding: const EdgeInsets.only(left: _gap),
                          child: MediaQuery.withClampedTextScaling(
                            maxScaleFactor: _maxLabelScale,
                            child: Text(
                              label,
                              style: labelStyle,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: side),
              ],
            );
          },
        ),
      ),
    );

    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      // 文言が見えているピルのときは出さない
      triggerMode:
          extended ? TooltipTriggerMode.manual : TooltipTriggerMode.longPress,
      child: FcPressable(
        onTap: onPressed,
        semanticLabel: label,
        minSize: const Size.square(height),
        child: face,
      ),
    );
  }
}

/// 記録の種類のサブタブの本文（縦のスクロール）の右下に [RecordEntryButton] を浮かべる枠。
///
/// - 右は画面の左右余白（20 / 16）、下は下部ナビのカプセルの上端から 16 上
///   （`MediaQuery.padding.bottom` − ナビとの間 28 − ナビの上余白 14 + 16。ナビが無いときも 16 以上）
/// - 本文を下へスクロールする（内容が上へ動く）あいだは円に縮み、上へスクロールするか先頭に戻ると広がる。
///   見るのは [child] 自身の縦スクロールだけ（中の横スクロールや、外のサブタブの横送りは見ない）
/// - 「動きを減らす」のときは縮めない（常に文言つき）
/// - 最後の内容がボタンに隠れないよう、[child] の下の余白に [reservedHeight] を足すこと（呼び出し側）
class RecordEntryFabLayout extends StatefulWidget {
  const RecordEntryFabLayout({
    super.key,
    required this.kind,
    required this.onPressed,
    required this.child,
  });

  final RecordKind kind;

  /// 押したとき（記録のシートを開く）
  final VoidCallback onPressed;

  /// 縦にスクロールする本文（ListView など）
  final Widget child;

  /// ボタンとナビの間（カプセルの上端からボタンの下端まで）
  static const double gap = 16;

  /// 本文の下の余白に足す高さ（ボタン 52 + 間 16）
  static const double reservedHeight = RecordEntryButton.height + gap;

  /// ボタンの下端の、画面の下端からの位置
  static double bottomOf(BuildContext context) => math.max(
        gap,
        MediaQuery.paddingOf(context).bottom -
            AppSizes.navContentGap -
            AppSizes.navTopPadding +
            gap,
      );

  @override
  State<RecordEntryFabLayout> createState() => _RecordEntryFabLayoutState();
}

class _RecordEntryFabLayoutState extends State<RecordEntryFabLayout> {
  bool _extended = true;

  void _setExtended(bool value) {
    if (_extended == value) return;
    setState(() => _extended = value);
  }

  bool _onScroll(ScrollNotification notification) {
    // 本文自身の縦スクロールだけを見る
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (AppMotion.reduceOf(context)) return false;

    final atTop =
        notification.metrics.pixels <= notification.metrics.minScrollExtent;
    if (notification is UserScrollNotification) {
      switch (notification.direction) {
        case ScrollDirection.reverse:
          _setExtended(false);
        case ScrollDirection.forward:
          _setExtended(true);
        case ScrollDirection.idle:
          if (atTop) _setExtended(true);
      }
    } else if (notification is ScrollUpdateNotification && atTop) {
      _setExtended(true);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final extended = _extended || AppMotion.reduceOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.child,
        ),
        Positioned(
          right: AppSpacing.pageHorizontalOf(context),
          bottom: RecordEntryFabLayout.bottomOf(context),
          child: RecordEntryButton(
            kind: widget.kind,
            onPressed: widget.onPressed,
            extended: extended,
          ),
        ),
      ],
    );
  }
}

// ============================================
// Previews
// ============================================

class _PreviewEntryButtons extends StatelessWidget {
  const _PreviewEntryButtons({this.extended = true});

  final bool extended;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          children: [
            for (final kind in RecordKind.values) ...[
              Align(
                alignment: Alignment.centerRight,
                child: RecordEntryButton(
                  kind: kind,
                  extended: extended,
                  onPressed: () {},
                ),
              ),
              const SizedBox(height: AppSpacing.xxl),
            ],
          ],
        ),
      ),
    );
  }
}

/// 本文の上に浮かべた状態（スクロールすると縮む）
class _PreviewFabLayout extends StatelessWidget {
  const _PreviewFabLayout();

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final horizontal = AppSpacing.pageHorizontalOf(context);
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: RecordEntryFabLayout(
          kind: RecordKind.meal,
          onPressed: () {},
          child: ListView.separated(
            padding: EdgeInsets.fromLTRB(
              horizontal,
              AppSpacing.lg,
              horizontal,
              AppSpacing.lg + RecordEntryFabLayout.reservedHeight,
            ),
            itemCount: 8,
            separatorBuilder: (_, __) =>
                const SizedBox(height: AppSpacing.cardGap),
            itemBuilder: (context, index) => FcCard(
              child: Text(
                '記録 ${index + 1}',
                style: AppTextStyles.body(context),
              ),
            ),
          ),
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

@Preview(name: 'RecordEntryButton - 縮んだ円')
Widget previewRecordEntryButtonCollapsed() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewEntryButtons(extended: false),
    );

@Preview(name: 'RecordEntryButton - 縮んだ円（ダーク）')
Widget previewRecordEntryButtonCollapsedDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewEntryButtons(extended: false),
    );

@Preview(name: 'RecordEntryFabLayout - 本文に浮かべる')
Widget previewRecordEntryFabLayout() =>
    const FcPreviewApp(brightness: Brightness.light, home: _PreviewFabLayout());

@Preview(name: 'RecordEntryFabLayout - ダーク')
Widget previewRecordEntryFabLayoutDark() =>
    const FcPreviewApp(brightness: Brightness.dark, home: _PreviewFabLayout());
