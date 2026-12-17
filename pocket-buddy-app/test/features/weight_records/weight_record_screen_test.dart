import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:pocket_buddy/core/theme/app_colors.dart';
import 'package:pocket_buddy/features/auth/providers/current_user_provider.dart';
import 'package:pocket_buddy/features/quick_record/models/record_drafts.dart';
import 'package:pocket_buddy/features/quick_record/presentation/weight_record_sheet.dart';
import 'package:pocket_buddy/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:pocket_buddy/features/quick_record/providers/record_write_service.dart';
import 'package:pocket_buddy/features/weight_records/models/weight_record_model.dart';
import 'package:pocket_buddy/features/weight_records/presentation/screens/weight_record_screen.dart';
import 'package:pocket_buddy/shared/models/period_filter.dart';
import 'package:pocket_buddy/shared/widgets/fc/fc.dart';

import '../quick_record/fakes.dart';
import '../records_overview/records_test_fixtures.dart';

/// 指標（ラベルつき）。ラベルと値で探す
Finder _stat(String label, String value) => find.byWidgetPredicate(
      (w) => w is FcStat && w.label == label && w.value == value,
    );

/// 記録のシートが使うプロバイダー（書き込みは [service] に、担当トレーナーはいる）
List<Override> _sheetOverrides(FakeRecordWriteService service) => [
      recordWriteServiceProvider.overrideWithValue(service),
      currentTrainerIdProvider.overrideWithValue('trainer-1'),
    ];

Finder get _sheet => find.byType(WeightRecordSheet);

/// シートの入力欄（見出しで探す）
Finder _sheetField(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is FcTextField && w.label == label),
      matching: find.byType(TextField),
    );

String _textOf(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).controller!.text;

/// 直接記録（manual）・メッセージ・ヘルスケアを混ぜた記録（新しい順）。
/// 日時はどれも昨日より前（いつテストを流しても今より前で、編集で日時を変えられる範囲の中）
List<WeightRecord> _mixedRecords(DateTime today) {
  WeightRecord row(
    String id,
    int ago,
    int hour,
    int minute,
    double weight,
    String source, [
    String? notes,
  ]) {
    final at = DateTime(today.year, today.month, today.day - ago, hour, minute);
    return WeightRecord(
      id: id,
      clientId: 'client-1',
      weight: weight,
      notes: notes,
      recordedAt: at,
      source: source,
      createdAt: at,
      updatedAt: at,
    );
  }

  return [
    row('weight-manual-1', 1, 7, 30, 61.1, 'manual', 'ひとこと'),
    row('weight-message-1', 2, 7, 25, 62.3, 'message'),
    row('weight-healthkit-1', 3, 7, 40, 62.2, 'healthkit'),
    row('weight-manual-2', 4, 7, 35, 62.0, 'manual'),
  ];
}

