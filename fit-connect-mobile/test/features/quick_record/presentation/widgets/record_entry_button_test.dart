import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 記録タブの「〇〇を記録」のテスト

Future<void> _pump(
  WidgetTester tester, {
  required RecordKind kind,
  VoidCallback? onPressed,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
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
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              children: [
                RecordEntryButton(kind: kind, onPressed: onPressed ?? () {}),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// ボタンの面（角丸の塗り）
BoxDecoration _face(WidgetTester tester) => tester
    .widget<DecoratedBox>(
      find.descendant(
        of: find.byType(RecordEntryButton),
        matching: find.byType(DecoratedBox),
      ),
    )
    .decoration as BoxDecoration;

void main() {
  testWidgets('文言は「体重を記録」「食事を記録」「運動を記録」', (tester) async {
    const labels = {
      RecordKind.weight: '体重を記録',
      RecordKind.meal: '食事を記録',
      RecordKind.exercise: '運動を記録',
    };
    for (final MapEntry(key: kind, value: label) in labels.entries) {
      expect(RecordEntryButton.labelFor(kind), label);
      await _pump(tester, kind: kind);
      expect(find.text(label), findsOneWidget, reason: kind.name);
    }
  });

  testWidgets('控えめなピルを横幅いっぱいに、先頭に Lucide の plus', (tester) async {
    await _pump(tester, kind: RecordKind.weight);

    final button = tester.widget<FcButton>(find.byType(FcButton));
    expect(button.variant, FcButtonVariant.pill);
    expect(button.quiet, isTrue);
    expect(button.expand, isTrue);
    expect(button.icon, LucideIcons.plus);
    expect(button.iconPosition, FcIconPosition.start);

    // 横幅いっぱい（画面の左右 20 の内側）
    expect(tester.getSize(find.byType(RecordEntryButton)).width, 390 - 20 * 2);
    // plus は文言の前
    expect(
      tester.getRect(find.byIcon(LucideIcons.plus)).right,
      lessThanOrEqualTo(tester.getRect(find.text('体重を記録')).left),
    );

    final light = AppColorsExtension.light;
    expect(_face(tester).color, light.surfaceSecondary);
    expect(
      tester.widget<Text>(find.text('体重を記録')).style!.color,
      light.textPrimary,
    );
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.plus)).color,
      light.textPrimary,
    );
  });

  testWidgets('押すと onPressed。読み上げは「体重を記録」のボタン', (tester) async {
    final handle = tester.ensureSemantics();
    var pressed = 0;
    await _pump(tester, kind: RecordKind.weight, onPressed: () => pressed++);

    expect(
      tester.getSemantics(find.bySemanticsLabel('体重を記録')),
      isSemantics(
        label: '体重を記録',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );

    await tester.tap(find.byType(RecordEntryButton));
    await tester.pumpAndSettle();
    expect(pressed, 1);
    handle.dispose();
  });

  testWidgets('押せる範囲は高さ 44 以上', (tester) async {
    await _pump(tester, kind: RecordKind.meal);

    expect(
      tester.getSize(find.byType(RecordEntryButton)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('ダーク: 面は surfaceSecondary・文字は textPrimary（ダーク）', (tester) async {
    await _pump(tester, kind: RecordKind.exercise, brightness: Brightness.dark);

    final dark = AppColorsExtension.dark;
    expect(_face(tester).color, dark.surfaceSecondary);
    expect(
      tester.widget<Text>(find.text('運動を記録')).style!.color,
      dark.textPrimary,
    );
  });

  testWidgets('文字 2.0・幅 320 でもはみ出さない（縮めない）', (tester) async {
    await _pump(
      tester,
      kind: RecordKind.exercise,
      textScale: 2.0,
      size: const Size(320, 640),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('運動を記録'), findsOneWidget);
    expect(tester.getSize(find.byType(RecordEntryButton)).width, 320 - 20 * 2);
    expect(
      tester.getSize(find.byType(RecordEntryButton)).height,
      greaterThanOrEqualTo(44),
    );
  });
}
