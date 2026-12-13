import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 一覧に元の行が無い、送れなかった項目の行（OutboxFailedRow・outboxFailedRowTitle）のテスト
final _pressedAt = DateTime.utc(2026, 12, 5, 22, 30);

const _failedText = '送れませんでした';

OutboxItem _failed(
  RecordKind kind,
  OutboxOperation operation, {
  String reason = OutboxFailureReason.notFound,
}) =>
    OutboxItem(
      id: 'item-${kind.name}-${operation.name}',
      uid: 'user-1',
      clientId: 'client-1',
      kind: kind,
      operation: operation,
      recordId: 'record-1',
      values: operation == OutboxOperation.delete
          ? const {}
          : switch (kind) {
              RecordKind.weight => const {'weight': 61.1},
              RecordKind.meal => const {'notes': '鮭の定食'},
              RecordKind.exercise => const {'memo': 'ジョギング'},
            },
      pressedAt: _pressedAt,
      state: OutboxState.failed,
      attempts: 1,
      lastReason: reason,
      queuedAt: _pressedAt,
    );

/// 行を記録のカード（FcRowsCard）に入れて置く
Future<void> _pump(
  WidgetTester tester,
  List<Widget> rows, {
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
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.pageHorizontalCompact),
          child: FcRowsCard(children: rows),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('outboxFailedRowTitle', () {
    test('種類と操作で「〜の記録」「〜の記録の変更」「〜の記録の削除」', () {
      const expected = {
        RecordKind.weight: ['体重の記録', '体重の記録の変更', '体重の記録の削除'],
        RecordKind.meal: ['食事の記録', '食事の記録の変更', '食事の記録の削除'],
        RecordKind.exercise: ['運動の記録', '運動の記録の変更', '運動の記録の削除'],
      };
      for (final MapEntry(key: kind, value: titles) in expected.entries) {
        expect(
          [
            for (final operation in [
              OutboxOperation.create,
              OutboxOperation.update,
              OutboxOperation.delete,
            ])
              outboxFailedRowTitle(_failed(kind, operation)),
          ],
          titles,
          reason: kind.name,
        );
      }
    });
  });

  group('OutboxFailedRow', () {
    testWidgets('記録の行に、題と補足の先頭のラベル「送れませんでした」（alertCircle・error の色）と右の矢印',
        (tester) async {
      final item = _failed(RecordKind.weight, OutboxOperation.update);
      await _pump(tester, [OutboxFailedRow(item: item, onTap: () {})]);

      final row = tester.widget<FcListRow>(find.byType(FcListRow));
      expect(row.density, FcRowDensity.record);
      expect(row.title, '体重の記録の変更');
      expect(row.caption, isNull);
      expect(row.trailing, isNull);
      expect(
        tester
            .widget<OutboxRowStatusLabel>(find.byType(OutboxRowStatusLabel))
            .label,
        OutboxRowLabel.failed,
      );

      expect(find.text('体重の記録の変更'), findsOneWidget);
      // 文の中のアイコンの置き場の文字が前に付くので、含むかで探す
      expect(find.textContaining(_failedText), findsOneWidget);
      final colors = AppColorsExtension.light;
      expect(
        tester.widget<Icon>(find.byIcon(LucideIcons.alertCircle)).color,
        colors.error,
      );
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);

      // ラベルは題の下の行の先頭
      final title = tester.getRect(find.text('体重の記録の変更'));
      final label = tester.getRect(find.byType(OutboxRowStatusLabel));
      expect(label.left, title.left);
      expect(label.top, greaterThanOrEqualTo(title.bottom));
    });

    testWidgets('3 つの操作の行を並べられる（題がそれぞれ違う）', (tester) async {
      await _pump(tester, [
        for (final (kind, operation) in [
          (RecordKind.weight, OutboxOperation.create),
          (RecordKind.meal, OutboxOperation.update),
          (RecordKind.exercise, OutboxOperation.delete),
        ])
          OutboxFailedRow(
            key: ValueKey('$kind-$operation'),
            item: _failed(kind, operation),
            onTap: () {},
          ),
      ]);
      expect(find.text('体重の記録'), findsOneWidget);
      expect(find.text('食事の記録の変更'), findsOneWidget);
      expect(find.text('運動の記録の削除'), findsOneWidget);
      expect(find.byType(OutboxRowStatusLabel), findsNWidgets(3));
      expect(find.byIcon(LucideIcons.chevronRight), findsNWidgets(3));
    });

    testWidgets('行のどこを押しても onTap が 1 回。押す範囲は高さ 44 以上', (tester) async {
      var taps = 0;
      await _pump(tester, [
        OutboxFailedRow(
          item: _failed(RecordKind.meal, OutboxOperation.create),
          onTap: () => taps++,
        ),
      ]);
      expect(
        tester.getSize(find.byType(OutboxFailedRow)).height,
        greaterThanOrEqualTo(AppSizes.minTouch),
      );

      await tester.tap(find.text('食事の記録'));
      expect(taps, 1);
      await tester.tap(find.byType(OutboxRowStatusLabel));
      expect(taps, 2);
      await tester.tap(find.byIcon(LucideIcons.chevronRight));
      expect(taps, 3);
    });

    testWidgets('読み上げは「{題}、送れませんでした」の 1 つのボタン', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [
        OutboxFailedRow(
          item: _failed(RecordKind.exercise, OutboxOperation.delete),
          onTap: () {},
        ),
      ]);
      expect(
        find.bySemanticsLabel('運動の記録の削除、送れませんでした'),
        findsOneWidget,
      );
      final data =
          tester.getSemantics(find.byType(FcListRow)).getSemanticsData();
      expect(data.label, '運動の記録の削除、送れませんでした');
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    for (final brightness in Brightness.values) {
      testWidgets('${brightness.name}: 文字 2.0・幅 320 でも、はみ出さずに折り返して縦に伸びる',
          (tester) async {
        await _pump(
          tester,
          [
            for (final operation in OutboxOperation.values)
              OutboxFailedRow(
                key: ValueKey(operation),
                item: _failed(RecordKind.exercise, operation),
                onTap: () {},
              ),
          ],
          brightness: brightness,
          textScale: 2.0,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);

        final colors = brightness == Brightness.dark
            ? AppColorsExtension.dark
            : AppColorsExtension.light;
        for (final operation in OutboxOperation.values) {
          final row = find.byKey(ValueKey(operation));
          final rowRect = tester.getRect(row);
          final title = tester.getRect(
            find.descendant(
              of: row,
              matching: find.text(
                outboxFailedRowTitle(_failed(RecordKind.exercise, operation)),
              ),
            ),
          );
          final label = tester.getRect(
            find.descendant(
                of: row, matching: find.byType(OutboxRowStatusLabel)),
          );
          final chevron = tester.getRect(
            find.descendant(
              of: row,
              matching: find.byIcon(LucideIcons.chevronRight),
            ),
          );
          // 題・ラベルは矢印より左で、行の中に収まる（ラベルは題の下）
          for (final rect in [title, label]) {
            expect(rect.left, greaterThanOrEqualTo(rowRect.left));
            expect(rect.right, lessThanOrEqualTo(chevron.left));
            expect(rect.bottom, lessThanOrEqualTo(rowRect.bottom));
          }
          expect(label.top, greaterThanOrEqualTo(title.bottom));
          expect(rowRect.height, greaterThan(FcRowDensity.record.minHeight));
        }
        expect(
          tester.widget<Icon>(find.byIcon(LucideIcons.alertCircle).first).color,
          colors.error,
        );
      });
    }
  });

  testWidgets('プレビュー（ライト・ダーク・文字 2.0）が例外なく組める', (tester) async {
    for (final size in const [Size(390, 844), Size(320, 640)]) {
      for (final preview in [
        previewOutboxFailedRowLight,
        previewOutboxFailedRowDark,
        previewOutboxFailedRowLargeText,
      ]) {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(preview());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');
        // 最後の行（運動の記録の削除）まで送って、すべての行を組む
        await tester.scrollUntilVisible(find.text('運動の記録の削除'), 200);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$size');
      }
    }
  });
}
