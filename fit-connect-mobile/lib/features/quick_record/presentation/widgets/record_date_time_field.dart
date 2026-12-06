import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/workout/presentation/widgets/workout_sheet_handle.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';
import 'package:fit_connect_mobile/shared/widgets/japanese_cupertino_localizations.dart';

/// 記録のシートの「日時」の行（フェーズ10.2 設計 §4.6・計画上の判断 1・2）。
///
/// - 見出し「日時」と値（「今」または「12月5日（金）19:30」）。押せるときは右に矢印。
///   読み上げは「日時、今」のように 1 つにまとめる
/// - 押すと「日時を選ぶ」のシート（日付と時刻のホイール・24 時間・1 分刻み）。選べる範囲は
///   7 日前の 0:00（端末の時間帯）から今まで（未来は選べない）。最初の位置は今の値（「今」なら今）で、
///   範囲の外なら範囲に収める。「キャンセル」「決定」「今にする」
/// - 作成: [value] が null なら「今」（保存のときに日時を送らない）。「今にする」で null に戻す
/// - 編集: [original] に元の日時を渡す。[value] には選んだ日時（null なら [original] を出す）。
///   「今にする」は今の時刻（分まで）を選ぶ（編集で null は「日時を変えない」の意味なので）。
///   [original] が範囲より前なら押せない行にして「7日より前の記録は日時を変えられません」
/// - [enabled] が false（「トレーナーにも送る」がオン）なら、値は「今」で押せず、「送った時刻になります」
class RecordDateTimeField extends StatelessWidget {
  const RecordDateTimeField({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.original,
    this.now = DateTime.now,
  });

  /// 選んだ日時。作成では null が「今」
  final DateTime? value;

  /// 選び直したとき（作成の「今にする」は null）
  final ValueChanged<DateTime?> onChanged;

  /// false なら押せない（送るとき。値は「今」で「送った時刻になります」と添える）
  final bool enabled;

  /// 編集のときの元の日時（作成では null）
  final DateTime? original;

  /// 「今」の時刻（テストで差し替える）
  @visibleForTesting
  final DateTime Function() now;

  /// 選べる範囲の始まり。[now] の日（端末の時間帯）の 7 日前の 0:00
  static DateTime earliestFor(DateTime now) {
    final local = now.toLocal();
    return DateTime(local.year, local.month, local.day - 7);
  }

