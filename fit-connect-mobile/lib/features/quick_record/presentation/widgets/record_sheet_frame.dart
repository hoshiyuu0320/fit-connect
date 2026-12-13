import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

// ============================================
// 記録のシートの枠（フェーズ10.2 設計 §4.2・§4.8）
//
// 体重・食事・運動の記録のシートは、この枠に種類ごとのフォームを入れる:
// - [showRecordSheet] で開く（記録のシートは同時に 1 つだけ。通知のタップからも開くため）
// - [RecordSheetFrame] が題名・閉じる・スクロールする中身・下の主ボタン・失敗の知らせ・
//   保存中の固定・破棄の確認を持つ
//
// 閉じ方（閉じるボタン・背景のタップ・Android の戻る）は、どれも `PopScope` を通る。
// Flutter 3.41.9 では、下へのドラッグで閉じると `PopScope` を通らずに閉じる（`BottomSheet` の
// `onClosing` が `Navigator.pop` を直接呼ぶ）ので、記録のシートはドラッグで閉じられなくしている
// （`enableDrag: false`。上端のつまみも出さない）。
// ============================================

/// 開いている記録のシートの route（閉じた・消えたあとは `isActive` が false）
Route<Object?>? _openRecordSheet;

/// 記録のシートが開いているか（閉じるアニメーションの途中は、もう開いていない扱い）
bool get isRecordSheetOpen => _openRecordSheet?.isActive ?? false;

/// 記録のシートを下から開く。閉じたときに `Navigator.pop` に渡された値を返す。
///
/// 記録のシートが開いている間にもう一度呼ばれたら、開かずにすぐ null を返す
/// （入力の途中のシートの上に、通知のタップなどで別のシートを重ねない）。
/// 閉じたら（どの閉じ方でも）また開ける。
///
/// - 高さは中身に合わせる（上限は [RecordSheetFrame] が決める）。上端の安全領域は避ける
/// - 面の色と上の角丸はテーマ（`bottomSheetTheme`）。暗幕は DS のシートと同じ rgba(0,0,0,.32)
/// - 下へのドラッグでは閉じない（上の説明）
Future<T?> showRecordSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  if (isRecordSheetOpen) return Future<T?>.value();

  final navigator = Navigator.of(context);
  final localizations = MaterialLocalizations.of(context);
  final route = ModalBottomSheetRoute<T>(
    builder: builder,
    capturedThemes:
        InheritedTheme.capture(from: context, to: navigator.context),
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    showDragHandle: false,
    // 正本のシートの暗幕 rgba(0,0,0,.32)（記録のリマインダー・完了の報告のシートと同じ）
    modalBarrierColor: Colors.black.withValues(alpha: 0.32),
    barrierLabel: localizations.scrimLabel,
    barrierOnTapHint:
        localizations.scrimOnTapHint(localizations.bottomSheetLabel),
  );
  _openRecordSheet = route;
  return navigator.push(route);
}

/// 記録のシートの枠。[showRecordSheet] の builder で返す。
///
/// - 上: 題名（[title]。セクション見出し・読み上げの見出し）と「閉じる」（×）
/// - 中: [child]（スクロールする。左右の余白は枠が付ける）
/// - 下（スクロールの外）: [errorMessage] があれば `FcInlineNotice.error`、主ボタン（`FcButton.block`）、
///   任意の [footer]（編集の「この記録を削除」= [RecordDeleteButton]）
///
/// 高さは中身に合わせ、上限は使える高さから上の余白を引いたもの。キーボードが出たらシートごと
/// キーボードの上へ持ち上げ、中身はスクロールでき、主ボタンはキーボードの上に出る。
/// 文字を大きくしても縮めない。下の部分が使える高さの 6 割を超えるとき（文字がとても大きく、
/// キーボードも出ているなど）は、下の部分もスクロールする（はみ出さない）。
///
/// 入力欄の外を押すか、シートの中をドラッグ（中身のスクロールを含む）すると、キーボードを閉じる
/// （iOS の数字のキーボードには「完了」が無く、ほかに下げる方法が無いため）。
///
/// 閉じ方（閉じるボタン・背景のタップ・Android の戻る。ドラッグでは閉じない）:
/// - [saving] か [busy] の間は閉じない（閉じるボタンも押せない）
/// - [dirty] なら「入力を破棄しますか？」（「キャンセル」／「破棄する」）。破棄なら [onDiscard] を
///   呼んでから閉じる
/// - どちらでもなければすぐ閉じる（`Navigator.pop` の値は null）
///
/// [saving] か [busy] の間は、中身と [footer] を押せなくし、中身の入力欄からフォーカスを外す
/// （キーボードを閉じ、入力を止める）。入力欄の見た目（`enabled: false`）は中身の側で合わせる。
class RecordSheetFrame extends StatefulWidget {
  const RecordSheetFrame({
    super.key,
    required this.title,
    required this.child,
    required this.primaryLabel,
    required this.primaryLoadingLabel,
    required this.onPrimary,
    this.saving = false,
    this.busy = false,
    this.dirty = false,
    this.errorMessage,
    this.footer,
    this.onDiscard,
  });

