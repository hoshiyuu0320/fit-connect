import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_sheet_frame.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 記録のシートの枠（showRecordSheet・RecordSheetFrame・破棄の確認・RecordDeleteButton）のテスト。
///
/// 閉じ方は 4 つ（閉じるボタン・背景のタップ・下へのドラッグ・Android の戻る）を確かめる。
/// Flutter 3.41.9 では、ドラッグで閉じると PopScope を通らないので、記録のシートはドラッグで閉じない。

/// シートの状態を外から変える
class _Host {
  final saving = ValueNotifier(false);
  final busy = ValueNotifier(false);
  final dirty = ValueNotifier(false);
  final error = ValueNotifier<String?>(null);
  int discards = 0;
  int primaryTaps = 0;

  /// showRecordSheet の結果（閉じた順）
  final results = <Object?>[];

  /// showRecordSheet を呼んだ回数
  int opens = 0;
}

const _longError = '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';

/// 閉じ方
enum _Close { button, barrier, drag, back }

Future<void> _closeBy(WidgetTester tester, _Close how) async {
  switch (how) {
    case _Close.button:
      await tester.tap(find.byType(FcCloseButton));
    case _Close.barrier:
      // 上の余白（暗幕）を押す
      await tester.tapAt(const Offset(20, 20));
    case _Close.drag:
      await tester.fling(find.text('体重を記録'), const Offset(0, 500), 2000);
    case _Close.back:
      await tester.binding.handlePopRoute();
  }
  await tester.pumpAndSettle();
}

Future<_Host> _open(
  WidgetTester tester, {
  _Host? host,
  Widget? footer,
  Widget? child,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
  double keyboard = 0,
  double safeBottom = 0,
}) async {
  final h = host ?? _Host();
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
  tester.view.viewPadding = FakeViewPadding(bottom: safeBottom * 3);
  tester.view.padding =
      FakeViewPadding(bottom: (keyboard > 0 ? 0 : safeBottom) * 3);
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, app) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: app!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: TextButton(
              onPressed: () async {
                h.opens++;
                final result = await showRecordSheet<Object?>(
                  context,
                  builder: (_) => AnimatedBuilder(
                    animation:
                        Listenable.merge([h.saving, h.busy, h.dirty, h.error]),
                    builder: (context, _) => RecordSheetFrame(
                      title: '体重を記録',
                      primaryLabel: '記録する',
                      primaryLoadingLabel: '記録しています…',
                      onPrimary: () => h.primaryTaps++,
                      saving: h.saving.value,
                      busy: h.busy.value,
                      dirty: h.dirty.value,
                      errorMessage: h.error.value,
                      footer: footer,
                      onDiscard: () => h.discards++,
                      child: child ?? const _Fields(),
                    ),
                  ),
                );
                h.results.add(result);
              },
              child: const Text('開く'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
  return h;
}

class _Fields extends StatelessWidget {
  const _Fields();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FcTextField(label: 'ひとこと'),
      ],
    );
  }
}

Finder get _frame => find.byType(RecordSheetFrame);
Finder get _discardDialog => find.text('入力を破棄しますか？');

Finder _primaryButton(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(FcButton));

