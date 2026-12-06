import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_dialog.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

/// 送れなかったときのダイアログ（showOutboxFailedDialog）のテスト
final _pressedAt = DateTime.utc(2026, 12, 5, 22, 30);

const _title = '送れませんでした';
const _fix = '直して送る';
const _retry = 'もう一度送る';
const _discard = '消す';
const _close = '閉じる';

OutboxItem _failed(
  OutboxOperation operation, {
  String? reason = OutboxFailureReason.rejected,
}) =>
    OutboxItem(
      id: 'item-1',
      uid: 'user-1',
      clientId: 'client-1',
      kind: RecordKind.weight,
      operation: operation,
      recordId: 'record-1',
      values: operation == OutboxOperation.delete
          ? const {}
          : const {'weight': 61.1},
      pressedAt: _pressedAt,
      state: OutboxState.failed,
      attempts: 1,
      lastReason: reason,
      queuedAt: _pressedAt,
    );

/// ダイアログの結果（閉じるまで [done] は false）
class _Result {
  bool done = false;
  OutboxFailedAction? action;
}

/// ボタンからダイアログを開く（開いたところで返す）
Future<_Result> _open(
  WidgetTester tester,
  OutboxItem item, {
  bool canFix = true,
  Size size = const Size(390, 844),
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final result = _Result();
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
      home: Builder(
        builder: (context) => Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: TextButton(
              onPressed: () async {
                result.action = await showOutboxFailedDialog(
                  context,
                  item: item,
                  canFix: canFix,
                );
                result.done = true;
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
  return result;
}

Finder _button(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextButton),
    );

/// ボタン [label] の文字の色
Color? _labelColor(WidgetTester tester, String label) => tester
    .widget<RichText>(
      find.descendant(of: _button(label), matching: find.byType(RichText)),
    )
    .text
    .style
    ?.color;

void main() {
  group('題・理由・操作', () {
    testWidgets('編集の拒否: 題・理由・「消す」「閉じる」「直して送る」', (tester) async {
      await _open(tester, _failed(OutboxOperation.update));
      expect(find.text(_title), findsOneWidget);
      expect(find.text('この内容では送れませんでした。'), findsOneWidget);
      expect(_button(_discard), findsOneWidget);
      expect(_button(_close), findsOneWidget);
      expect(_button(_fix), findsOneWidget);
      expect(find.text(_retry), findsNothing);
      // 横に並ぶときは「消す」「閉じる」「直して送る」の順（主の操作が右）
      final discard = tester.getCenter(_button(_discard));
      final close = tester.getCenter(_button(_close));
      final fix = tester.getCenter(_button(_fix));
      expect(discard.dy, close.dy);
      expect(discard.dx, lessThan(close.dx));
      expect(close.dx, lessThan(fix.dx));
    });

    testWidgets('作成も「直して送る」を出す', (tester) async {
      await _open(tester, _failed(OutboxOperation.create));
      expect(_button(_fix), findsOneWidget);
      expect(find.text(_retry), findsNothing);
    });

    testWidgets('理由ごとの本文（文言の表のとおり）', (tester) async {
      const texts = {
        OutboxFailureReason.recordedAtOutOfRange:
            '日時が記録できる範囲（31日前から今まで）の外です。端末の時計がずれていないか確かめてください。',
        OutboxFailureReason.notFound: '記録が見つかりませんでした。ほかの端末で削除された可能性があります。',
        OutboxFailureReason.photoMissing: '写真が見つかりませんでした。写真を選び直してください。',
        OutboxFailureReason.photoRejected: '写真を保存できませんでした。',
        OutboxFailureReason.invalid: 'この内容では送れませんでした。',
      };
      for (final MapEntry(key: reason, value: text) in texts.entries) {
        final result = await _open(
            tester, _failed(OutboxOperation.create, reason: reason));
        expect(find.text(text), findsOneWidget, reason: reason);
        await tester.tap(_button(_close));
        await tester.pumpAndSettle();
        expect(result.done, isTrue);
      }
    });

    testWidgets('記録が見つからない（notFound）は「直して送る」を出さない', (tester) async {
      await _open(
        tester,
        _failed(OutboxOperation.update, reason: OutboxFailureReason.notFound),
      );
      expect(find.text(_fix), findsNothing);
      expect(_button(_discard), findsOneWidget);
      expect(_button(_close), findsOneWidget);
    });

    testWidgets('一覧に元の行が無い（canFix: false）ときは「直して送る」を出さない', (tester) async {
      await _open(tester, _failed(OutboxOperation.update), canFix: false);
      expect(find.text(_fix), findsNothing);
      expect(_button(_discard), findsOneWidget);
    });

    testWidgets('削除は「直して送る」の代わりに「もう一度送る」', (tester) async {
      await _open(tester, _failed(OutboxOperation.delete));
      expect(_button(_retry), findsOneWidget);
      expect(find.text(_fix), findsNothing);
      expect(_button(_discard), findsOneWidget);
      expect(_button(_close), findsOneWidget);
    });

    test('actionsFor（閉じるを除く操作）', () {
      expect(
        OutboxFailedDialog.actionsFor(operation: OutboxOperation.update),
        [OutboxFailedAction.discard, OutboxFailedAction.fix],
      );
      expect(
        OutboxFailedDialog.actionsFor(
          operation: OutboxOperation.create,
          reason: OutboxFailureReason.notFound,
        ),
        [OutboxFailedAction.discard],
      );
      expect(
        OutboxFailedDialog.actionsFor(
          operation: OutboxOperation.update,
          canFix: false,
        ),
        [OutboxFailedAction.discard],
      );
      expect(
        OutboxFailedDialog.actionsFor(
          operation: OutboxOperation.delete,
          reason: OutboxFailureReason.rejected,
          canFix: false,
        ),
        [OutboxFailedAction.discard, OutboxFailedAction.retry],
      );
    });
  });

  group('返り値', () {
    testWidgets('「直して送る」→ fix', (tester) async {
      final result = await _open(tester, _failed(OutboxOperation.update));
      await tester.tap(_button(_fix));
      await tester.pumpAndSettle();
      expect(result.done, isTrue);
      expect(result.action, OutboxFailedAction.fix);
      expect(find.text(_title), findsNothing);
    });

    testWidgets('「もう一度送る」→ retry', (tester) async {
      final result = await _open(tester, _failed(OutboxOperation.delete));
      await tester.tap(_button(_retry));
      await tester.pumpAndSettle();
      expect(result.action, OutboxFailedAction.retry);
    });

    testWidgets('「消す」→ discard', (tester) async {
      final result = await _open(tester, _failed(OutboxOperation.create));
      await tester.tap(_button(_discard));
      await tester.pumpAndSettle();
      expect(result.done, isTrue);
      expect(result.action, OutboxFailedAction.discard);
    });

    testWidgets('「閉じる」→ null', (tester) async {
      final result = await _open(tester, _failed(OutboxOperation.update));
      await tester.tap(_button(_close));
      await tester.pumpAndSettle();
      expect(result.done, isTrue);
      expect(result.action, isNull);
    });

    testWidgets('外を押して閉じる → null', (tester) async {
      final result = await _open(tester, _failed(OutboxOperation.update));
      await tester.tapAt(const Offset(4, 820));
      await tester.pumpAndSettle();
      expect(result.done, isTrue);
      expect(result.action, isNull);
      expect(find.text(_title), findsNothing);
    });
  });

  group('見た目', () {
    for (final brightness in Brightness.values) {
      testWidgets(
          '「消す」は error、「閉じる」は textSecondary、主の操作は accent の文字（${brightness.name}）',
          (tester) async {
        await _open(
          tester,
          _failed(OutboxOperation.update),
          brightness: brightness,
        );
        final colors = brightness == Brightness.dark
            ? AppColorsExtension.dark
            : AppColorsExtension.light;
        expect(_labelColor(tester, _discard), colors.error);
        expect(_labelColor(tester, _close), colors.textSecondary);
        expect(_labelColor(tester, _fix), colors.accent);
      });

      testWidgets(
          '幅 320・文字 2.0: はみ出さず、操作は縦に積み（主の操作が上・「消す」が下）、押せる大きさは 44 以上（${brightness.name}）',
          (tester) async {
        await _open(
          tester,
          _failed(
            OutboxOperation.create,
            reason: OutboxFailureReason.recordedAtOutOfRange,
          ),
          size: const Size(320, 568),
          textScale: 2.0,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);

        final fix = tester.getRect(_button(_fix));
        final close = tester.getRect(_button(_close));
        final discard = tester.getRect(_button(_discard));
        expect(fix.bottom, lessThanOrEqualTo(close.top));
        expect(close.bottom, lessThanOrEqualTo(discard.top));
        for (final rect in [fix, close, discard]) {
          expect(rect.height, greaterThanOrEqualTo(44));
          expect(rect.width, greaterThanOrEqualTo(44));
          expect(rect.right, lessThanOrEqualTo(320));
          expect(rect.bottom, lessThanOrEqualTo(568));
        }

        // 本文が長くても、スクロールすれば最後まで読める（切らない）
        final reason = find.textContaining('端末の時計がずれていないか');
        await tester.ensureVisible(reason);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.widget<Text>(reason).maxLines, isNull);
      });
    }

    testWidgets('削除のダイアログも幅 320・文字 2.0 ではみ出さない', (tester) async {
      await _open(
        tester,
        _failed(OutboxOperation.delete),
        size: const Size(320, 568),
        textScale: 2.0,
      );
      expect(tester.takeException(), isNull);
      final retry = tester.getRect(_button(_retry));
      expect(retry.height, greaterThanOrEqualTo(44));
      expect(retry.right, lessThanOrEqualTo(320));
    });
  });
}