void main() {
  final today = dateOnly(DateTime.now());

  List<Override> normalOverrides({double? target = 65.0, double? initial = 61.0}) =>
      recordsOverrides(
        records: sampleWeights(today),
        goal: sampleGoal(initial: initial, target: target),
      );

  group('通常（正本の「体重」）', () {
    testWidgets('現在 / 目標 / 目標まで、開始時から・前回から が正本の並びで出る', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );

      // 期間（今週 / 今月 / 3ヶ月 / 全期間）
      for (final label in ['今週', '今月', '3ヶ月', '全期間']) {
        expect(find.text(label), findsOneWidget);
      }

      expect(_stat('現在', '62.4'), findsOneWidget);
      expect(_stat('目標', '65.0'), findsOneWidget);
      expect(_stat('目標まで', '2.6'), findsOneWidget);
      expect(_stat('開始時から', '+1.4'), findsOneWidget);
      expect(_stat('前回から', '+0.1'), findsOneWidget);

      // 大きい 3 つは 26、差の 2 つは 20
      expect(tester.widget<FcStat>(_stat('現在', '62.4')).size, FcNumSize.stat);
      expect(
        tester.widget<FcStat>(_stat('開始時から', '+1.4')).size,
        FcNumSize.compact,
      );
    });

    testWidgets('期間の平均・最高・最低・変動幅と、計算に使った件数', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      for (final label in ['平均', '最高', '最低', '変動幅']) {
        expect(find.text(label), findsOneWidget);
      }
      // 62.4 / 62.3 / 62.2 / 62.1 / 61.7 / 61.8 / 61.6 → 平均 62.01、最高 62.4、最低 61.6、変動幅 0.8
      expect(find.textContaining('62.0'), findsOneWidget);
      expect(find.textContaining('0.8'), findsOneWidget);
      expect(find.text('今週の記録 7件から計算'), findsOneWidget);
    });

    testWidgets('達成率（％）・進捗バー・増減の矢印と色分けは出さない', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      expect(find.textContaining('達成率'), findsNothing);
      expect(find.textContaining('%'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byIcon(LucideIcons.arrowUp), findsNothing);
      expect(find.byIcon(LucideIcons.arrowDown), findsNothing);
      // 旧デザインの「前回比」「開始時比」の色つきの箱もない
      expect(find.text('前回比'), findsNothing);
      expect(find.text('開始時比'), findsNothing);
      expect(find.text('期間統計'), findsNothing);
    });

    testWidgets('増減の符号で色を変えない（+1.4 も -0.8 も同じ textPrimary）', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(initial: 63.2),
      );
      // 63.2 → 62.4 は -0.8
      expect(_stat('開始時から', '-0.8'), findsOneWidget);
      final colors = AppColorsExtension.light;
      for (final value in ['-0.8', '+0.1']) {
        final text = tester.widget<Text>(
          find.descendant(
            of: find.byWidgetPredicate(
              (w) => w is FcStat && w.value == value,
            ),
            matching: find.byType(Text),
          ).at(1),
        );
        final style = text.textSpan?.style ?? text.style;
        expect(style?.color ?? colors.textPrimary, colors.textPrimary);
      }
    });

    testWidgets('体重の推移のカードにグラフ（高さ 170）。目標があれば破線の目標線', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      expect(find.text('体重の推移'), findsOneWidget);
      final chart = tester.widget<FcLineChart>(find.byType(FcLineChart));
      expect(chart.height, 170);
      expect(chart.goal, 65.0);
      expect(chart.goalLabel, '目標 65.0 kg');
      expect(chart.data.length, 7);
      // 古い順（最後が最新の 62.4）
      expect(chart.data.first.value, 61.6);
      expect(chart.data.last.value, 62.4);
      expect(chart.data.where((p) => p.label != null).length, 4);
    });

    testWidgets('最近の記録は 日時 ＋ 出どころ ＋ 値。最大 10 件', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
        size: const Size(390, 2400),
      );
      expect(find.text('最近の記録'), findsOneWidget);
      expect(find.text('${expectedJpDate(today)}7:30'), findsOneWidget);
      expect(find.text('62.4 kg'), findsOneWidget);
      expect(find.text('メッセージから'), findsNWidgets(6));
      expect(find.text('ヘルスケアから'), findsOneWidget);
      expect(find.byType(FcListRow), findsNWidgets(7));
    });

    testWidgets('メモのある記録は、出どころの後ろにメモも出す（現行の機能を残す）', (tester) async {
      final base = sampleWeights(today);
      final withNote = [
        base.first.copyWith(notes: '朝食前に測定'),
        ...base.skip(1),
      ];
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(records: withNote, goal: sampleGoal()),
        size: const Size(390, 2400),
      );
      expect(find.text('メッセージから · 朝食前に測定'), findsOneWidget);
    });

    testWidgets('11 件以上あっても一覧は 10 件まで', (tester) async {
      final many = [
        for (var i = 0; i < 14; i++)
          WeightRecord(
            id: 'w$i',
            clientId: 'c',
            weight: 62.0 + i / 10,
            recordedAt: DateTime(today.year, today.month, today.day - i, 7, 0),
            source: 'message',
            createdAt: today,
            updatedAt: today,
          ),
      ];
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(records: many, goal: sampleGoal()),
        size: const Size(390, 3200),
      );
      expect(find.byType(FcListRow), findsNWidgets(10));
    });
  });

  group('期間の切り替え', () {
    testWidgets('全期間（現行の選択肢）を選べて、期間の言葉が変わる', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      await tester.tap(find.text('全期間'));
      await tester.pumpAndSettle();
      expect(find.text('全期間の記録 7件から計算'), findsOneWidget);

      await tester.tap(find.text('今月'));
      await tester.pumpAndSettle();
      expect(find.text('${today.month}月の記録 7件から計算'), findsOneWidget);

      await tester.tap(find.text('3ヶ月'));
      await tester.pumpAndSettle();
      expect(find.text('直近3ヶ月の記録 7件から計算'), findsOneWidget);
    });

    testWidgets('期間ごとの記録で集計し直す（現在・目標は期間に関係なく最新と目標のまま）', (tester) async {
      final week = sampleWeights(today).take(2).toList();
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          recordsFor: (p) => p == PeriodFilter.week ? week : sampleWeights(today),
          latest: () async => sampleWeights(today).first,
          goal: sampleGoal(),
        ),
      );
      expect(find.text('今週の記録 2件から計算'), findsOneWidget);
      expect(find.byType(FcListRow), findsNWidgets(2));
      expect(_stat('現在', '62.4'), findsOneWidget);

      await tester.tap(find.text('今月'));
      await tester.pumpAndSettle();
      expect(find.text('${today.month}月の記録 7件から計算'), findsOneWidget);
      expect(_stat('現在', '62.4'), findsOneWidget);
    });
  });

  group('目標まで（減量・増量・未設定）', () {
    testWidgets('目標が未設定なら「未設定」と「—」。0.0 を出さない', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(target: null),
      );
      expect(_stat('目標', '未設定'), findsOneWidget);
      expect(_stat('目標まで', '—'), findsOneWidget);
      expect(find.textContaining('目標'), findsWidgets);
      expect(
        tester.widget<FcLineChart>(find.byType(FcLineChart)).goal,
        isNull,
      );
    });

    testWidgets('減量の目標に届いたら、静かに「目標に届きました」（演出・色なし）', (tester) async {
      final records = sampleWeights(today);
      // 開始 70.0 → 現在 62.4、目標 64.0（減量・届いて 1.6 kg 下回っている）
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          records: records,
          goal: sampleGoal(initial: 70.0, target: 64.0),
        ),
      );
      expect(_stat('目標との差', '1.6'), findsOneWidget);
      expect(find.text('目標に届きました'), findsOneWidget);
    });

    testWidgets('増量の目標が途中なら「目標まで」', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(initial: 61.0, target: 65.0),
      );
      expect(_stat('目標まで', '2.6'), findsOneWidget);
      expect(find.text('目標に届きました'), findsNothing);
    });

    testWidgets('開始時の体重が無ければ期間内の最古の記録から数える（現行どおり）', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(initial: null),
      );
      // 最古の記録 61.6 → 62.4 は +0.8
      expect(_stat('開始時から', '+0.8'), findsOneWidget);
    });
  });

  group('記録が少ない・無い', () {
    testWidgets('記録が 1 件だけなら「前回から」は —（0 にしない）', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          records: [sampleWeights(today).first],
          goal: sampleGoal(),
        ),
      );
      expect(_stat('前回から', '—'), findsOneWidget);
      expect(find.text('今週の記録 1件から計算'), findsOneWidget);
    });

    testWidgets('この期間に記録が無いだけなら、最新の値は出し、平均などは —', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          recordsFor: (_) => const [],
          latest: () async => sampleWeights(today).first,
          goal: sampleGoal(),
        ),
      );
      expect(_stat('現在', '62.4'), findsOneWidget);
      expect(_stat('開始時から', '+1.4'), findsOneWidget);
      expect(_stat('前回から', '—'), findsOneWidget);
      expect(find.text('この期間の記録はありません'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(5));
      expect(find.text('この期間の体重の記録はありません。'), findsOneWidget);
      expect(find.byType(FcLineChart), findsNothing);
      expect(find.text('最近の記録'), findsNothing);
    });

    testWidgets('1 件も無ければ「まだ記録がありません」。期間の切り替えは残る', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(goal: sampleGoal()),
      );
      expect(find.text('まだ記録がありません'), findsOneWidget);
      expect(find.byType(FcStateMessage), findsOneWidget);
      expect(find.byType(FcStat), findsNothing);
      expect(find.text('今週'), findsOneWidget);
    });

    group('記録なしの「記録する」', () {
      testWidgets('説明は「体重を記録すると、ここに推移が表示されます。」。「記録する」で作成のシートが開く',
          (tester) async {
        await pumpRecordsPage(
          tester,
          const WeightRecordScreen(),
          overrides: [
            ...recordsOverrides(goal: sampleGoal()),
            ..._sheetOverrides(FakeRecordWriteService()),
          ],
        );

        expect(find.text('まだ記録がありません'), findsOneWidget);
        expect(find.text('体重を記録すると、ここに推移が表示されます。'), findsOneWidget);
        // メッセージへの入口とタグの書き方の案内は無くした
        expect(find.text('メッセージから記録する'), findsNothing);
        expect(find.byIcon(LucideIcons.messageCircle), findsNothing);
        expect(find.textContaining('#体重'), findsNothing);
        // 右下の「体重を記録」も出ている
        expect(find.byType(RecordEntryButton), findsOneWidget);

        final action = find.descendant(
          of: find.byType(FcStateMessage),
          matching: find.text('記録する'),
        );
        expect(action, findsOneWidget);
        await tester.tap(action);
        await tester.pumpAndSettle();

        expect(_sheet, findsOneWidget);
        expect(tester.widget<WeightRecordSheet>(_sheet).editing, isNull);
      });

      for (final (name, overrides) in <(String, List<Override> Function())>[
        ('記録がある', () => normalOverrides()),
        (
          'この期間だけ記録が無い',
          () => recordsOverrides(
                recordsFor: (_) => const [],
                latest: () async => sampleWeights(today).first,
                goal: sampleGoal(),
              ),
        ),
      ]) {
        testWidgets('$nameときは「記録する」を出さない', (tester) async {
          await pumpRecordsPage(
            tester,
            const WeightRecordScreen(),
            overrides: overrides(),
          );
          expect(find.text('まだ記録がありません'), findsNothing);
          expect(find.text('記録する'), findsNothing);
          expect(find.text('メッセージから記録する'), findsNothing);
        });
      }
    });

    testWidgets('読込中は配置を保つスケルトン（0.0 kg を出さない）', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          latest: () => Completer<WeightRecord?>().future,
          goal: sampleGoal(),
        ),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.bySemanticsLabel('読み込み中'), findsOneWidget);
      expect(find.byType(FcSkeleton), findsWidgets);
      expect(find.byType(FcStat), findsNothing);
      expect(find.textContaining('0.0'), findsNothing);
      handle.dispose();
    });

    testWidgets('読み込みに失敗したら再試行を出し、押すと読み直す', (tester) async {
      var calls = 0;
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          latest: () async {
            calls++;
            throw Exception('boom');
          },
          records: sampleWeights(today),
          goal: sampleGoal(),
        ),
      );
      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
      final before = calls;
      await tester.tap(find.text('再試行'));
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
    });
  });

  group('読み込みの失敗はカードごと（失敗したカードだけエラーと再試行）', () {
    testWidgets('目標が読めないときは、上のカードだけエラー。推移と最近の記録は出し続ける（目標線なし）', (tester) async {
      var calls = 0;
      var fail = true;
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          records: sampleWeights(today),
          goalLoader: () async {
            calls++;
            if (fail) throw Exception('goal failed');
            return sampleGoal();
          },
        ),
        size: const Size(390, 2400),
      );

      // 上のカードだけが失敗
      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.textContaining('現在の体重と目標を読み込めませんでした'), findsOneWidget);
      expect(find.textContaining('goal failed'), findsNothing);
      expect(find.byType(FcStat), findsNothing);
      // ほかは出ている
      expect(find.text('体重の推移'), findsOneWidget);
      expect(tester.widget<FcLineChart>(find.byType(FcLineChart)).goal, isNull);
      expect(find.text('最近の記録'), findsOneWidget);
      expect(find.byType(FcListRow), findsNWidgets(7));

      final before = calls;
      fail = false;
      await tester.tap(find.text('再試行'));
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
      expect(find.text('読み込めませんでした'), findsNothing);
      expect(_stat('目標', '65.0'), findsOneWidget);
      expect(tester.widget<FcLineChart>(find.byType(FcLineChart)).goal, 65.0);
    });

    testWidgets('最新の体重が読めないときも、上のカードだけエラー。推移と最近の記録は出し続ける', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          records: sampleWeights(today),
          latest: () async => throw Exception('latest failed'),
          goal: sampleGoal(),
        ),
        size: const Size(390, 2400),
      );
      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.byType(FcStat), findsNothing);
      expect(find.byType(FcLineChart), findsOneWidget);
      expect(find.byType(FcListRow), findsNWidgets(7));
    });

    testWidgets('期間の記録だけ読めないときは、推移のカードだけエラー。上のカードは読めた値を出す', (tester) async {
      var calls = 0;
      var fail = true;
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          recordsLoader: (_) async {
            calls++;
            if (fail) throw Exception('records failed');
            return sampleWeights(today);
          },
          latest: () async => sampleWeights(today).first,
          goal: sampleGoal(),
        ),
        size: const Size(390, 2400),
      );

      // 推移のカードがエラー（最近の記録も出さない）
      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.textContaining('体重の推移と最近の記録を読み込めませんでした'), findsOneWidget);
      expect(find.byType(FcLineChart), findsNothing);
      expect(find.text('最近の記録'), findsNothing);

      // 上のカード: 最新・目標・目標まで・開始時からは出す。期間の集計は「—」。0 は出さない
      expect(_stat('現在', '62.4'), findsOneWidget);
      expect(_stat('目標', '65.0'), findsOneWidget);
      expect(_stat('目標まで', '2.6'), findsOneWidget);
      expect(_stat('開始時から', '+1.4'), findsOneWidget);
      expect(_stat('前回から', '—'), findsOneWidget);
      expect(find.text('この期間の記録を読み込めませんでした'), findsOneWidget);
      expect(find.text('この期間の記録はありません'), findsNothing);
      expect(find.textContaining('件から計算'), findsNothing);

      final before = calls;
      fail = false;
      await tester.tap(find.text('再試行'));
      await tester.pumpAndSettle();
      expect(calls, greaterThan(before));
      expect(find.text('読み込めませんでした'), findsNothing);
      expect(find.byType(FcLineChart), findsOneWidget);
      expect(_stat('前回から', '+0.1'), findsOneWidget);
      expect(find.text('今週の記録 7件から計算'), findsOneWidget);
    });

    testWidgets('両方失敗したときは、それぞれの「再試行」が自分のカードだけを読み直す', (tester) async {
      var recordCalls = 0;
      var latestCalls = 0;
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          recordsLoader: (_) async {
            recordCalls++;
            throw Exception('records failed');
          },
          latest: () async {
            latestCalls++;
            throw Exception('latest failed');
          },
          goal: sampleGoal(),
        ),
      );
      expect(find.text('読み込めませんでした'), findsNWidgets(2));
      expect(find.text('再試行'), findsNWidgets(2));
      final recordsBefore = recordCalls;
      final latestBefore = latestCalls;

      // 上のカード（最新の体重・目標）の再試行
      await tester.tap(find.text('再試行').first);
      await tester.pumpAndSettle();
      expect(latestCalls, greaterThan(latestBefore));
      expect(recordCalls, recordsBefore);

      // 推移のカードの再試行
      final latestAfter = latestCalls;
      await tester.tap(find.text('再試行').last);
      await tester.pumpAndSettle();
      expect(recordCalls, greaterThan(recordsBefore));
      expect(latestCalls, latestAfter);
    });

    testWidgets('期間の記録だけ読込中のあいだは、上のカードも推移も配置を保つスケルトン', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: recordsOverrides(
          recordsLoader: (_) => Completer<List<WeightRecord>>().future,
          latest: () async => sampleWeights(today).first,
          goal: sampleGoal(),
        ),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.bySemanticsLabel('読み込み中'), findsNWidgets(2));
      expect(find.byType(FcStat), findsNothing);
      expect(find.byType(FcLineChart), findsNothing);
      expect(find.text('最近の記録'), findsNothing);
      handle.dispose();
    });
  });

  group('ダーク・文字拡大・タッチ領域', () {
    testWidgets('ダークでも例外なく描画される', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
        brightness: Brightness.dark,
        size: const Size(390, 2400),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(FcStat), findsNWidgets(5));
    });

    testWidgets('文字 1.35 倍で横にはみ出さず、指標が積み直される', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
        textScale: 1.35,
      );
      expect(tester.takeException(), isNull);

      // 通常は 3 つが 1 行に並ぶが、拡大すると 1 行に 2 つまで
      final current = tester.getTopLeft(_stat('現在', '62.4'));
      final goal = tester.getTopLeft(_stat('目標', '65.0'));
      final remaining = tester.getTopLeft(_stat('目標まで', '2.6'));
      expect(goal.dy, current.dy);
      expect(remaining.dy, greaterThan(current.dy));

      // 最後まで届く
      await tester.dragUntilVisible(
        find.text('最近の記録'),
        find.byType(ListView),
        const Offset(0, -300),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('通常の文字では 3 つの指標が 1 行に並ぶ', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      final y = tester.getTopLeft(_stat('現在', '62.4')).dy;
      expect(tester.getTopLeft(_stat('目標', '65.0')).dy, y);
      expect(tester.getTopLeft(_stat('目標まで', '2.6')).dy, y);
      // 4 つの小さな指標も 1 行
      final avg = tester.getTopLeft(find.text('平均')).dy;
      expect(tester.getTopLeft(find.text('変動幅')).dy, avg);
    });

    testWidgets('期間セグメント（4 択）のタッチ領域は 44 以上', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      for (final label in ['今週', '今月', '3ヶ月', '全期間']) {
        final size = tester.getSize(
          find.ancestor(of: find.text(label), matching: find.byType(FcPressable)),
        );
        expect(size.height, greaterThanOrEqualTo(44), reason: label);
        expect(size.width, greaterThanOrEqualTo(44), reason: label);
      }
    });

    testWidgets('左右の余白は 20。カードの幅は 350', (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: normalOverrides(),
      );
      final card = find.byType(FcCard).first;
      expect(tester.getTopLeft(card).dx, 20);
      expect(tester.getSize(card).width, 350);
    });
  });

  group('「体重を記録」（入口）', () {
    testWidgets('右下に浮かぶピルの「＋ 体重を記録」（ナビの上・一覧の外）。押すと作成のシートが開く',
        (tester) async {
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: [
          ...normalOverrides(),
          ..._sheetOverrides(FakeRecordWriteService()),
        ],
      );

      final entry = find.byType(RecordEntryButton);
      expect(entry, findsOneWidget);
      expect(tester.widget<RecordEntryButton>(entry).kind, RecordKind.weight);
      expect(
        find.descendant(of: entry, matching: find.text('体重を記録')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: entry, matching: find.byIcon(LucideIcons.plus)),
        findsOneWidget,
      );
      // 一覧の中ではなく、上に重ねる（スクロールしても流れない）
      expect(
        find.descendant(of: find.byType(ListView), matching: entry),
        findsNothing,
      );
      // 右は画面の余白 20。下はナビのカプセルの上端（下から 121 − 28 − 14 = 79）の 16 上
      final rect = tester.getRect(entry);
      expect(rect.right, 390 - 20);
      expect(rect.bottom, 844 - 79 - 16);
      expect(rect.height, 52);

      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(_sheet, findsOneWidget);
      expect(tester.widget<WeightRecordSheet>(_sheet).editing, isNull);
      expect(find.text('記録する'), findsOneWidget);
    });

    testWidgets('シートで記録すると、閉じてタブに「記録しました」', (tester) async {
      final service = FakeRecordWriteService();
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: [...normalOverrides(), ..._sheetOverrides(service)],
      );

      await tester.tap(find.byType(RecordEntryButton));
      await tester.pumpAndSettle();
      await tester.enterText(_sheetField('体重'), '62.6');
      await tester.tap(find.text('記録する'));
      await tester.pumpAndSettle();

      final call = service.createWeightCalls.single;
      expect(call.draft, WeightDraft(weightKg: 62.6));
      expect(call.recordedAt, isNull);
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });
  });

  group('最近の記録（直接記録した行だけ編集できる）', () {
    DateTime daysAgo(int n) => DateTime(today.year, today.month, today.day - n);

    /// 行の日時の文字（`12月5日（金）7:30`）
    String rowTitle(int ago, String time) =>
        '${expectedJpDate(daysAgo(ago))}$time';

    FcListRow rowOf(WidgetTester tester, String title) =>
        tester.widget<FcListRow>(
          find.ancestor(of: find.text(title), matching: find.byType(FcListRow)),
        );

    Future<FakeRecordWriteService> pumpMixed(
      WidgetTester tester, {
      List<WeightRecord>? records,
    }) async {
      final service = FakeRecordWriteService();
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: [
          ...recordsOverrides(
            records: records ?? _mixedRecords(today),
            goal: sampleGoal(),
          ),
          ..._sheetOverrides(service),
        ],
        size: const Size(390, 2400),
      );
      return service;
    }

    testWidgets('直接記録した行だけ押せて矢印が出る。メッセージ・ヘルスケアの行は押せず、出どころを小さく出す',
        (tester) async {
      await pumpMixed(tester);

      // 直接記録（ひとことあり）: 押せる。補足はひとことだけ（「手入力」は出さない）
      final manual = rowOf(tester, rowTitle(1, '7:30'));
      expect(manual.onTap, isNotNull);
      expect(manual.caption, 'ひとこと');
      // 直接記録（ひとことなし）: 押せる。補足なし
      final manualPlain = rowOf(tester, rowTitle(4, '7:35'));
      expect(manualPlain.onTap, isNotNull);
      expect(manualPlain.caption, isNull);
      // メッセージ・ヘルスケア: 押せない。出どころを小さく
      final message = rowOf(tester, rowTitle(2, '7:25'));
      expect(message.onTap, isNull);
      expect(message.caption, 'メッセージから');
      final healthkit = rowOf(tester, rowTitle(3, '7:40'));
      expect(healthkit.onTap, isNull);
      expect(healthkit.caption, 'ヘルスケアから');

      expect(find.textContaining('手入力'), findsNothing);
      // 矢印は押せる 2 行だけ
      expect(
        find.descendant(
          of: find.byType(FcRowsCard),
          matching: find.byIcon(LucideIcons.chevronRight),
        ),
        findsNWidgets(2),
      );
      // 押せる行のタッチ領域は 44 以上
      final size = tester.getSize(
        find.ancestor(
          of: find.text(rowTitle(1, '7:30')),
          matching: find.byType(FcPressable),
        ),
      );
      expect(size.height, greaterThanOrEqualTo(44));
    });

    testWidgets('押せる行の読み上げは「日時、体重、ひとこと。編集する」のボタン。押せない行は「編集する」を読まない',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMixed(tester);

      final label = '${rowTitle(1, '7:30')}、61.1 kg、ひとこと。編集する';
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      expect(
        find.bySemanticsLabel('${rowTitle(4, '7:35')}、62.0 kg。編集する'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('編集する')), findsNWidgets(2));
      // メッセージの行は日時と出どころをまとめて読む（押せない）
      expect(
        find.bySemanticsLabel(
          RegExp(
            '^${RegExp.escape(rowTitle(2, '7:25'))}.*メッセージから',
            dotAll: true,
          ),
        ),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('直接記録した行を押すと「体重の記録を編集」が開き、元の値が入っている。保存で閉じて「保存しました」',
        (tester) async {
      final records = _mixedRecords(today);
      final service = await pumpMixed(tester, records: records);

      await tester.tap(find.text(rowTitle(1, '7:30')));
      await tester.pumpAndSettle();

      expect(find.text('体重の記録を編集'), findsOneWidget);
      expect(
          tester.widget<WeightRecordSheet>(_sheet).editing, same(records[0]));
      expect(_textOf(tester, _sheetField('体重')), '61.1');
      expect(_textOf(tester, _sheetField('ひとこと')), 'ひとこと');
      expect(find.text('この記録を削除'), findsOneWidget);

      await tester.enterText(_sheetField('体重'), '61.3');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final call = service.updateWeightCalls.single;
      expect(call.original, same(records[0]));
      expect(call.draft, WeightDraft(weightKg: 61.3, note: 'ひとこと'));
      expect(call.recordedAt, isNull);
      expect(_sheet, findsNothing);
      expect(find.text('保存しました'), findsOneWidget);
    });

    testWidgets('編集のシートから削除すると、閉じて「削除しました」', (tester) async {
      final records = _mixedRecords(today);
      final service = await pumpMixed(tester, records: records);

      await tester.tap(find.text(rowTitle(4, '7:35')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      final call = service.deleteCalls.single;
      expect(call.kind, RecordKind.weight);
      expect(call.id, records[3].id);
      expect(_sheet, findsNothing);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('メッセージ・ヘルスケアの行を押しても、何も開かない', (tester) async {
      final service = await pumpMixed(tester);

      await tester.tap(find.text(rowTitle(2, '7:25')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rowTitle(3, '7:40')));
      await tester.pumpAndSettle();

      expect(_sheet, findsNothing);
      expect(service.log, isEmpty);
    });

    for (final brightness in Brightness.values) {
      testWidgets('文字 2.0・幅 320（${brightness.name}）: 入口と押せる行があふれず、押すと編集のシートが開く',
          (tester) async {
        await pumpRecordsPage(
          tester,
          const WeightRecordScreen(),
          overrides: [
            ...recordsOverrides(
                records: _mixedRecords(today), goal: sampleGoal()),
            ..._sheetOverrides(FakeRecordWriteService()),
          ],
          brightness: brightness,
          textScale: 2.0,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);

        // 幅 360 未満は右 16。文言は 1 行のまま画面に収まり、ナビには重ならない
        final entry = tester.getRect(find.byType(RecordEntryButton));
        expect(entry.right, 320 - 16);
        expect(entry.left, greaterThanOrEqualTo(16));
        expect(entry.height, 52);
        expect(entry.bottom, lessThanOrEqualTo(640 - 79 - 16));

        await tester.dragUntilVisible(
          find.text(rowTitle(1, '7:30')),
          find.byType(ListView),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.text(rowTitle(1, '7:30')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('体重の記録を編集'), findsOneWidget);
      });
    }
  });
}
