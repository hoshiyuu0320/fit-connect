import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/trainer_share_toggle.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 記録のシートの「トレーナーにも送る」のテスト

const _title = 'トレーナーにも送る';
const _offCaption = 'トレーナーの記録の画面には出ます。通知はしません';
const _onCaption = 'メッセージとして送ります。トレーナーに通知が届きます';
const _disabledCaption = '過去の日時の記録は送れません';

/// スイッチを置いたページ。切り替えた値を [changes] に記録し、スイッチにも反映する
class _ToggleHost extends StatefulWidget {
  const _ToggleHost({
    required this.value,
    required this.enabled,
    required this.changes,
  });

  final bool value;
  final bool enabled;
  final List<bool> changes;

  @override
  State<_ToggleHost> createState() => _ToggleHostState();
}

class _ToggleHostState extends State<_ToggleHost> {
  late bool _value = widget.value;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              TrainerShareToggle(
                value: _value,
                enabled: widget.enabled,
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

Future<List<bool>> _pump(
  WidgetTester tester, {
  bool value = false,
  bool enabled = true,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  final changes = <bool>[];
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: _ToggleHost(value: value, enabled: enabled, changes: changes),
    ),
  );
  return changes;
}

void main() {
  testWidgets('FcListRow.toggle の形。オフの説明は「トレーナーの記録の画面には出ます。通知はしません」',
      (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester);

    final row = tester.widget<FcListRow>(find.byType(FcListRow));
    expect(row.title, _title);
    expect(row.toggleValue, isFalse);
    expect(find.text(_offCaption), findsOneWidget);
    expect(find.text(_onCaption), findsNothing);

    expect(
      tester.getSemantics(find.byType(TrainerShareToggle)),
      isSemantics(
        label: '$_title、$_offCaption',
        hasToggledState: true,
        isToggled: false,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    handle.dispose();
  });

  testWidgets('行のどこを押しても切り替わり、オンの説明は「メッセージとして送ります。トレーナーに通知が届きます」',
      (tester) async {
    final handle = tester.ensureSemantics();
    final changes = await _pump(tester);

    // 見出しを押す → オン
    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();
    expect(changes, [true]);
    expect(find.text(_onCaption), findsOneWidget);
    expect(find.text(_offCaption), findsNothing);
    expect(
      tester.getSemantics(find.byType(TrainerShareToggle)),
      isSemantics(
        label: '$_title、$_onCaption',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );

    // 説明を押す → オフ
    await tester.tap(find.text(_onCaption));
    await tester.pumpAndSettle();
    expect(changes, [true, false]);
    expect(find.text(_offCaption), findsOneWidget);

    // スイッチを押す → オン
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    expect(changes, [true, false, true]);
    handle.dispose();
  });

  testWidgets('読み上げの操作（タップ）でも切り替わる', (tester) async {
    final handle = tester.ensureSemantics();
    final changes = await _pump(tester);

    tester.semantics.tap(find.semantics.byLabel('$_title、$_offCaption'));
    await tester.pumpAndSettle();
    expect(changes, [true]);
    expect(find.text(_onCaption), findsOneWidget);
    handle.dispose();
  });

  testWidgets('押せない（enabled: false）: 説明は「過去の日時の記録は送れません」。押しても変わらない',
      (tester) async {
    final handle = tester.ensureSemantics();
    final changes = await _pump(tester, enabled: false);

    expect(find.text(_disabledCaption), findsOneWidget);
    expect(find.text(_offCaption), findsNothing);
    expect(find.text(_onCaption), findsNothing);
    expect(
      tester.widget<CupertinoSwitch>(find.byType(CupertinoSwitch)).onChanged,
      isNull,
    );
    expect(
      tester.getSemantics(find.byType(TrainerShareToggle)),
      isSemantics(
        label: '$_title、$_disabledCaption',
        hasToggledState: true,
        isToggled: false,
        hasEnabledState: true,
        isEnabled: false,
        hasTapAction: false,
      ),
    );

    await tester.tap(find.text(_title));
    await tester.tap(find.byType(CupertinoSwitch));
    await tester.pumpAndSettle();
    expect(changes, isEmpty);
    handle.dispose();
  });

  testWidgets('押せる範囲は高さ 44 以上（行・スイッチ）', (tester) async {
    await _pump(tester);

    expect(
      tester.getSize(find.byType(TrainerShareToggle)).height,
      greaterThanOrEqualTo(44),
    );
    expect(
      tester.getSize(find.byType(FcToggle)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('文字 2.0・幅 320 でもはみ出さない（説明は折り返して行が伸びる）', (tester) async {
    await _pump(tester, textScale: 2.0, size: const Size(320, 640));

    expect(tester.takeException(), isNull);
    expect(find.text(_offCaption), findsOneWidget);
    final caption = tester.getRect(find.text(_offCaption));
    final toggle = tester.getRect(find.byType(FcToggle));
    // 説明はスイッチに重ならない
    expect(caption.right, lessThanOrEqualTo(toggle.left));
    expect(
      tester.getSize(find.byType(TrainerShareToggle)).height,
      greaterThan(44),
    );
  });
}