void main() {
  group('閉じ方（入力なし）', () {
    for (final how in [_Close.button, _Close.barrier, _Close.back]) {
      testWidgets('${how.name}: 確認を出さずにすぐ閉じる（結果は null）', (tester) async {
        final host = await _open(tester);

        await _closeBy(tester, how);

        expect(_frame, findsNothing);
        expect(_discardDialog, findsNothing);
        expect(host.results, [null]);
        expect(host.discards, 0);
        expect(isRecordSheetOpen, isFalse);
      });
    }

    testWidgets('下へのドラッグでは閉じない（ドラッグを止め、つまみも出さない）', (tester) async {
      final host = await _open(tester);

      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.enableDrag, isFalse);
      expect(sheet.showDragHandle, isFalse);

      await _closeBy(tester, _Close.drag);

      expect(_frame, findsOneWidget);
      expect(host.results, isEmpty);
    });
  });

  group('閉じ方（入力あり）', () {
    for (final how in [_Close.button, _Close.barrier, _Close.back]) {
      testWidgets('${how.name}: 「入力を破棄しますか？」→「キャンセル」で残る', (tester) async {
        final host = _Host()..dirty.value = true;
        await _open(tester, host: host);

        await _closeBy(tester, how);

        expect(_discardDialog, findsOneWidget);
        expect(find.text('キャンセル'), findsOneWidget);
        expect(find.text('破棄する'), findsOneWidget);

        await tester.tap(find.text('キャンセル'));
        await tester.pumpAndSettle();

        expect(_discardDialog, findsNothing);
        expect(_frame, findsOneWidget);
        expect(host.discards, 0);
        expect(host.results, isEmpty);
      });

      testWidgets('${how.name}: 「破棄する」で onDiscard が呼ばれて閉じる', (tester) async {
        final host = _Host()..dirty.value = true;
        await _open(tester, host: host);

        await _closeBy(tester, how);
        await tester.tap(find.text('破棄する'));
        await tester.pumpAndSettle();

        expect(_discardDialog, findsNothing);
        expect(_frame, findsNothing);
        expect(host.discards, 1);
        expect(host.results, [null]);
      });
    }

    testWidgets('下へのドラッグでは閉じず、確認も出ない', (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);

      await _closeBy(tester, _Close.drag);

      expect(_frame, findsOneWidget);
      expect(_discardDialog, findsNothing);
      expect(host.discards, 0);
    });

    testWidgets('確認の背景を押すと確認だけが閉じ、シートは残る', (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);

      await _closeBy(tester, _Close.button);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      expect(_discardDialog, findsNothing);
      expect(_frame, findsOneWidget);
      expect(host.discards, 0);
    });

    testWidgets('「破棄する」は error の色・太さ 500、「キャンセル」は textSecondary（文言で分かる）',
        (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);
      await _closeBy(tester, _Close.button);

      final colors = AppColorsExtension.light;
      final discard = tester.widget<Text>(find.text('破棄する')).style!;
      expect(discard.color, colors.error);
      expect(discard.fontWeight, FontWeight.w500);
      final cancel = tester.widget<Text>(find.text('キャンセル')).style!;
      expect(cancel.color, colors.textSecondary);
    });

    testWidgets('入力を消して dirty でなくなれば、確認なしで閉じる', (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);

      host.dirty.value = false;
      await tester.pump();
      await _closeBy(tester, _Close.button);

      expect(_frame, findsNothing);
      expect(_discardDialog, findsNothing);
    });
  });

  group('保存中・削除などの書き込み中', () {
    for (final dirty in [false, true]) {
      for (final how in _Close.values) {
        testWidgets('保存中（入力${dirty ? 'あり' : 'なし'}）: ${how.name} で閉じない・確認も出ない',
            (tester) async {
          final host = _Host()
            ..saving.value = true
            ..dirty.value = dirty;
          await _open(tester, host: host);

          await _closeBy(tester, how);

          expect(_frame, findsOneWidget);
          expect(_discardDialog, findsNothing);
          expect(host.results, isEmpty);
          expect(host.discards, 0);
        });
      }
    }

    testWidgets('busy（削除など）の間も閉じない', (tester) async {
      final host = _Host()..busy.value = true;
      await _open(tester, host: host);

      for (final how in _Close.values) {
        await _closeBy(tester, how);
        expect(_frame, findsOneWidget, reason: how.name);
      }
      expect(_discardDialog, findsNothing);
    });

    testWidgets('保存中は主ボタンが「記録しています…」になり、押せない', (tester) async {
      final host = _Host()..saving.value = true;
      await _open(tester, host: host);

      expect(find.text('記録しています…'), findsOneWidget);
      expect(find.text('記録する'), findsNothing);
      await tester.tap(find.text('記録しています…'));
      await tester.pump();
      expect(host.primaryTaps, 0);
      // 処理中は薄くしない（無効の見た目ではない）
      expect(
        find.descendant(
          of: _primaryButton('記録しています…'),
          matching: find.byType(Opacity),
        ),
        findsNothing,
      );
    });

    testWidgets('busy の間は主ボタンを押せない（進み具合は出さない・薄く表示）', (tester) async {
      final host = _Host()..busy.value = true;
      await _open(tester, host: host);

      expect(find.text('記録する'), findsOneWidget);
      await tester.tap(find.text('記録する'));
      await tester.pump();
      expect(host.primaryTaps, 0);
      final opacity = tester.widget<Opacity>(
        find.descendant(
          of: _primaryButton('記録する'),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.4);
    });

    testWidgets('保存中は中身を押せず、入力欄のフォーカスが外れる。終われば戻る', (tester) async {
      final host = _Host();
      await _open(tester, host: host);

      await tester.tap(find.byType(TextField));
      await tester.pump();
      FocusNode focusOf() =>
          tester.widget<EditableText>(find.byType(EditableText)).focusNode;
      expect(focusOf().hasFocus, isTrue);

      host.saving.value = true;
      await tester.pump();
      expect(focusOf().hasFocus, isFalse);
      await tester.tap(find.byType(TextField), warnIfMissed: false);
      await tester.pump();
      expect(focusOf().hasFocus, isFalse);

      host.saving.value = false;
      await tester.pump();
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(focusOf().hasFocus, isTrue);
    });

    testWidgets('保存中は閉じるボタンも押せない（読み上げは無効・薄く表示）', (tester) async {
      final handle = tester.ensureSemantics();
      final host = _Host()..saving.value = true;
      await _open(tester, host: host);

      expect(
        tester.getSemantics(find.byType(FcCloseButton)),
        isSemantics(label: '閉じる', isButton: true, isEnabled: false),
      );
      final opacity = tester.widget<Opacity>(
        find.ancestor(
          of: find.byType(FcCloseButton),
          matching: find.byType(Opacity),
        ),
      );
      expect(opacity.opacity, 0.4);
      handle.dispose();
    });

    testWidgets('保存が失敗して終われば、入力ありなら確認、入力なしならすぐ閉じる', (tester) async {
      final host = _Host()
        ..saving.value = true
        ..dirty.value = true;
      await _open(tester, host: host);

      host
        ..saving.value = false
        ..error.value = _longError;
      await tester.pump();
      await _closeBy(tester, _Close.button);
      expect(_discardDialog, findsOneWidget);
    });
  });

  // iOS の数字のキーボードには「完了」が無いので、入力欄の外を押す・中身をドラッグすると閉じる
  group('キーボードを閉じる', () {
    /// 中身の入力欄（既定は「ひとこと」）にフォーカスを入れ、キーボードを出す
    Future<FocusNode> focusField(WidgetTester tester, [Finder? field]) async {
      final target = field ?? find.byType(TextField);
      await tester.showKeyboard(target);
      final node = tester
          .widget<EditableText>(
            find.descendant(of: target, matching: find.byType(EditableText)),
          )
          .focusNode;
      expect(node.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      return node;
    }

    testWidgets('題名を押すとフォーカスが外れてキーボードが閉じる。入力ありでもシートは閉じず、確認も出ない',
        (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);
      final field = await focusField(tester);
      final sheetScope = field.enclosingScope;

      await tester.tap(find.text('体重を記録'));
      await tester.pumpAndSettle();

      expect(field.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(_frame, findsOneWidget);
      expect(_discardDialog, findsNothing);
      expect(host.results, isEmpty);
      expect(host.discards, 0);
      // フォーカスはシートの中に残る（もう一度押しても、シートの外へ移さない）
      expect(FocusManager.instance.primaryFocus, same(sheetScope));
      await tester.tap(find.text('体重を記録'));
      await tester.pump();
      expect(FocusManager.instance.primaryFocus, same(sheetScope));
    });

    testWidgets('部品の無い余白（題名と×の間・入力欄の横・主ボタンの横）を押しても閉じる', (tester) async {
      await _open(tester);
      final titleRect = tester.getRect(find.text('体重を記録'));
      final closeRect = tester.getRect(find.byType(FcCloseButton));
      final fieldRect = tester.getRect(find.byType(TextField));
      final buttonRect = tester.getRect(_primaryButton('記録する'));

      for (final point in [
        // 題名のまわりは、何も押せる部品が無い（外側が opaque で受ける）
        Offset((titleRect.right + closeRect.left) / 2, closeRect.center.dy),
        Offset(fieldRect.left / 2, fieldRect.center.dy),
        Offset(buttonRect.left / 2, buttonRect.center.dy),
      ]) {
        final field = await focusField(tester);

        await tester.tapAt(point);
        await tester.pump();

        expect(field.hasFocus, isFalse, reason: '$point');
        expect(tester.testTextInput.isVisible, isFalse, reason: '$point');
      }
      expect(_frame, findsOneWidget);
    });

    testWidgets('入力欄そのものを押すとフォーカスが入り、もう一度押しても残る', (tester) async {
      await _open(tester);
      FocusNode focusOf() =>
          tester.widget<EditableText>(find.byType(EditableText)).focusNode;

      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(focusOf().hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      // ダブルタップにならないよう間を空けてから、もう一度押す
      await tester.pump(kDoubleTapTimeout * 2);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(focusOf().hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets('中身が長くスクロールできるとき、余白を押す・中身をドラッグするとフォーカスが外れ、キーボードが閉じる',
        (tester) async {
      await _open(
        tester,
        child: Column(
          children: [
            for (var i = 0; i < 30; i++) FcTextField(label: '欄$i'),
          ],
        ),
      );
      final firstField = find.byType(TextField).first;
      var field = await focusField(tester, firstField);

      // スクロールする中身の上の余白（入力欄の横）を押す
      final fieldRect = tester.getRect(firstField);
      await tester.tapAt(Offset(fieldRect.left / 2, fieldRect.center.dy));
      await tester.pump();
      expect(field.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);

      field = await focusField(tester, firstField);
      final top = tester.getTopLeft(find.text('欄0')).dy;

      await tester.drag(find.text('欄2'), const Offset(0, -200));
      await tester.pump();

      // 中身がスクロールした
      expect(tester.getTopLeft(find.text('欄0')).dy, lessThan(top));
      expect(field.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(_frame, findsOneWidget);
    });

    testWidgets('中身が短くスクロールしないときも、中身・題名をドラッグすると閉じる（シートは閉じない）', (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);

      for (final target in [find.text('ひとこと'), find.text('体重を記録')]) {
        final field = await focusField(tester);

        await tester.drag(target, const Offset(0, 100));
        await tester.pumpAndSettle();

        expect(field.hasFocus, isFalse, reason: '$target');
        expect(tester.testTextInput.isVisible, isFalse, reason: '$target');
      }
      expect(_frame, findsOneWidget);
      expect(_discardDialog, findsNothing);
      expect(host.results, isEmpty);
    });

    testWidgets('入力中に中身のボタン・トグルや主ボタンを押すと、その部品が反応する（外側に取られない）', (tester) async {
      var buttonTaps = 0;
      final toggles = <bool>[];
      final host = await _open(
        tester,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const FcTextField(label: 'ひとこと'),
            FcButton.pill(label: '写真を選ぶ', onPressed: () => buttonTaps++),
            FcToggle(
              value: false,
              onChanged: toggles.add,
              semanticLabel: 'トレーナーにも送る',
            ),
          ],
        ),
      );
      await focusField(tester);

      await tester.tap(find.text('写真を選ぶ'));
      await tester.pump();
      expect(buttonTaps, 1);

      await tester.tap(find.byType(FcToggle));
      await tester.pump();
      expect(toggles, [true]);

      await tester.tap(_primaryButton('記録する'));
      await tester.pump();
      expect(host.primaryTaps, 1);
    });

    testWidgets('読み上げでは、シート全体を押せるものにしない', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);

      // 題名から上へたどっても、押す操作（tap）を持つ節が無い
      SemanticsNode? node = tester.getSemantics(find.text('体重を記録'));
      while (node != null) {
        expect(
          node.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
          reason: '$node',
        );
        node = node.parent;
      }
      handle.dispose();
    });
  });

  group('二重に開かない', () {
    testWidgets('開いている間に showRecordSheet を呼んでも開かず、すぐ null を返す', (tester) async {
      final host = await _open(tester);
      expect(isRecordSheetOpen, isTrue);

      final context = tester.element(find.text('開く'));
      final second = await showRecordSheet<Object?>(
        context,
        builder: (_) => const Text('2枚目'),
      );
      await tester.pumpAndSettle();

      expect(second, isNull);
      expect(find.text('2枚目'), findsNothing);
      expect(_frame, findsOneWidget);
      // 1枚目は開いたまま
      expect(host.results, isEmpty);
    });

    testWidgets('入口を続けて押しても 1 枚だけ', (tester) async {
      final host = await _open(tester);

      // シートの暗幕の下にある「開く」を、直接呼び出しで続けて押したことにする
      final button = tester.widget<TextButton>(find.byType(TextButton));
      button.onPressed!();
      button.onPressed!();
      await tester.pumpAndSettle();

      expect(_frame, findsOneWidget);
      expect(host.opens, 3);
      // 2 回目と 3 回目は開かずに null
      expect(host.results, [null, null]);
    });

    for (final how in [_Close.button, _Close.barrier, _Close.back]) {
      testWidgets('${how.name} で閉じたら、また開ける', (tester) async {
        final host = await _open(tester);
        await _closeBy(tester, how);
        expect(isRecordSheetOpen, isFalse);

        await tester.tap(find.text('開く'));
        await tester.pumpAndSettle();

        expect(_frame, findsOneWidget);
        expect(isRecordSheetOpen, isTrue);
        expect(host.opens, 2);
      });
    }

    testWidgets('破棄して閉じたら、また開ける', (tester) async {
      final host = _Host()..dirty.value = true;
      await _open(tester, host: host);
      await _closeBy(tester, _Close.button);
      await tester.tap(find.text('破棄する'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();

      expect(_frame, findsOneWidget);
    });

    testWidgets('前のテストで開いたまま終わっても、次は開ける（閉じたままにならない）', (tester) async {
      await _open(tester);
      expect(_frame, findsOneWidget);
    });
  });

  group('見た目・読み上げ', () {
    testWidgets('題名は見出し（20 / 500）、閉じるの読み上げは「閉じる」', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester);

      expect(
        tester.getSemantics(find.text('体重を記録')),
        isSemantics(label: '体重を記録', isHeader: true),
      );
      final title = tester.widget<Text>(find.text('体重を記録')).style!;
      expect(title.fontSize, 20);
      expect(title.fontWeight, FontWeight.w500);
      expect(
        tester.getSemantics(find.byType(FcCloseButton)),
        isSemantics(label: '閉じる', isButton: true, isEnabled: true),
      );
      handle.dispose();
    });

    testWidgets('閉じるは 44×44 以上、主ボタンは高さ 48 以上で横幅いっぱい', (tester) async {
      await _open(tester);

      final close = tester.getSize(find.byType(FcCloseButton));
      expect(close.width, greaterThanOrEqualTo(44));
      expect(close.height, greaterThanOrEqualTo(44));
      final primary = tester.getRect(_primaryButton('記録する'));
      expect(primary.height, greaterThanOrEqualTo(48));
      // 左右 20 の余白の内側いっぱい
      expect(primary.width, 390 - AppSpacing.pageHorizontal * 2);
    });

    testWidgets('面は surface・上の角丸は 23（テーマ）・暗幕は rgba(0,0,0,.32)', (tester) async {
      await _open(tester);

      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, AppColorsExtension.light.surface);
      expect(
        (material.shape as RoundedRectangleBorder).borderRadius,
        const BorderRadius.vertical(top: Radius.circular(23)),
      );
      final barrier =
          tester.widgetList<ModalBarrier>(find.byType(ModalBarrier)).last;
      expect(barrier.color, Colors.black.withValues(alpha: 0.32));
    });

    testWidgets('失敗の知らせは主ボタンのすぐ上（中身のスクロールの外）', (tester) async {
      final host = _Host()..error.value = _longError;
      await _open(tester, host: host);

      final notice = find.byType(FcInlineNotice);
      expect(notice, findsOneWidget);
      expect(find.text(_longError), findsOneWidget);
      final noticeRect = tester.getRect(notice);
      final buttonRect = tester.getRect(_primaryButton('記録する'));
      expect(buttonRect.top - noticeRect.bottom, AppSpacing.md);
      // 中身（入力欄）より下
      expect(noticeRect.top,
          greaterThan(tester.getRect(find.byType(TextField)).bottom));
      // 中身（入力欄）のスクロールの外
      final bodyScroll = find
          .ancestor(
            of: find.byType(TextField),
            matching: find.byType(SingleChildScrollView),
          )
          .first;
      expect(find.descendant(of: bodyScroll, matching: notice), findsNothing);
    });

    testWidgets('中身が長いときは中身がスクロールし、シートは上の余白を残して止まる・主ボタンは画面の中', (tester) async {
      await _open(
        tester,
        child: Column(
          children: [
            for (var i = 0; i < 30; i++) FcTextField(label: '欄$i'),
          ],
        ),
      );

      final sheetTop = tester.getTopLeft(find.byType(BottomSheet)).dy;
      expect(sheetTop, greaterThanOrEqualTo(AppSpacing.huge));
      final button = tester.getRect(_primaryButton('記録する'));
      expect(button.bottom, lessThanOrEqualTo(844));
      // 最初の欄が見え、最後の欄は下にある（スクロールで出る）
      expect(find.text('欄0'), findsOneWidget);
      await tester.dragUntilVisible(
        find.text('欄29'),
        find.text('欄0'),
        const Offset(0, -200),
      );
      expect(tester.getRect(find.text('欄29')).bottom,
          lessThanOrEqualTo(tester.getRect(_primaryButton('記録する')).top));
    });

    testWidgets('キーボードが出たら、シートはキーボードの上に出る（主ボタンも）', (tester) async {
      const keyboard = 300.0;
      await _open(tester, keyboard: keyboard, safeBottom: 34);

      final button = tester.getRect(_primaryButton('記録する'));
      expect(button.bottom, lessThanOrEqualTo(844 - keyboard));
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThanOrEqualTo(button.top));
    });

    testWidgets('下端の安全領域があれば、主ボタンの下はそのぶん空ける', (tester) async {
      await _open(tester, safeBottom: 34);

      final button = tester.getRect(_primaryButton('記録する'));
      expect(844 - button.bottom, 34);
    });

    for (final keyboard in [0.0, 300.0]) {
      testWidgets(
          '文字 2.0・幅 320（キーボード ${keyboard.toInt()}）: 失敗の知らせ・footer があってもはみ出さない',
          (tester) async {
        final host = _Host()..error.value = _longError;
        await _open(
          tester,
          host: host,
          textScale: 2.0,
          size: const Size(320, 640),
          keyboard: keyboard,
          footer: RecordDeleteButton(onPressed: () {}),
          child: Column(
            children: [
              for (var i = 0; i < 4; i++) FcTextField(label: '欄$i'),
            ],
          ),
        );

        expect(tester.takeException(), isNull);
        expect(find.text('体重を記録'), findsOneWidget);
        // 左右の余白は 16（幅 360 未満）
        final primary = tester.getRect(_primaryButton('記録する'));
        expect(primary.left, AppSpacing.pageHorizontalCompact);
        expect(primary.height, greaterThanOrEqualTo(48));
      });
    }

    testWidgets('ダークでも描ける（面は dark の surface）', (tester) async {
      final host = _Host()..error.value = _longError;
      await _open(tester, host: host, brightness: Brightness.dark);

      expect(tester.takeException(), isNull);
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, AppColorsExtension.dark.surface);
    });
  });

  group('RecordDeleteButton', () {
    Future<void> pumpButton(
      WidgetTester tester, {
      VoidCallback? onPressed,
      bool loading = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Center(
              child: RecordDeleteButton(onPressed: onPressed, loading: loading),
            ),
          ),
        ),
      );
    }

    testWidgets('「この記録を削除」・trash2・error の色・押せる高さ 44 以上', (tester) async {
      var taps = 0;
      await pumpButton(tester, onPressed: () => taps++);

      final colors = AppColorsExtension.light;
      expect(find.text('この記録を削除'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('この記録を削除')).style!.color,
        colors.error,
      );
      final icon = tester.widget<Icon>(find.byIcon(LucideIcons.trash2));
      expect(icon.color, colors.error);
      expect(
        tester.getSize(find.byType(RecordDeleteButton)).height,
        greaterThanOrEqualTo(44),
      );

      await tester.tap(find.text('この記録を削除'));
      expect(taps, 1);
    });

    testWidgets('loading の間は「処理しています…」で押せない（薄くしない）', (tester) async {
      var taps = 0;
      await pumpButton(tester, onPressed: () => taps++, loading: true);

      expect(find.text('処理しています…'), findsOneWidget);
      await tester.tap(find.text('処理しています…'));
      expect(taps, 0);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    });

    testWidgets('onPressed が null なら押せない（不透明度 0.4）・読み上げは無効のボタン',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpButton(tester);

      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.4);
      expect(
        tester.getSemantics(find.byType(RecordDeleteButton)),
        isSemantics(label: 'この記録を削除', isButton: true, isEnabled: false),
      );
      handle.dispose();
    });
  });

  group('showRecordConfirmDialog', () {
    Future<Future<bool>> openDialog(WidgetTester tester) async {
      late Future<bool> result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => result = showRecordConfirmDialog(
                    context,
                    title: 'この記録を削除しますか？',
                    confirmLabel: '削除する',
                  ),
                  child: const Text('開く'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('「削除する」で true', (tester) async {
      final result = await openDialog(tester);
      expect(find.text('この記録を削除しますか？'), findsOneWidget);
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();
      expect(await result, isTrue);
    });

    testWidgets('「キャンセル」で false', (tester) async {
      final result = await openDialog(tester);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
    });

    testWidgets('外を押して閉じても false', (tester) async {
      final result = await openDialog(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(await result, isFalse);
    });
  });
}
