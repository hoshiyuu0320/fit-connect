import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_date_time_field.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 記録のシートの「日時」の行と「日時を選ぶ」のシートのテスト。
///
/// 「今」はテストで固定する（[RecordDateTimeField.now]）。ホイールの日付の列の「今日」だけは
/// `CupertinoDatePicker` が端末の時計で決めるので、「今日」を見るテストは本当の今日の日付を使う。

/// 2025年12月6日（土）10:30
final _now = DateTime(2025, 12, 6, 10, 30);

/// 選べる範囲の始まり（7 日前の 0:00）
final _earliest = DateTime(2025, 11, 29);

/// 行を置いたページ。選び直した値を [changes] に記録し、行にも反映する
class _FieldHost extends StatefulWidget {
  const _FieldHost({
    required this.value,
    required this.now,
    required this.changes,
    this.enabled = true,
    this.original,
  });

  final DateTime? value;
  final DateTime Function() now;
  final List<DateTime?> changes;
  final bool enabled;
  final DateTime? original;

  @override
  State<_FieldHost> createState() => _FieldHostState();
}

class _FieldHostState extends State<_FieldHost> {
  late DateTime? _value = widget.value;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              RecordDateTimeField(
                value: _value,
                enabled: widget.enabled,
                original: widget.original,
                now: widget.now,
                onChanged: (value) {
                  widget.changes.add(value);
                  setState(() => _value = value);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<List<DateTime?>> _pumpField(
  WidgetTester tester, {
  DateTime? value,
  DateTime? now,
  bool enabled = true,
  DateTime? original,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  final changes = <DateTime?>[];
  final fixedNow = now ?? _now;
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: _FieldHost(
        value: value,
        now: () => fixedNow,
        changes: changes,
        enabled: enabled,
        original: original,
      ),
    ),
  );
  return changes;
}

Future<void> _openPicker(WidgetTester tester) async {
  await tester.tap(find.byType(RecordDateTimeField));
  await tester.pumpAndSettle();
}

CupertinoDatePicker _picker(WidgetTester tester) =>
    tester.widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker));

/// ホイールの列（0 = 日付・1 = 時・2 = 分）
Finder _column(int index) => find.byType(CupertinoPicker).at(index);