  /// 題名（「体重を記録」「体重の記録を編集」など）
  final String title;

  /// スクロールする中身（入力欄・日時・「トレーナーにも送る」など）
  final Widget child;

  /// 主ボタンの文言（「記録する」「送る」「保存」）
  final String primaryLabel;

  /// [saving] の間の主ボタンの文言（「記録しています…」「送っています…」「保存しています…」）
  final String primaryLoadingLabel;

  /// 主ボタンを押したとき。null なら押せない（薄く表示）
  final VoidCallback? onPrimary;

  /// 主ボタンの書き込み中（記録する・送る・保存）。主ボタンが [primaryLoadingLabel] になり、
  /// 入力と操作を固め、シートは閉じない
  final bool saving;

  /// 主ボタン以外の書き込み中（削除など）。入力と操作を固め、シートは閉じない。
  /// 主ボタンは押せない（進み具合は、その操作の部品が出す。例 [RecordDeleteButton] の `loading`）
  final bool busy;

  /// 入力がある（閉じるときに破棄の確認を出す）
  final bool dirty;

  /// 書き込みの失敗の知らせ（主ボタンのすぐ上）。null なら出さない
  final String? errorMessage;

  /// 主ボタンの下に置く部品（編集の「この記録を削除」）
  final Widget? footer;

  /// 破棄の確認で「破棄する」を選んだとき（閉じる前。上げた写真を消すなど）
  final VoidCallback? onDiscard;

  /// 下の部分（失敗の知らせ・主ボタン・footer）が使える高さのうち、スクロールせずに取れる割合
  static const double maxBottomShare = 0.6;

  @override
  State<RecordSheetFrame> createState() => _RecordSheetFrameState();
}

class _RecordSheetFrameState extends State<RecordSheetFrame> {
  /// 破棄の確認を出している（重ねて出さない）
  bool _confirmingDiscard = false;

  bool get _locked => widget.saving || widget.busy;

  /// 閉じるボタン。ほかの閉じ方と同じく `PopScope` を通す
  void _close() => Navigator.of(context).maybePop();

