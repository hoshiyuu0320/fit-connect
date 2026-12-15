import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:pocket_buddy/core/theme/app_colors.dart';
import 'package:pocket_buddy/core/theme/app_theme.dart';
import 'package:pocket_buddy/features/quick_record/models/record_drafts.dart';
import 'package:pocket_buddy/features/quick_record/presentation/widgets/record_entry_button.dart';

/// 記録タブの右下に浮かぶ「＋ 〇〇を記録」（ピル型の拡張 FAB）のテスト

Widget _app({
  required Widget home,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  EdgeInsets padding = EdgeInsets.zero,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        padding: padding,
        disableAnimations: disableAnimations,
      ),
      child: child!,
    ),
    home: home,
  );
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// ボタン単体（右寄せ）
Future<void> _pumpButton(
  WidgetTester tester, {
  required RecordKind kind,
  VoidCallback? onPressed,
  bool extended = true,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  _setSize(tester, size);
  await tester.pumpWidget(
    _app(
      brightness: brightness,
      textScale: textScale,
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: RecordEntryButton(
            kind: kind,
            extended: extended,
            onPressed: onPressed ?? () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 本文（長い一覧）の上に浮かべた状態
Future<void> _pumpLayout(
  WidgetTester tester, {
  VoidCallback? onPressed,
  EdgeInsets padding = EdgeInsets.zero,
  bool disableAnimations = false,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  _setSize(tester, size);
  await tester.pumpWidget(
    _app(
      padding: padding,
      disableAnimations: disableAnimations,
      textScale: textScale,
      home: Scaffold(
        body: RecordEntryFabLayout(
          kind: RecordKind.meal,
          onPressed: onPressed ?? () {},
          child: ListView(
            padding: EdgeInsets.only(
              bottom: padding.bottom + RecordEntryFabLayout.reservedHeight,
            ),
            children: [
              // 中に横スクロールがあっても、縮み・広がりには関係しない
              SizedBox(
                key: const Key('horizontal'),
                height: 80,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (var i = 0; i < 20; i++)
                      SizedBox(width: 120, child: Text('横 $i')),
                  ],
                ),
              ),
              for (var i = 0; i < 40; i++)
                SizedBox(height: 80, child: Text('行 $i')),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _button => find.byType(RecordEntryButton);

/// ボタンの面（角丸の塗り）
BoxDecoration _face(WidgetTester tester) => tester
    .widget<DecoratedBox>(
      find.descendant(of: _button, matching: find.byType(DecoratedBox)).first,
    )
    .decoration as BoxDecoration;

bool _extended(WidgetTester tester) =>
    tester.widget<RecordEntryButton>(_button).extended;

/// 縦の一覧（外側）
Finder get _verticalList => find.byType(Scrollable).first;

void main() {
  testWidgets('文言は「体重を記録」「食事を記録」「運動を記録」', (tester) async {
    const labels = {
      RecordKind.weight: '体重を記録',
      RecordKind.meal: '食事を記録',
      RecordKind.exercise: '運動を記録',
    };
    for (final MapEntry(key: kind, value: label) in labels.entries) {
      expect(RecordEntryButton.labelFor(kind), label);
      await _pumpButton(tester, kind: kind);
      expect(find.text(label), findsOneWidget, reason: kind.name);
    }
  });

  testWidgets(
      '高さ 52 の完全なピル。先頭に Lucide の plus、面は actionFill・文字は onAction・薄い影 1 つ',
      (tester) async {
    await _pumpButton(tester, kind: RecordKind.weight);

    expect(tester.getSize(_button).height, 52);
    // plus は文言の前
    expect(
      tester.getRect(find.byIcon(LucideIcons.plus)).right,
      lessThanOrEqualTo(tester.getRect(find.text('体重を記録')).left),
    );
    // 文言は 15 / 500
    final text = tester.widget<Text>(find.text('体重を記録'));
    expect(text.style!.fontSize, 15);
    expect(text.style!.fontWeight, FontWeight.w500);
    expect(text.maxLines, 1);

    final light = AppColorsExtension.light;
    final face = _face(tester);
    expect(face.color, light.actionFill);
    expect(face.borderRadius, BorderRadius.circular(26));
    expect(face.gradient, isNull);
    expect(face.boxShadow, hasLength(1));
    expect(face.boxShadow!.single.color, light.shadow);
    expect(face.boxShadow!.single.blurRadius, 16);
    expect(face.boxShadow!.single.offset, const Offset(0, 4));
    expect(text.style!.color, light.onAction);
    expect(
      tester.widget<Icon>(find.byIcon(LucideIcons.plus)).color,
      light.onAction,
    );
  });

  testWidgets('ダーク: 面は actionFill・文字は onAction（ダーク）', (tester) async {
    await _pumpButton(
      tester,
      kind: RecordKind.exercise,
      brightness: Brightness.dark,
    );

    final dark = AppColorsExtension.dark;
    expect(_face(tester).color, dark.actionFill);
    expect(
      tester.widget<Text>(find.text('運動を記録')).style!.color,
      dark.onAction,
    );
  });

  testWidgets('押すと onPressed。読み上げは「体重を記録」のボタン', (tester) async {
    final handle = tester.ensureSemantics();
    var pressed = 0;
    await _pumpButton(
      tester,
      kind: RecordKind.weight,
      onPressed: () => pressed++,
    );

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

    await tester.tap(_button);
    await tester.pumpAndSettle();
    expect(pressed, 1);
    handle.dispose();
  });

  testWidgets('縮んだ円: 52×52 で plus だけ。読み上げは全文のまま、押すと onPressed', (tester) async {
    final handle = tester.ensureSemantics();
    var pressed = 0;
    await _pumpButton(
      tester,
      kind: RecordKind.meal,
      extended: false,
      onPressed: () => pressed++,
    );

    expect(tester.getSize(_button), const Size(52, 52));
    expect(find.byIcon(LucideIcons.plus), findsOneWidget);
    // plus は円の中央
    expect(
      tester.getCenter(find.byIcon(LucideIcons.plus)),
      tester.getCenter(_button),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('食事を記録')),
      isSemantics(
        label: '食事を記録',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    expect(
      tester.widget<Tooltip>(find.byType(Tooltip)).message,
      '食事を記録',
    );

    await tester.tap(_button);
    await tester.pumpAndSettle();
    expect(pressed, 1);
    handle.dispose();
  });

  testWidgets('押せる範囲は文言つき・円のどちらでも 44×44 以上', (tester) async {
    for (final extended in [true, false]) {
      await _pumpButton(tester, kind: RecordKind.meal, extended: extended);
      final size = tester.getSize(_button);
      expect(size.width, greaterThanOrEqualTo(44), reason: '$extended');
      expect(size.height, greaterThanOrEqualTo(44), reason: '$extended');
    }
  });

  testWidgets('文字 2.0・幅 375 でもはみ出さず、1 行のまま右端から左へ伸びる', (tester) async {
    await _pumpButton(
      tester,
      kind: RecordKind.exercise,
      textScale: 2.0,
      size: const Size(375, 667),
    );

    expect(tester.takeException(), isNull);
    final rect = tester.getRect(_button);
    expect(rect.right, 375);
    expect(rect.height, 52);
    // 画面幅 − 左右の余白 20 × 2 まで
    expect(rect.width, lessThanOrEqualTo(375 - 20 * 2));
    final textRect = tester.getRect(find.text('運動を記録'));
    expect(textRect.left, greaterThanOrEqualTo(rect.left));
    expect(textRect.right, lessThanOrEqualTo(rect.right));
  });

  group('RecordEntryFabLayout', () {
    testWidgets('右は余白 20、下はナビのカプセルの上端の 16 上（padding.bottom 121 → 下から 95）',
        (tester) async {
      await _pumpLayout(
        tester,
        padding: const EdgeInsets.only(top: 47, bottom: 121),
      );

      final rect = tester.getRect(_button);
      expect(rect.right, 390 - 20);
      // ナビのカプセルの上端は下から 121 − 28 − 14 = 79。その 16 上
      expect(rect.bottom, 844 - 79 - 16);
      expect(rect.bottom, lessThanOrEqualTo(844 - 79));
      expect(RecordEntryFabLayout.reservedHeight, 52 + 16);
    });

    testWidgets('ナビが無い（padding.bottom 0）ときも下から 16', (tester) async {
      await _pumpLayout(tester);
      expect(tester.getRect(_button).bottom, 844 - 16);
    });

    testWidgets('下へスクロールすると円に縮み、上へスクロールすると広がる', (tester) async {
      var pressed = 0;
      await _pumpLayout(tester, onPressed: () => pressed++);
      expect(_extended(tester), isTrue);
      final extendedWidth = tester.getSize(_button).width;
      expect(extendedWidth, greaterThan(52));

      // 下へ（内容が上へ動く）
      await tester.drag(_verticalList, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(_extended(tester), isFalse);
      expect(tester.getSize(_button), const Size(52, 52));
      // 縮んでいても文言（読み上げ用）は残り、押せる
      expect(find.text('食事を記録'), findsOneWidget);
      await tester.tap(_button);
      await tester.pumpAndSettle();
      expect(pressed, 1);

      // 上へ
      await tester.drag(_verticalList, const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(_extended(tester), isTrue);
      expect(tester.getSize(_button).width, extendedWidth);
    });

    testWidgets('先頭まで戻ると広がる', (tester) async {
      await _pumpLayout(tester);
      await tester.drag(_verticalList, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(_extended(tester), isFalse);

      await tester.fling(_verticalList, const Offset(0, 2000), 3000);
      await tester.pumpAndSettle();
      expect(_extended(tester), isTrue);
    });

    testWidgets('中の横スクロールでは縮まない', (tester) async {
      await _pumpLayout(tester);
      await tester.drag(
          find.byKey(const Key('horizontal')), const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(_extended(tester), isTrue);
    });

    testWidgets('「動きを減らす」のときは縮めない（常に文言つき）', (tester) async {
      await _pumpLayout(tester, disableAnimations: true);
      await tester.drag(_verticalList, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(_extended(tester), isTrue);
      expect(tester.getSize(_button).width, greaterThan(52));
    });

    testWidgets('文字 2.0・幅 375 でもはみ出さない', (tester) async {
      await _pumpLayout(
        tester,
        textScale: 2.0,
        size: const Size(375, 667),
        padding: const EdgeInsets.only(bottom: 121),
      );
      expect(tester.takeException(), isNull);
      final rect = tester.getRect(_button);
      expect(rect.left, greaterThanOrEqualTo(20));
      expect(rect.right, 375 - 20);
    });
  });
}