void main() {
  group('日時の行', () {
    testWidgets('作成で値が null なら「今」。押せて右に矢印、読み上げは「日時、今」', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpField(tester);

      expect(find.text('日時'), findsOneWidget);
      expect(find.text('今'), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(RecordDateTimeField)),
        isSemantics(label: '日時、今', isButton: true, isEnabled: true),
      );
      expect(
        tester.getSize(find.byType(RecordDateTimeField)).height,
        greaterThanOrEqualTo(44),
      );
      handle.dispose();
    });

    testWidgets('選んだ日時は「12月5日（金）19:30」（全角のかっこ）', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpField(tester, value: DateTime(2025, 12, 5, 19, 30));

      expect(find.text('12月5日（金）19:30'), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(RecordDateTimeField)),
        isSemantics(label: '日時、12月5日（金）19:30', isButton: true),
      );
      handle.dispose();
    });

    testWidgets('UTC の日時は端末の時間帯で出す', (tester) async {
      final local = DateTime(2025, 12, 5, 8, 5);
      await _pumpField(tester, value: local.toUtc());

      expect(find.text('12月5日（金）8:05'), findsOneWidget);
    });

    testWidgets('送るとき（enabled: false）: 値は「今」・「送った時刻になります」・押せない',
        (tester) async {
      final handle = tester.ensureSemantics();
      final changes = await _pumpField(
        tester,
        enabled: false,
        value: DateTime(2025, 12, 5, 19, 30),
      );

      expect(find.text('今'), findsOneWidget);
      expect(find.text('送った時刻になります'), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsNothing);
      expect(
        tester.getSemantics(find.byType(RecordDateTimeField)),
        isSemantics(label: '日時、今、送った時刻になります', isButton: false),
      );

      // 押せない行は押しても何も起きない（押せる対象が無いので警告は出さない）
      await tester.tap(find.byType(RecordDateTimeField), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker), findsNothing);
      expect(changes, isEmpty);
      handle.dispose();
    });

    testWidgets('編集で元の日時が 7 日前の 0:00 より前: 押せず「7日より前の記録は日時を変えられません」',
        (tester) async {
      final handle = tester.ensureSemantics();
      final original = DateTime(2025, 11, 28, 23, 59);
      await _pumpField(tester, original: original);

      expect(find.text('11月28日（金）23:59'), findsOneWidget);
      expect(find.text('7日より前の記録は日時を変えられません'), findsOneWidget);
      expect(find.byIcon(LucideIcons.chevronRight), findsNothing);
      expect(
        tester.getSemantics(find.byType(RecordDateTimeField)),
        isSemantics(
          label: '日時、11月28日（金）23:59、7日より前の記録は日時を変えられません',
          isButton: false,
        ),
      );

      // 押せない行は押しても何も起きない（押せる対象が無いので警告は出さない）
      await tester.tap(find.byType(RecordDateTimeField), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker), findsNothing);
      handle.dispose();
    });

    testWidgets('編集で元の日時がちょうど 7 日前の 0:00 なら押せる（値は元の日時）', (tester) async {
      await _pumpField(tester, original: _earliest);

      expect(find.text('11月29日（土）0:00'), findsOneWidget);
      expect(find.text('7日より前の記録は日時を変えられません'), findsNothing);
      await _openPicker(tester);
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      expect(_picker(tester).initialDateTime, _earliest);
    });

    testWidgets('文字 2.0・幅 320 でもはみ出さない（値は折り返す）', (tester) async {
      await _pumpField(
        tester,
        value: DateTime(2025, 12, 5, 19, 30),
        textScale: 2.0,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('12月5日（金）19:30'), findsOneWidget);
    });

    testWidgets('earliestFor は端末の時間帯の 7 日前の 0:00（月をまたいでも）', (tester) async {
      expect(RecordDateTimeField.earliestFor(_now), _earliest);
      expect(
        RecordDateTimeField.earliestFor(DateTime(2026, 3, 3, 0, 0, 1)),
        DateTime(2026, 2, 24),
      );
    });
  });

  group('「日時を選ぶ」のシート', () {
    testWidgets('題名（見出し）・日付と時刻のホイール（24 時間・1 分刻み）・範囲・ボタン', (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpField(tester);
      await _openPicker(tester);

      expect(find.text('日時を選ぶ'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('日時を選ぶ')),
        isSemantics(label: '日時を選ぶ', isHeader: true),
      );
      final picker = _picker(tester);
      expect(picker.mode, CupertinoDatePickerMode.dateAndTime);
      expect(picker.use24hFormat, isTrue);
      expect(picker.minuteInterval, 1);
      expect(picker.minimumDate, _earliest);
      expect(picker.maximumDate, _now);
      expect(find.text('キャンセル'), findsOneWidget);
      expect(find.text('決定'), findsOneWidget);
      expect(find.text('今にする'), findsOneWidget);
      // Material の日付の選択（英語）は使わない
      expect(find.byType(DatePickerDialog), findsNothing);
      handle.dispose();
    });

    testWidgets('ボタンはどれも押せる範囲 44 以上', (tester) async {
      await _pumpField(tester);
      await _openPicker(tester);

      for (final label in ['キャンセル', '決定', '今にする']) {
        final size = tester.getSize(
          find.ancestor(of: find.text(label), matching: find.byType(FcButton)),
        );
        expect(size.height, greaterThanOrEqualTo(44), reason: label);
        expect(size.width, greaterThanOrEqualTo(44), reason: label);
      }
    });

    testWidgets('最初の位置: 「今」なら今（分にそろえる）', (tester) async {
      await _pumpField(tester, now: DateTime(2025, 12, 6, 10, 30, 45, 500));
      await _openPicker(tester);

      expect(_picker(tester).initialDateTime, DateTime(2025, 12, 6, 10, 30));
    });

    testWidgets('最初の位置: 選んだ日時があればその日時', (tester) async {
      final value = DateTime(2025, 12, 4, 7, 15);
      await _pumpField(tester, value: value);
      await _openPicker(tester);

      expect(_picker(tester).initialDateTime, value);
    });

    testWidgets('最初の位置: 選んだ日時が範囲より前なら 7 日前の 0:00、今より後なら今', (tester) async {
      await _pumpField(tester, value: DateTime(2025, 11, 20, 9, 0));
      await _openPicker(tester);
      expect(_picker(tester).initialDateTime, _earliest);
    });

    testWidgets('最初の位置: 選んだ日時が今より後なら今に収める', (tester) async {
      await _pumpField(tester, value: DateTime(2025, 12, 6, 23, 0));
      await _openPicker(tester);
      expect(_picker(tester).initialDateTime, _now);
    });

    testWidgets('「キャンセル」では変わらない', (tester) async {
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();

      expect(find.byType(CupertinoDatePicker), findsNothing);
      expect(changes, isEmpty);
      expect(find.text('今'), findsOneWidget);
    });

    testWidgets('シートの外を押して閉じても変わらない', (tester) async {
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(changes, isEmpty);
    });

    testWidgets('回さずに「決定」は最初の位置の日時（今なら今の時刻を選んだことになる）', (tester) async {
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();

      expect(changes, [_now]);
      expect(find.text('12月6日（土）10:30'), findsOneWidget);
    });

    testWidgets('時・分を回して「決定」で、選んだ日時になる', (tester) async {
      final handle = tester.ensureSemantics();
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      // 10時 → 9時、30分 → 29分
      tester.semantics.decrease(find.semantics.byValue('10時'));
      await tester.pumpAndSettle();
      tester.semantics.decrease(find.semantics.byValue('30分'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();

      expect(changes, [DateTime(2025, 12, 6, 9, 29)]);
      expect(find.text('12月6日（土）9:29'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('日付を回して「決定」で、前の日の同じ時刻になる', (tester) async {
      final handle = tester.ensureSemantics();
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      tester.semantics.decrease(find.semantics.byValue('12月6日(土)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();

      expect(changes, [DateTime(2025, 12, 5, 10, 30)]);
      handle.dispose();
    });

    testWidgets('「今にする」（作成）で null に戻り、「今」と出る', (tester) async {
      final changes = await _pumpField(
        tester,
        value: DateTime(2025, 12, 5, 19, 30),
      );
      await _openPicker(tester);

      await tester.tap(find.text('今にする'));
      await tester.pumpAndSettle();

      expect(changes, [null]);
      expect(find.text('今'), findsOneWidget);
      expect(find.byType(CupertinoDatePicker), findsNothing);
    });

    testWidgets('「今にする」（編集）は今の時刻（分まで）を選ぶ（編集の null は「変えない」なので）', (tester) async {
      final changes = await _pumpField(
        tester,
        now: DateTime(2025, 12, 6, 10, 30, 45),
        original: DateTime(2025, 12, 5, 19, 30),
      );
      await _openPicker(tester);

      await tester.tap(find.text('今にする'));
      await tester.pumpAndSettle();

      expect(changes, [DateTime(2025, 12, 6, 10, 30)]);
      expect(find.text('12月6日（土）10:30'), findsOneWidget);
    });

    testWidgets('範囲: 今より後は選べない（時を先へ回しても今に戻る）', (tester) async {
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      // 時の列を上へ 3 項目（項目の高さ 32）回して 13 時へ
      await tester.drag(_column(1), const Offset(0, -32.0 * 3));
      await tester.pumpAndSettle();
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();

      expect(changes, hasLength(1));
      expect(changes.single!.isAfter(_now), isFalse);
    });

    testWidgets('範囲: 7 日前の 0:00 より前は選べない（日付を前へ回しても範囲の始まりに止まる）', (tester) async {
      final changes = await _pumpField(tester);
      await _openPicker(tester);

      // 日付の列を下へ 12 項目回して、範囲（7 日前まで）より前へ
      for (var i = 0; i < 4; i++) {
        await tester.drag(_column(0), const Offset(0, 32.0 * 3));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();

      expect(changes, hasLength(1));
      final picked = changes.single!;
      expect(picked.isBefore(_earliest), isFalse);
      expect(DateUtils.isSameDay(picked, _earliest), isTrue);
    });

    testWidgets('ホイールの日付は「今日」「12月5日(金)」（半角のかっこ）、時・分の読み上げは日本語', (tester) async {
      final handle = tester.ensureSemantics();
      final today = DateTime.now();
      // 「今日」は端末の時計で決まるので、本当の今日の 10:30 を「今」にする
      final now = DateTime(today.year, today.month, today.day, 10, 30);
      await _pumpField(tester, now: now);
      await _openPicker(tester);

      final dateColumn = _column(0);
      expect(
        find.descendant(of: dateColumn, matching: find.text('今日')),
        findsOneWidget,
      );
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      const weekdays = ['月', '火', '水', '木', '金', '土', '日'];
      expect(
        find.descendant(
          of: dateColumn,
          matching: find.text(
            '${yesterday.month}月${yesterday.day}日(${weekdays[yesterday.weekday - 1]})',
          ),
        ),
        findsOneWidget,
      );
      expect(find.semantics.byValue('今日'), findsOne);
      expect(find.semantics.byValue('10時'), findsOne);
      expect(find.semantics.byValue('30分'), findsOne);
      expect(
        find.semantics.byValue(RegExp("Today|o'clock|minute")),
        findsNothing,
      );
      handle.dispose();
    });

    testWidgets('ダーク: ホイールの数字は textPrimary・面は surface', (tester) async {
      await _pumpField(tester, brightness: Brightness.dark);
      await _openPicker(tester);

      final dark = AppColorsExtension.dark;
      final hour = tester.widget<Text>(
        find.descendant(of: _column(1), matching: find.text('10')),
      );
      expect(hour.style!.color, dark.textPrimary);
      expect(_picker(tester).backgroundColor, dark.surface);
    });

    testWidgets('入る幅（390）なら数字は DS の数値（20 / 500・等幅数字）', (tester) async {
      await _pumpField(tester);
      await _openPicker(tester);

      final style = tester
          .widget<Text>(
              find.descendant(of: _column(1), matching: find.text('10')))
          .style!;
      expect(style.fontSize, FcNumSize.compact.fontSize);
      expect(style.fontWeight, FontWeight.w500);
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    for (final (size, shrinks) in [
      (const Size(390, 844), false),
      (const Size(320, 640), true),
    ]) {
      testWidgets(
          '幅 ${size.width.toInt()}・文字 2.0: シートははみ出さず、ホイールの項目は 1 行のまま列も重ならない'
          '（${shrinks ? '狭いので数字を小さくする' : 'DS の大きさのまま'}）', (tester) async {
        // 日付の項目がいちばん長くなる日（月・日が 2 桁）にする
        await _pumpField(
          tester,
          now: DateTime(2025, 12, 26, 10, 30),
          textScale: 2.0,
          size: size,
        );
        await _openPicker(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('日時を選ぶ'), findsOneWidget);

        final date = find.descendant(
          of: _column(0),
          matching: find.text('12月26日(金)'),
        );
        final hour = find.descendant(of: _column(1), matching: find.text('10'));
        final minute =
            find.descendant(of: _column(2), matching: find.text('30'));
        final wheel = tester.getRect(find.byType(CupertinoDatePicker));
        for (final label in [date, hour, minute]) {
          // 列に詰められて折り返していない
          final paragraph = tester.renderObject<RenderParagraph>(
            find.descendant(of: label, matching: find.byType(RichText)),
          );
          expect(
            paragraph.size.width,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5,
            ),
          );
          // ホイールの幅の中にある
          final rect = tester.getRect(label);
          expect(rect.left, greaterThanOrEqualTo(wheel.left - 0.5));
          expect(rect.right, lessThanOrEqualTo(wheel.right + 0.5));
        }
        expect(
          tester.getRect(date).right,
          lessThanOrEqualTo(tester.getRect(hour).left),
        );
        expect(
          tester.getRect(hour).right,
          lessThanOrEqualTo(tester.getRect(minute).left),
        );

        // ホイールは OS の文字サイズでは大きくならない。狭いときだけ小さくする（キャプションの 12 まで）
        final fontSize = tester.widget<Text>(hour).style!.fontSize!;
        if (shrinks) {
          expect(fontSize, lessThan(FcNumSize.compact.fontSize));
          expect(fontSize, greaterThanOrEqualTo(12));
        } else {
          expect(fontSize, FcNumSize.compact.fontSize);
        }

        // 「決定」まで見える（スクロールして出せる）
        await tester.ensureVisible(find.text('決定'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('決定'));
        await tester.pumpAndSettle();
        expect(find.byType(CupertinoDatePicker), findsNothing);
      });
    }
  });
}