  void _handlePop(bool didPop, Object? result) {
    if (didPop || _locked || !widget.dirty) return;
    _confirmDiscard();
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard) return;
    _confirmingDiscard = true;
    final discard = await showRecordConfirmDialog(
      context,
      title: '入力を破棄しますか？',
      confirmLabel: '破棄する',
    );
    _confirmingDiscard = false;
    if (!discard || !mounted || _locked) return;
    widget.onDiscard?.call();
    Navigator.of(context).pop();
  }

  /// 入力欄のフォーカスを外して、キーボードを閉じる。フォーカスはシートのスコープに残す
  /// （`FocusScope.of(context).unfocus()` はシートの外へ移してしまう）。
  /// 入力欄にフォーカスが無い（シートのスコープ自身がフォーカス）ときは何もしない
  void _dismissKeyboard() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode) return;
    focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final locked = _locked;

    return PopScope<Object?>(
      canPop: !locked && !widget.dirty,
      onPopInvokedWithResult: _handlePop,
      // キーボードが出ても入力欄と主ボタンが隠れないよう、シートごとキーボードの上へ持ち上げる
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final available = constraints.hasBoundedHeight
                ? constraints.maxHeight
                : MediaQuery.sizeOf(context).height;
            // 上の余白: 暗幕が見えて、外を押すと閉じられることが分かるように空ける。
            // キーボードが出ているときは中身に高さを譲る
            final topGap = keyboard > 0 ? AppSpacing.sm : AppSpacing.huge;
            final maxHeight = math.max(0.0, available - topGap);

            return ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxHeight),
              // 入力欄の外（題名・余白・主ボタンのまわり）を押したらキーボードを閉じる
              // （iOS の数字のキーボードには「完了」が無いため）。中の部品（入力欄・ボタン・×など）を
              // 押したときは、その部品が先に取る。読み上げでシート全体を「押せるもの」にしない
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: _dismissKeyboard,
                // 中身が短くスクロールしないとき（体重など）も、ドラッグで閉じる。
                // スクロールできる中身は、中のスクロールが先に取る（閉じるのは onDrag）
                onVerticalDragStart: (_) => _dismissKeyboard(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SheetHeader(
                      title: widget.title,
                      onClose: locked ? null : _close,
                    ),
                    Flexible(
                      child: _SheetBody(locked: locked, child: widget.child),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: maxHeight * RecordSheetFrame.maxBottomShare,
                      ),
                      child: SingleChildScrollView(
                        primary: false,
                        child: _SheetBottom(
                          errorMessage: widget.errorMessage,
                          primaryLabel: widget.primaryLabel,
                          primaryLoadingLabel: widget.primaryLoadingLabel,
                          onPrimary: widget.busy ? null : widget.onPrimary,
                          saving: widget.saving,
                          locked: locked,
                          footer: widget.footer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 題名と「閉じる」（×）
class _SheetHeader extends StatelessWidget {
  const _SheetHeader({required this.title, required this.onClose});

  final String title;

  /// null なら押せない（保存中）
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    return Padding(
      // ×（44×44）の内側の余白のぶん、上と右を詰めて、字の位置をシートの余白に揃える
      padding: EdgeInsets.fromLTRB(
        horizontal,
        AppSpacing.xl - FcCloseButton.verticalBleed,
        horizontal - FcCloseButton.endBleed,
        AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            // 1 行なら × と縦の中央を揃え、折り返したら上から積む
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: AppSizes.minTouch),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: AppTextStyles.sectionHeading(context),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          // 押せないときは DS の無効（不透明度 0.4）
          Opacity(
            opacity: onClose == null ? 0.4 : 1,
            child: FcCloseButton(onPressed: onClose),
          ),
        ],
      ),
    );
  }
}

/// スクロールする中身。ドラッグしたらキーボードを閉じる。保存中は押せなくし、入力欄からフォーカスを外す
class _SheetBody extends StatelessWidget {
  const _SheetBody({required this.locked, required this.child});

  final bool locked;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(horizontal: horizontal),
      // 中身をドラッグ（スクロール）したらキーボードを閉じる（数字のキーボードには「完了」が無いため）
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        // false にした時点で、中の入力欄のフォーカスが外れる（キーボードからの入力も止まる）
        descendantsAreFocusable: !locked,
        child: IgnorePointer(ignoring: locked, child: child),
      ),
    );
  }
}

/// 下の部分（失敗の知らせ・主ボタン・footer）
class _SheetBottom extends StatelessWidget {
  const _SheetBottom({
    required this.errorMessage,
    required this.primaryLabel,
    required this.primaryLoadingLabel,
    required this.onPrimary,
    required this.saving,
    required this.locked,
    required this.footer,
  });

  final String? errorMessage;
  final String primaryLabel;
  final String primaryLoadingLabel;
  final VoidCallback? onPrimary;
  final bool saving;
  final bool locked;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    // 端末の下端の安全領域（ホームインジケータ）が大きければそちらを使う。
    // キーボードが出ている間は padding.bottom が 0 になる
    final bottom =
        math.max(AppSpacing.xl, MediaQuery.paddingOf(context).bottom);
    final message = errorMessage;

    return Padding(
      padding:
          EdgeInsets.fromLTRB(horizontal, AppSpacing.lg, horizontal, bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null) ...[
            FcInlineNotice.error(message: message),
            const SizedBox(height: AppSpacing.md),
          ],
          FcButton.block(
            label: primaryLabel,
            loading: saving,
            loadingLabel: primaryLoadingLabel,
            onPressed: onPrimary,
          ),
          if (footer != null) ...[
            const SizedBox(height: AppSpacing.sm),
            IgnorePointer(ignoring: locked, child: footer),
          ],
        ],
      ),
    );
  }
}