  Future<void> _pick(BuildContext context) async {
    final current = now().toLocal();
    final earliest = earliestFor(current);
    final shown = (value ?? original)?.toLocal() ?? current;
    final pick = await _showRecordDateTimePicker(
      context,
      initial: _clampToMinute(shown, earliest, current),
      minimum: earliest,
      maximum: current,
    );
    if (pick == null) return;
    if (pick.isNow) {
      onChanged(original == null ? null : _toMinute(now().toLocal()));
    } else {
      onChanged(pick.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = now();
    final editing = original != null;
    final tooOld =
        editing && original!.isBefore(earliestFor(current)) && enabled;
    final tappable = enabled && !tooOld;

    final shown = enabled ? (value ?? original)?.toLocal() : null;
    final valueText = shown == null ? '今' : recordDateTimeLabel(shown);
    final caption =
        !enabled ? '送った時刻になります' : (tooOld ? '7日より前の記録は日時を変えられません' : null);

    return FcListRow(
      title: '日時',
      caption: caption,
      trailing: FcRowValue.text(valueText, muted: !tappable),
      onTap: tappable ? () => _pick(context) : null,
      semanticLabel: [
        '日時',
        valueText,
        if (caption != null) caption,
      ].join('、'),
    );
  }
}

/// 分より下（秒・ミリ秒）を落とす（ホイールは 1 分刻み）
DateTime _toMinute(DateTime t) =>
    DateTime(t.year, t.month, t.day, t.hour, t.minute);

/// [t] を分にそろえて [minimum]〜[maximum] に収める
DateTime _clampToMinute(DateTime t, DateTime minimum, DateTime maximum) {
  final minute = _toMinute(t);
  if (minute.isBefore(minimum)) return minimum;
  if (minute.isAfter(maximum)) return _toMinute(maximum);
  return minute;
}

/// 「日時を選ぶ」のシートの結果（キャンセルは null）
class _DateTimePick {
  const _DateTimePick.at(DateTime this.value);
  const _DateTimePick.now() : value = null;

  /// 選んだ日時。null は「今にする」
  final DateTime? value;

  bool get isNow => value == null;
}

/// 「日時を選ぶ」のシートを開く（記録のシートの上に重ねる）。
/// 下へのドラッグ・外を押す・「キャンセル」は null
Future<_DateTimePick?> _showRecordDateTimePicker(
  BuildContext context, {
  required DateTime initial,
  required DateTime minimum,
  required DateTime maximum,
}) {
  return showModalBottomSheet<_DateTimePick>(
    context: context,
    // 面の色と上の角丸 23 はテーマ（BottomSheetTheme）に任せる
    isScrollControlled: true,
    useSafeArea: true,
    // 正本のシートの暗幕 rgba(0,0,0,.32)
    barrierColor: Colors.black.withValues(alpha: 0.32),
    builder: (_) => _RecordDateTimePickerSheet(
      initial: initial,
      minimum: minimum,
      maximum: maximum,
    ),
  );
}

/// 「日時を選ぶ」のシートの中身（つまみ・題名・「今にする」・ホイール・「キャンセル」「決定」）。
///
/// 見た目は記録のリマインダーの時刻のシートに合わせる。ホイールは OS の文字サイズに合わせて
/// 大きくならない（`CupertinoDatePicker` が拡大を止める）。題名とボタンは拡大に追従し、
/// 入りきらなければシートがスクロールする
class _RecordDateTimePickerSheet extends StatefulWidget {
  const _RecordDateTimePickerSheet({
    required this.initial,
    required this.minimum,
    required this.maximum,
  });

  final DateTime initial;
  final DateTime minimum;
  final DateTime maximum;

  @override
  State<_RecordDateTimePickerSheet> createState() =>
      _RecordDateTimePickerSheetState();
}

class _RecordDateTimePickerSheetState
    extends State<_RecordDateTimePickerSheet> {
  /// ホイールの高さ（iOS の日時の選択と同じ 216）
  static const double _wheelHeight = 216;

  /// 上端・下端の余白（正本のシート 10 / 30。記録のリマインダーの時刻のシートと同じ）
  static const double _topPadding = 10;
  static const double _bottomPadding = 30;

  late DateTime _selected = widget.initial;

  void _decide() {
    Navigator.of(context).pop(
      _DateTimePick.at(
        _clampToMinute(_selected, widget.minimum, widget.maximum),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    // 端末の下端の安全領域（ホームインジケータ）が下端の余白より大きければそちらを使う
    final bottom =
        math.max(_bottomPadding, MediaQuery.viewPaddingOf(context).bottom);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(horizontal, _topPadding, horizontal, bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const WorkoutSheetHandle(),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    '日時を選ぶ',
                    style: AppTextStyles.sectionHeading(context),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              FcButton.text(
                label: '今にする',
                expand: false,
                onPressed: () =>
                    Navigator.of(context).pop(const _DateTimePick.now()),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: _wheelHeight,
            child: _RecordDateTimeWheel(
              initial: widget.initial,
              minimum: widget.minimum,
              maximum: widget.maximum,
              onChanged: (value) => _selected = value,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FcButton.pill(
                  label: 'キャンセル',
                  quiet: true,
                  expand: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: FcButton.pill(
                  label: '決定',
                  expand: true,
                  onPressed: _decide,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 日付と時刻のホイール（日付・時・分の 3 列。24 時間・1 分刻み）。
///
/// - 日付の列は「今日」「12月5日(金)」、時・分の読み上げは「19時」「30分」
///   （[JapaneseCupertinoLocalizations]）
/// - 数字は DS の数値（20 / 500・等幅数字・textPrimary）、面は surface（ライト・ダークで読める。
///   記録のリマインダーの時刻のホイールと同じ）
/// - 狭い画面で 3 列が入りきらないときだけ、列が重ならない大きさまで文字を小さくする
///   （ホイールは OS の文字サイズでは大きくならないので、幅だけで決まる）
class _RecordDateTimeWheel extends StatelessWidget {
  const _RecordDateTimeWheel({
    required this.initial,
    required this.minimum,
    required this.maximum,
    required this.onChanged,
  });

  final DateTime initial;
  final DateTime minimum;
  final DateTime maximum;
  final ValueChanged<DateTime> onChanged;

  /// `CupertinoDatePicker` が列の左右に空ける余白（Flutter の内部の値 `_kDatePickerPadSize`）
  static const double _pickerColumnPadding = 12;

  /// 3 列の文字のほかに要る幅（列ごとの左右の余白）。ホイールの外側の余白は、幅が足りなければ
  /// `CupertinoDatePicker` が詰める（列は詰めない）ので見込まない
  static const double _pickerPaddingTotal = _pickerColumnPadding * 2 * 3;

  /// 文字を小さくするときの下限（キャプションの大きさ）
  static const double _minFontSize = 12;

  static const JapaneseCupertinoLocalizations _labels =
      JapaneseCupertinoLocalizations();

  /// [style] で 3 列（日付・時・分）の最も長い項目を並べたときの幅（`CupertinoDatePicker` の見積もりと同じ項目）
  static double _columnsWidth(TextStyle style, TextDirection direction) {
    double widest(Iterable<String> texts) => texts
        .map(
          (text) => TextPainter.computeMaxIntrinsicWidth(
            text: TextSpan(text: text, style: style),
            textDirection: direction,
          ),
        )
        .reduce(math.max);

    return widest([
          for (var month = 1; month <= 12; month++)
            _labels.datePickerMediumDate(DateTime(2018, month, 25)),
        ]) +
        widest([for (var h = 0; h < 24; h++) _labels.datePickerHour(h)]) +
        widest([for (var m = 0; m < 60; m++) _labels.datePickerMinute(m)]);
  }

  /// 幅 [maxWidth] に 3 列が入る数値の文字。入るなら DS の大きさ（20）のまま
  static TextStyle _fittingStyle(BuildContext context, double maxWidth) {
    final base = AppTextStyles.metric(
      context,
      size: FcNumSize.compact.fontSize,
    );
    if (!maxWidth.isFinite) return base;
    final direction = Directionality.of(context);
    final room = maxWidth - _pickerPaddingTotal;
    final baseWidth = _columnsWidth(base, direction);
    if (baseWidth <= room) return base;

    // 幅は文字の大きさにほぼ比例するので、比で見積もってから 1 ずつ下げて確かめる
    var size = math.max(
      _minFontSize,
      (base.fontSize! * room / baseWidth).floorToDouble(),
    );
    var style = AppTextStyles.metric(context, size: size);
    while (size > _minFontSize && _columnsWidth(style, direction) > room) {
      size -= 1;
      style = AppTextStyles.metric(context, size: size);
    }
    return style;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final cupertino = CupertinoTheme.of(context);

    return LayoutBuilder(
      builder: (context, constraints) => Localizations.override(
        context: context,
        delegates: const [JapaneseCupertinoLocalizations.delegate],
        child: CupertinoTheme(
          data: cupertino.copyWith(
            textTheme: cupertino.textTheme.copyWith(
              dateTimePickerTextStyle:
                  _fittingStyle(context, constraints.maxWidth),
            ),
          ),
          child: CupertinoDatePicker(
            mode: CupertinoDatePickerMode.dateAndTime,
            use24hFormat: true,
            initialDateTime: initial,
            minimumDate: minimum,
            maximumDate: maximum,
            backgroundColor: colors.surface,
            onDateTimeChanged: onChanged,
          ),
        ),
      ),
    );
  }
}

// ============================================
// Previews
// ============================================

/// プレビューの「今」（2025年12月6日（土）10:30）
DateTime _previewNow() => DateTime(2025, 12, 6, 10, 30);

/// 日時の行の状態を並べる（作成「今」・選んだ日時・送るとき・編集で範囲の外）
class _PreviewFieldList extends StatelessWidget {
  const _PreviewFieldList();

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
            FcRowsCard(
              children: [
                RecordDateTimeField(
                  value: null,
                  onChanged: (_) {},
                  now: _previewNow,
                ),
                RecordDateTimeField(
                  value: DateTime(2025, 12, 5, 19, 30),
                  onChanged: (_) {},
                  now: _previewNow,
                ),
                RecordDateTimeField(
                  value: null,
                  enabled: false,
                  onChanged: (_) {},
                  now: _previewNow,
                ),
                RecordDateTimeField(
                  value: null,
                  original: DateTime(2025, 11, 20, 8, 10),
                  onChanged: (_) {},
                  now: _previewNow,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 「日時を選ぶ」のシートを、本物と同じ面・角丸（23）・暗幕で画面の下に重ねて見せる
class _PreviewPickerHost extends StatelessWidget {
  const _PreviewPickerHost();

  @override
  Widget build(BuildContext context) {
    final now = _previewNow();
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
              child: _RecordDateTimePickerSheet(
                initial: DateTime(2025, 12, 5, 19, 30),
                minimum: RecordDateTimeField.earliestFor(now),
                maximum: now,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

@Preview(name: 'RecordDateTimeField - 今・選んだ日時・送るとき・編集で範囲の外')
Widget previewRecordDateTimeField() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewFieldList(),
    );

@Preview(name: 'RecordDateTimeField - ダーク')
Widget previewRecordDateTimeFieldDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewFieldList(),
    );

@Preview(name: 'RecordDateTimeField - 文字 2.0')
Widget previewRecordDateTimeFieldLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewFieldList(),
    );

@Preview(name: '日時を選ぶシート')
Widget previewRecordDateTimePickerSheet() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewPickerHost(),
    );

@Preview(name: '日時を選ぶシート - ダーク')
Widget previewRecordDateTimePickerSheetDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewPickerHost(),
    );

@Preview(name: '日時を選ぶシート - 文字 2.0（ホイールは拡大しない）')
Widget previewRecordDateTimePickerSheetLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewPickerHost(),
    );
