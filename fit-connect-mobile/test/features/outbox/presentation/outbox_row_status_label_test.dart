import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';

/// 行のラベル（OutboxRowStatusLabel）のテスト
Future<void> _pump(
  WidgetTester tester,
  OutboxRowLabel label, {
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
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
        body: Align(
          alignment: Alignment.topLeft,
          child: OutboxRowStatusLabel(label: label),
        ),
      ),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    final colors = brightness == Brightness.dark
        ? AppColorsExtension.dark
        : AppColorsExtension.light;

    testWidgets('送信待ちの 3 つは clock と textSecondary（${brightness.name}）',
        (tester) async {
      for (final label in [
        OutboxRowLabel.pending,
        OutboxRowLabel.pendingUpdate,
        OutboxRowLabel.pendingDelete,
      ]) {
        await _pump(tester, label, brightness: brightness);
        // 文の中のアイコン（WidgetSpan）の置き場の文字が前に付くので、含むかで探す
        expect(find.textContaining(label.text), findsOneWidget);
        final icon = tester.widget<Icon>(find.byType(Icon));
        expect(icon.icon, LucideIcons.clock);
        expect(icon.color, colors.textSecondary);
        final text = tester.widget<Text>(find.byType(Text));
        expect(text.style?.color, colors.textSecondary);
      }
    });

    testWidgets('送れませんでしたは alertCircle と error（${brightness.name}）',
        (tester) async {
      await _pump(tester, OutboxRowLabel.failed, brightness: brightness);
      expect(find.textContaining('送れませんでした'), findsOneWidget);
      final icon = tester.widget<Icon>(find.byType(Icon));
      expect(icon.icon, LucideIcons.alertCircle);
      expect(icon.color, colors.error);
      expect(tester.widget<Text>(find.byType(Text)).style?.color, colors.error);
    });
  }

  testWidgets('読み上げはラベルの文字（アイコンは読まない）', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, OutboxRowLabel.pendingUpdate);
    expect(find.bySemanticsLabel('変更を送信待ち'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('文字 2.0 では、アイコンも文字に合わせて大きくなる（はみ出さない）', (tester) async {
    await _pump(tester, OutboxRowLabel.failed);
    // Icon 自体は拡大しないが、文の中の部品（WidgetSpan）として文字の倍率で大きく描かれる
    final normal = tester.getRect(find.byType(Icon));
    await _pump(
      tester,
      OutboxRowLabel.failed,
      textScale: 2.0,
      size: const Size(320, 568),
    );
    expect(tester.takeException(), isNull);
    final large = tester.getRect(find.byType(Icon));
    expect(large.height, closeTo(normal.height * 2, 0.01));
    expect(large.right, lessThanOrEqualTo(320));
  });
}