/// 破壊的な操作（入力の破棄・記録の削除）の確認のダイアログ。[confirmLabel] を選んだら true。
///
/// 「キャンセル」（textSecondary）と [confirmLabel]（error の色・太さ 500）。文言だけで何が起きるか
/// 分かるようにする（色だけで伝えない）。面・角丸・文字はテーマ（`dialogTheme`）。
/// 例: `showRecordConfirmDialog(context, title: 'この記録を削除しますか？', confirmLabel: '削除する')`
Future<bool> showRecordConfirmDialog(
  BuildContext context, {
  required String title,
  required String confirmLabel,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      final colors = AppColors.of(dialogContext);
      return AlertDialog(
        title: Text(title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              'キャンセル',
              style: TextStyle(color: colors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              confirmLabel,
              style: TextStyle(
                color: colors.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}

/// 編集の記録のシートの「この記録を削除」（[RecordSheetFrame.footer] に置く）。
///
/// error の色の文字と Lucide の `trash2`（色だけで伝えない）。横幅いっぱい・中央寄せ・押せる高さ 44 以上。
/// 押したら [showRecordConfirmDialog]（「この記録を削除しますか？」「削除する」）で確かめてから消す
/// （確認は呼び出し側）。[loading] の間は「処理しています…」にして押せなくする（薄くしない）。
/// [onPressed] が null なら押せない（不透明度 0.4）
class RecordDeleteButton extends StatelessWidget {
  const RecordDeleteButton({
    super.key,
    required this.onPressed,
    this.loading = false,
  });

  final VoidCallback? onPressed;

  /// 削除の書き込み中
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final dimmed = onPressed == null && !loading;
    final label = Text(
      loading ? '処理しています…' : 'この記録を削除',
      textAlign: TextAlign.center,
      style: AppTextStyles.actionLabel(context)
          .copyWith(color: colors.error, height: 1.5),
    );

    return FcPressable(
      onTap: onPressed,
      enabled: onPressed != null && !loading,
      minSize: const Size(0, AppSizes.minTouch),
      child: Opacity(
        opacity: dimmed ? 0.4 : 1,
        child: SizedBox(
          width: double.infinity,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ExcludeSemantics(
                child: Icon(
                  LucideIcons.trash2,
                  size: 16,
                  color: colors.error,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(child: label),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================
// Previews
// ============================================

/// プレビュー用の中身（体重のシートを模した入力欄）
class _PreviewFields extends StatelessWidget {
  const _PreviewFields({this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FcTextField.number(label: '体重', unit: 'kg', enabled: enabled),
        const SizedBox(height: AppSpacing.lg),
        FcTextField(label: 'ひとこと', enabled: enabled),
      ],
    );
  }
}

/// 本物のシートと同じ面・角丸（23）・暗幕で、枠を画面の下に重ねて見せる
class _PreviewSheetHost extends StatelessWidget {
  const _PreviewSheetHost({
    this.saving = false,
    this.errorMessage,
    this.editing = false,
  });

  final bool saving;
  final String? errorMessage;
  final bool editing;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          ColoredBox(
            color: Colors.black.withValues(alpha: 0.32),
            child: const SizedBox.expand(),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              color: AppColors.of(context).surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.card),
              ),
              child: RecordSheetFrame(
                title: editing ? '体重の記録を編集' : '体重を記録',
                primaryLabel: editing ? '保存' : '記録する',
                primaryLoadingLabel: editing ? '保存しています…' : '記録しています…',
                onPrimary: () {},
                saving: saving,
                errorMessage: errorMessage,
                footer: editing ? RecordDeleteButton(onPressed: () {}) : null,
                child: _PreviewFields(enabled: !saving),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

@Preview(name: 'RecordSheetFrame - 作成')
Widget previewRecordSheetFrame() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewSheetHost(),
    );

@Preview(name: 'RecordSheetFrame - 失敗の知らせ')
Widget previewRecordSheetFrameError() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewSheetHost(
        errorMessage: '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。',
      ),
    );

@Preview(name: 'RecordSheetFrame - 保存中')
Widget previewRecordSheetFrameSaving() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewSheetHost(saving: true),
    );

@Preview(name: 'RecordSheetFrame - 編集（削除あり・ダーク）')
Widget previewRecordSheetFrameEditDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewSheetHost(editing: true),
    );

@Preview(name: 'RecordSheetFrame - 文字 2.0・失敗の知らせ')
Widget previewRecordSheetFrameLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewSheetHost(
        editing: true,
        errorMessage: '保存できませんでした。',
      ),
    );
