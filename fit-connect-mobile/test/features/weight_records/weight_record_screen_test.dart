import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_status_notice.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/weight_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/features/weight_records/presentation/screens/weight_record_screen.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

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

// ============================================
// 送信キュー（フェーズ10.4 Task 11）の偽物
// ============================================

const _outboxUid = 'user-1';

/// 送信キューの偽物（決まった状態を返す。[replace] で差し替える。discard は記録して項目を外す。
/// ファイル・Supabase に出ない）
class _FakeOutboxQueue extends OutboxQueue {
  _FakeOutboxQueue(this._initial);

  final OutboxSnapshot _initial;

  /// discard に渡された項目の id（呼ばれた順）
  final discarded = <String>[];

  @override
  OutboxSnapshot build() => _initial;

  void replace(OutboxSnapshot snapshot) => state = snapshot;

  @override
  Future<void> discard(String itemId) async {
    discarded.add(itemId);
    state = state.copyWith(items: [
      for (final item in state.items)
        if (item.id != itemId) item,
    ]);
  }
}

/// 送る係の偽物（sendNow を数えるだけ。送らない）
class _FakeOutboxSender extends OutboxSender {
  _FakeOutboxSender(super.ref);

  int sendNowCalls = 0;

  @override
  Future<void> sendNow() async {
    sendNowCalls++;
  }
}

/// 送信キューの項目（既定は体重の作成・待ち。記録の id は既定で `record-<id>`）。
/// 日時 [recordedAt] は端末の時刻で渡す（項目は UTC で持ち、行には端末の時刻で出る）。
/// 送れなかった項目の理由は、既定で「この内容では送れませんでした。」（rejected）
OutboxItem _outboxItem(
  String id, {
  OutboxOperation operation = OutboxOperation.create,
  String? recordId,
  RecordKind kind = RecordKind.weight,
  Map<String, Object?> values = const {},
  DateTime? recordedAt,
  OutboxState state = OutboxState.pending,
  String reason = OutboxFailureReason.rejected,
}) {
  final pressedAt = DateTime.now();
  return OutboxItem(
    id: id,
    uid: _outboxUid,
    clientId: 'client-1',
    kind: kind,
    operation: operation,
    recordId: recordId ?? 'record-$id',
    values: values,
    recordedAt: recordedAt,
    pressedAt: pressedAt,
    state: state,
    attempts: state == OutboxState.pending ? 0 : 1,
    lastReason: state == OutboxState.failed ? reason : null,
    queuedAt: pressedAt,
  );
}

OutboxSnapshot _outboxOf(List<OutboxItem> items) => OutboxSnapshot(
      uid: _outboxUid,
      items: items,
      photoDirectory: '/outbox/$_outboxUid/photos',
      loaded: true,
    );

typedef _OutboxHarness = ({
  FakeRecordWriteService service,
  _FakeOutboxQueue queue,
  _FakeOutboxSender sender,
});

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
        // 上の「体重を記録」も出ている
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
    testWidgets('期間の切り替えの上に、横幅いっぱいの「体重を記録」。押すと作成のシートが開く', (tester) async {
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
      final rect = tester.getRect(entry);
      expect(rect.bottom, lessThan(tester.getRect(find.text('今週')).top));
      expect(rect.left, 20);
      expect(rect.width, 350);
      expect(rect.height, greaterThanOrEqualTo(44));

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

        // 幅 360 未満は左右 16
        final entry = tester.getRect(find.byType(RecordEntryButton));
        expect(entry.left, 16);
        expect(entry.width, 320 - 32);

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

  group('送信キュー（件数の知らせ・送信待ちの行・ラベル・送れなかった行）', () {
    /// [ago] 日前の [hour]:[minute]（端末の時刻）
    DateTime at(int ago, int hour, int minute) =>
        DateTime(today.year, today.month, today.day - ago, hour, minute);

    /// 行の日時の文字（`12月5日（金）7:30`）
    String rowTitle(int ago, String time) =>
        '${expectedJpDate(DateTime(today.year, today.month, today.day - ago))}$time';

    /// 最近の記録の、送信待ちの作成の行・届いている行の key（上から順。記録の id）
    List<String> rowIds(WidgetTester tester) => [
          for (final row
              in tester.widgetList<FcListRow>(find.byType(FcListRow)))
            if (row.key case ValueKey<String>(:final value)) value,
        ];

    /// 記録の id [id] の行のラベル（無ければ null）
    OutboxRowLabel? labelOf(WidgetTester tester, String id) {
      final status = tester.widget<FcListRow>(find.byKey(ValueKey(id))).status;
      return status is OutboxRowStatusLabel ? status.label : null;
    }

    /// 体重のタブを置く。送信キューは [items] を返す偽物、送る係も偽物（ファイル・Supabase に出ない）。
    /// 記録は既定で [_mixedRecords]（[records] で差し替える）。[period] を渡すと、その期間を選ぶ
    Future<_OutboxHarness> pumpOutbox(
      WidgetTester tester, {
      required List<OutboxItem> items,
      List<Override>? records,
      String? period,
      Size size = const Size(390, 2400),
      double textScale = 1.0,
      Brightness brightness = Brightness.light,
    }) async {
      final service = FakeRecordWriteService();
      await pumpRecordsPage(
        tester,
        const WeightRecordScreen(),
        overrides: [
          ...(records ??
              recordsOverrides(
                records: _mixedRecords(today),
                goal: sampleGoal(),
              )),
          ..._sheetOverrides(service),
          outboxQueueProvider
              .overrideWith(() => _FakeOutboxQueue(_outboxOf(items))),
          outboxSenderProvider.overrideWith((ref) => _FakeOutboxSender(ref)),
        ],
        size: size,
        textScale: textScale,
        brightness: brightness,
      );
      if (period != null) {
        await tester.tap(find.text(period));
        await tester.pumpAndSettle();
      }
      final container = ProviderScope.containerOf(
        tester.element(find.byType(WeightRecordScreen)),
      );
      return (
        service: service,
        queue: container.read(outboxQueueProvider.notifier) as _FakeOutboxQueue,
        sender: container.read(outboxSenderProvider) as _FakeOutboxSender,
      );
    }

    /// 送信待ちの作成・変更・削除、送れなかった作成、元の行が無い送れなかった変更（4 つのラベルがそろう）
    List<OutboxItem> allLabels() => [
          _outboxItem('new',
              values: const {'weight': 61.4}, recordedAt: at(1, 9, 0)),
          _outboxItem('edit',
              operation: OutboxOperation.update,
              recordId: 'weight-manual-1',
              values: const {'weight': 61.3}),
          _outboxItem('remove',
              operation: OutboxOperation.delete, recordId: 'weight-manual-2'),
          _outboxItem('failed',
              values: const {'weight': 61.9},
              recordedAt: at(2, 8, 0),
              state: OutboxState.failed),
          _outboxItem('missing',
              operation: OutboxOperation.update,
              recordId: 'deleted-elsewhere',
              values: const {'weight': 61.0},
              state: OutboxState.failed),
        ];

    group('件数の知らせ', () {
      testWidgets('体重の送信待ち・送れなかったものがあれば「体重を記録」のすぐ上に出す（ほかの種類は数えない）',
          (tester) async {
        await pumpOutbox(tester, items: [
          _outboxItem('new',
              values: const {'weight': 61.4}, recordedAt: at(0, 0, 5)),
          _outboxItem('edit',
              operation: OutboxOperation.update,
              recordId: 'weight-manual-2',
              values: const {'weight': 62.1},
              state: OutboxState.failed),
          _outboxItem('meal',
              kind: RecordKind.meal,
              values: const {'meal_type': 'lunch'},
              recordedAt: at(0, 0, 5)),
          _outboxItem('exercise',
              kind: RecordKind.exercise,
              values: const {'exercise_type': 'walking'},
              recordedAt: at(0, 0, 5),
              state: OutboxState.failed),
        ]);

        expect(find.text('送信待ち 1 件'), findsOneWidget);
        expect(find.text('今すぐ送る'), findsOneWidget);
        expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);

        // 送れなかった知らせ → 送信待ちの知らせ →（間 12）→「体重を記録」
        final notices = find.byType(FcInlineNotice);
        expect(notices, findsNWidgets(2));
        final entry = tester.getRect(find.byType(RecordEntryButton));
        final pending = tester.getRect(notices.last);
        expect(tester.getRect(notices.first).bottom, lessThan(pending.top));
        expect(pending.bottom + AppSpacing.md, moreOrLessEquals(entry.top));
      });

      testWidgets('体重の項目が無ければ出さない（高さ 0。「体重を記録」は今の位置のまま、行にも重ねない）',
          (tester) async {
        await pumpOutbox(tester, items: [
          _outboxItem('meal',
              kind: RecordKind.meal,
              values: const {'meal_type': 'lunch'},
              recordedAt: at(0, 0, 5)),
          _outboxItem('exercise',
              kind: RecordKind.exercise,
              values: const {'exercise_type': 'walking'},
              recordedAt: at(0, 0, 5),
              state: OutboxState.failed),
        ]);

        expect(find.byType(FcInlineNotice), findsNothing);
        // 高さ 0 の部品は、一覧の中では画面の外（offstage）として扱われる
        final notice = tester.getRect(
          find.byType(OutboxStatusNotice, skipOffstage: false),
        );
        expect(notice.height, 0);
        expect(tester.getRect(find.byType(RecordEntryButton)).top, notice.top);
        expect(find.byType(FcListRow), findsNWidgets(4));
        expect(find.byType(OutboxRowStatusLabel), findsNothing);
      });
    });

    group('送信待ちの行の並び', () {
      /// 今日から 1 日ずつさかのぼる 7:00 のメッセージの記録 [count] 件（新しい順。id は `w0`・`w1`…）
      List<WeightRecord> dailyRecords(int count) => [
            for (var i = 0; i < count; i++)
              WeightRecord(
                id: 'w$i',
                clientId: 'client-1',
                weight: 62.0 + i / 10,
                recordedAt: at(i, 7, 0),
                source: 'message',
                createdAt: today,
                updatedAt: today,
              ),
          ];

      testWidgets('送信待ちの作成の行は、届いている行と日時の新しい順に混ぜる（同じ日時は送信待ちの行を先に）',
          (tester) async {
        await pumpOutbox(tester, period: '全期間', items: [
          _outboxItem('tie',
              values: const {'weight': 61.5}, recordedAt: at(3, 7, 40)),
          _outboxItem('newest',
              values: const {'weight': 61.0}, recordedAt: at(1, 9, 0)),
          _outboxItem('middle',
              values: const {'weight': 61.2}, recordedAt: at(2, 8, 0)),
        ]);

        expect(rowIds(tester), [
          'record-newest',
          'weight-manual-1',
          'record-middle',
          'weight-message-1',
          'record-tie',
          'weight-healthkit-1',
          'weight-manual-2',
        ]);
        expect(find.text(rowTitle(1, '9:00')), findsOneWidget);
        expect(find.text('61.0 kg'), findsOneWidget);
      });

      testWidgets('期間の外の送信待ちの作成は出さない（一覧の provider と同じ範囲）。全期間にすると出る',
          (tester) async {
        await pumpOutbox(tester, items: [
          // 8 日前は、今週（月曜から）の外
          _outboxItem('old',
              values: const {'weight': 61.0}, recordedAt: at(8, 7, 0)),
          _outboxItem('today',
              values: const {'weight': 61.4}, recordedAt: at(0, 0, 5)),
        ]);

        expect(find.byKey(const ValueKey('record-today')), findsOneWidget);
        expect(find.byKey(const ValueKey('record-old')), findsNothing);
        // 件数の知らせは期間によらず数える
        expect(find.text('送信待ち 2 件'), findsOneWidget);

        await tester.tap(find.text('全期間'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('record-old')), findsOneWidget);
        expect(find.byKey(const ValueKey('record-today')), findsOneWidget);
      });

      testWidgets('送れなかった作成は、期間の外でも日時の順に出す（直す・消す行を残す）。期間の外の送信待ちの作成は出さない',
          (tester) async {
        await pumpOutbox(tester, items: [
          // 8 日前は、今週（月曜から）の外
          _outboxItem('failedOld',
              values: const {'weight': 61.0},
              recordedAt: at(8, 7, 0),
              state: OutboxState.failed),
          _outboxItem('pendingOld',
              values: const {'weight': 61.2}, recordedAt: at(8, 8, 0)),
        ]);

        expect(rowIds(tester), [
          'weight-manual-1',
          'weight-message-1',
          'weight-healthkit-1',
          'weight-manual-2',
          'record-failedOld',
        ]);
        expect(labelOf(tester, 'record-failedOld'), OutboxRowLabel.failed);
        expect(find.byKey(const ValueKey('record-pendingOld')), findsNothing);
        expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);
      });

      testWidgets('届いた行と同じ id の作成は二重に出さない（届いた行に重ねて「送信待ち」）', (tester) async {
        await pumpOutbox(tester, items: [
          _outboxItem('again',
              recordId: 'weight-manual-1',
              values: const {'weight': 61.1, 'notes': 'ひとこと'},
              recordedAt: at(1, 7, 30)),
        ]);

        expect(find.byKey(const ValueKey('weight-manual-1')), findsOneWidget);
        expect(find.text(rowTitle(1, '7:30')), findsOneWidget);
        expect(find.byType(FcListRow), findsNWidgets(4));
        expect(labelOf(tester, 'weight-manual-1'), OutboxRowLabel.pending);
      });

      testWidgets('元の行が無い項目のあとに、混ぜた行の新しい 10 件', (tester) async {
        await pumpOutbox(
          tester,
          records:
              recordsOverrides(records: dailyRecords(14), goal: sampleGoal()),
          size: const Size(390, 3200),
          items: [
            _outboxItem('a',
                values: const {'weight': 61.0}, recordedAt: at(0, 8, 0)),
            _outboxItem('b',
                values: const {'weight': 61.1}, recordedAt: at(0, 9, 0)),
            _outboxItem('missing',
                operation: OutboxOperation.update,
                recordId: 'deleted-elsewhere',
                values: const {'weight': 61.0},
                state: OutboxState.failed),
          ],
        );

        // 元の行が無い項目 1 ＋ 新しい 10 件（送信待ちの作成 2 ＋ 届いている行 8）
        expect(find.byType(FcListRow), findsNWidgets(11));
        expect(rowIds(tester), [
          'record-b',
          'record-a',
          for (var i = 0; i < 8; i++) 'w$i',
        ]);
        final failed = tester.getRect(find.byKey(const ValueKey('missing')));
        expect(
          tester.getRect(find.byKey(const ValueKey('record-b'))).top,
          greaterThan(failed.top),
        );
      });

      testWidgets('新しい 10 件に入らなかった送れなかった行も、10 件のあとに日時の順に続けて出す（10 件には数えない）',
          (tester) async {
        await pumpOutbox(
          tester,
          period: '全期間',
          records:
              recordsOverrides(records: dailyRecords(14), goal: sampleGoal()),
          size: const Size(390, 3200),
          items: [
            // 届いている行 w12（12 日前 7:00）に重ねた、送れなかった変更（キューでは先）
            _outboxItem('failedEdit',
                operation: OutboxOperation.update,
                recordId: 'w12',
                values: const {'weight': 61.5},
                state: OutboxState.failed),
            // w11（11 日前 7:00）と w12 のあいだの、送れなかった作成
            _outboxItem('failedLate',
                values: const {'weight': 61.0},
                recordedAt: at(11, 6, 0),
                state: OutboxState.failed),
            // 10 件に入らない送信待ちの作成は出さない
            _outboxItem('pendingLate',
                values: const {'weight': 61.2}, recordedAt: at(10, 6, 0)),
          ],
        );

        expect(rowIds(tester), [
          for (var i = 0; i < 10; i++) 'w$i',
          'record-failedLate',
          'w12',
        ]);
        expect(labelOf(tester, 'record-failedLate'), OutboxRowLabel.failed);
        expect(labelOf(tester, 'w12'), OutboxRowLabel.failed);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('w12')),
            matching: find.text('61.5 kg'),
          ),
          findsOneWidget,
        );
      });
    });

    testWidgets(
        'ラベルは補足の先頭に文字とアイコンで出し、読み上げの最後に足す（送信待ち・変更を送信待ちは「編集する」まで。'
        '削除を送信待ちは押せない）', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpOutbox(tester, period: '全期間', items: allLabels());

      expect(labelOf(tester, 'record-new'), OutboxRowLabel.pending);
      expect(labelOf(tester, 'weight-manual-1'), OutboxRowLabel.pendingUpdate);
      expect(labelOf(tester, 'weight-manual-2'), OutboxRowLabel.pendingDelete);
      expect(labelOf(tester, 'record-failed'), OutboxRowLabel.failed);
      expect(labelOf(tester, 'weight-message-1'), isNull);
      // 送信待ちの変更は値を重ね、ひとことはそのまま補足に
      final edited = find.byKey(const ValueKey('weight-manual-1'));
      expect(tester.widget<FcListRow>(edited).caption, 'ひとこと');
      expect(find.descendant(of: edited, matching: find.text('61.3 kg')),
          findsOneWidget);

      // 文字とアイコン（送信待ちの 3 つは clock、送れなかった 2 つは alertCircle）
      final card = find.byType(FcRowsCard);
      expect(
          find.descendant(of: card, matching: find.byIcon(LucideIcons.clock)),
          findsNWidgets(3));
      expect(
          find.descendant(
              of: card, matching: find.byIcon(LucideIcons.alertCircle)),
          findsNWidgets(2));

      // 読み上げ
      final pending = '${rowTitle(1, '9:00')}、61.4 kg。送信待ち。編集する';
      expect(
        tester.getSemantics(find.bySemanticsLabel(pending)),
        isSemantics(label: pending, isButton: true, hasTapAction: true),
      );
      final update = '${rowTitle(1, '7:30')}、61.3 kg、ひとこと。変更を送信待ち。編集する';
      expect(
        tester.getSemantics(find.bySemanticsLabel(update)),
        isSemantics(label: update, isButton: true, hasTapAction: true),
      );
      final failed = '${rowTitle(2, '8:00')}、61.9 kg。送れませんでした';
      expect(
        tester.getSemantics(find.bySemanticsLabel(failed)),
        isSemantics(label: failed, isButton: true, hasTapAction: true),
      );
      final delete = '${rowTitle(4, '7:35')}、62.0 kg。削除を送信待ち';
      expect(
        tester.getSemantics(find.bySemanticsLabel(delete)),
        isSemantics(label: delete, isButton: false, hasTapAction: false),
      );
      expect(
        find.bySemanticsLabel('体重の記録の変更、送れませんでした'),
        findsOneWidget,
      );
      // 「編集する」は送信待ちの作成・変更の 2 行だけ（送れなかった・削除を送信待ちは読まない）
      expect(find.bySemanticsLabel(RegExp('編集する')), findsNWidgets(2));
      // 矢印は押せる 4 行だけ（削除を送信待ち・メッセージ・ヘルスケアの行には出さない）
      expect(
        find.descendant(
            of: card, matching: find.byIcon(LucideIcons.chevronRight)),
        findsNWidgets(4),
      );
      handle.dispose();
    });

    group('押したとき', () {
      testWidgets('送信待ちの作成の行を押すと、その値で「体重の記録を編集」が開く', (tester) async {
        await pumpOutbox(tester, period: '全期間', items: [
          _outboxItem('new',
              values: const {'weight': 61.4, 'notes': '夜'},
              recordedAt: at(1, 21, 0)),
        ]);

        await tester.tap(find.text(rowTitle(1, '21:00')));
        await tester.pumpAndSettle();

        expect(find.text('体重の記録を編集'), findsOneWidget);
        final editing = tester.widget<WeightRecordSheet>(_sheet).editing!;
        expect(editing.id, 'record-new');
        expect(editing.weight, 61.4);
        expect(editing.source, 'manual');
        expect(_textOf(tester, _sheetField('体重')), '61.4');
        expect(_textOf(tester, _sheetField('ひとこと')), '夜');
      });

      testWidgets('送信待ちの変更の行を押すと、重ねた値で「体重の記録を編集」が開く', (tester) async {
        await pumpOutbox(tester, items: [
          _outboxItem('edit',
              operation: OutboxOperation.update,
              recordId: 'weight-manual-2',
              values: const {'weight': 62.3}),
        ]);

        await tester.tap(find.text(rowTitle(4, '7:35')));
        await tester.pumpAndSettle();

        expect(find.text('体重の記録を編集'), findsOneWidget);
        final editing = tester.widget<WeightRecordSheet>(_sheet).editing!;
        expect(editing.id, 'weight-manual-2');
        expect(editing.weight, 62.3);
        expect(_textOf(tester, _sheetField('体重')), '62.3');
      });

      testWidgets('削除を送信待ちの行は押せない（矢印を出さず、押しても何も開かない）', (tester) async {
        final harness = await pumpOutbox(tester, items: [
          _outboxItem('remove',
              operation: OutboxOperation.delete, recordId: 'weight-manual-2'),
        ]);

        final row = find.byKey(const ValueKey('weight-manual-2'));
        expect(tester.widget<FcListRow>(row).onTap, isNull);
        expect(
          find.descendant(
              of: row, matching: find.byIcon(LucideIcons.chevronRight)),
          findsNothing,
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(harness.service.log, isEmpty);
      });

      testWidgets('送れなかった行を押すとダイアログ。「直して送る」で、重ねた値の編集のシートが開く', (tester) async {
        await pumpOutbox(tester, items: [
          _outboxItem('edit',
              operation: OutboxOperation.update,
              recordId: 'weight-manual-1',
              values: const {'weight': 61.3},
              state: OutboxState.failed),
        ]);

        await tester.tap(find.text(rowTitle(1, '7:30')));
        await tester.pumpAndSettle();

        final dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        expect(find.descendant(of: dialog, matching: find.text('送れませんでした')),
            findsOneWidget);
        expect(
          find.descendant(of: dialog, matching: find.text('この内容では送れませんでした。')),
          findsOneWidget,
        );
        for (final action in ['直して送る', '消す', '閉じる']) {
          expect(find.descendant(of: dialog, matching: find.text(action)),
              findsOneWidget,
              reason: action);
        }

        await tester.tap(find.text('直して送る'));
        await tester.pumpAndSettle();

        expect(dialog, findsNothing);
        expect(find.text('体重の記録を編集'), findsOneWidget);
        final editing = tester.widget<WeightRecordSheet>(_sheet).editing!;
        expect(editing.id, 'weight-manual-1');
        expect(editing.weight, 61.3);
        expect(_textOf(tester, _sheetField('体重')), '61.3');
        expect(_textOf(tester, _sheetField('ひとこと')), 'ひとこと');
      });

      testWidgets(
          '一覧に元の行が無い、送れなかった項目は期間によらず先頭に出し、押すとダイアログ（「直して送る」は無い）。'
          '「消す」で消える', (tester) async {
        final missing = _outboxItem('missing',
            operation: OutboxOperation.update,
            recordId: 'deleted-elsewhere',
            values: const {'weight': 61.0},
            state: OutboxState.failed);
        final harness = await pumpOutbox(tester, items: [
          _outboxItem('new',
              values: const {'weight': 61.4}, recordedAt: at(0, 0, 5)),
          missing,
        ]);

        final failedRow = find.byKey(const ValueKey('missing'));
        expect(failedRow, findsOneWidget);
        expect(tester.widget(failedRow), isA<OutboxFailedRow>());
        expect(find.descendant(of: failedRow, matching: find.text('体重の記録の変更')),
            findsOneWidget);
        final top = tester.getRect(failedRow).top;
        for (final id in ['record-new', 'weight-manual-1']) {
          expect(tester.getRect(find.byKey(ValueKey(id))).top, greaterThan(top),
              reason: id);
        }

        await tester.tap(find.text('体重の記録の変更'));
        await tester.pumpAndSettle();

        final dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        expect(
          find.descendant(of: dialog, matching: find.text('この内容では送れませんでした。')),
          findsOneWidget,
        );
        // 直す元の行が無いので「直して送る」は出さない
        expect(find.descendant(of: dialog, matching: find.text('直して送る')),
            findsNothing);

        await tester
            .tap(find.descendant(of: dialog, matching: find.text('消す')));
        await tester.pumpAndSettle();

        expect(harness.queue.discarded, [missing.id]);
        expect(failedRow, findsNothing);
        expect(_sheet, findsNothing);
        expect(harness.sender.sendNowCalls, 0);
      });
    });

    testWidgets('期間の記録を読み込めなくても、送信待ちの行と元の行が無い項目は出す（失敗の表示と並べる）', (tester) async {
      await pumpOutbox(
        tester,
        records: recordsOverrides(
          recordsLoader: (_) async {
            throw Exception('records failed');
          },
          latest: () async => sampleWeights(today).first,
          goal: sampleGoal(),
        ),
        items: [
          _outboxItem('new',
              values: const {'weight': 61.4}, recordedAt: at(0, 0, 5)),
          _outboxItem('missing',
              operation: OutboxOperation.update,
              recordId: 'deleted-elsewhere',
              values: const {'weight': 61.0},
              state: OutboxState.failed),
        ],
      );

      expect(find.textContaining('体重の推移と最近の記録を読み込めませんでした'), findsOneWidget);
      expect(find.text('最近の記録'), findsOneWidget);
      expect(find.byKey(const ValueKey('missing')), findsOneWidget);
      expect(find.byKey(const ValueKey('record-new')), findsOneWidget);
      // 届いている行は無い（元の行が無い項目の行 ＋ 送信待ちの作成の行）
      expect(find.byType(FcListRow), findsNWidgets(2));
      expect(
        tester.getRect(find.text('最近の記録')).top,
        greaterThan(tester.getRect(find.text('再試行')).bottom),
      );
    });

    testWidgets('記録が 1 件も無くても、送信待ちの行があれば「まだ記録がありません」の代わりにその行を出す',
        (tester) async {
      await pumpOutbox(
        tester,
        records: recordsOverrides(goal: sampleGoal()),
        items: [
          _outboxItem('first',
              values: const {'weight': 61.4}, recordedAt: at(0, 0, 5)),
        ],
      );

      expect(find.text('まだ記録がありません'), findsNothing);
      expect(find.byType(FcStateMessage), findsNothing);
      expect(find.text('送信待ち 1 件'), findsOneWidget);
      expect(find.text('最近の記録'), findsOneWidget);
      expect(find.byKey(const ValueKey('record-first')), findsOneWidget);
      expect(labelOf(tester, 'record-first'), OutboxRowLabel.pending);
      // 上のカード・推移は届いてから
      expect(find.byType(FcStat), findsNothing);
      expect(find.byType(FcLineChart), findsNothing);
    });

    testWidgets('キューが変わると、行とラベルを出し直す（送信待ち → 送れませんでした → 無くなる）', (tester) async {
      final create = _outboxItem('new',
          values: const {'weight': 61.4}, recordedAt: at(0, 0, 5));
      final harness = await pumpOutbox(tester, items: [create]);
      expect(labelOf(tester, 'record-new'), OutboxRowLabel.pending);

      harness.queue.replace(_outboxOf([
        create.copyWith(
          state: OutboxState.failed,
          attempts: 1,
          lastReason: OutboxFailureReason.rejected,
        ),
      ]));
      await tester.pumpAndSettle();
      expect(labelOf(tester, 'record-new'), OutboxRowLabel.failed);
      expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);

      harness.queue.replace(_outboxOf(const []));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('record-new')), findsNothing);
      expect(find.byType(FcInlineNotice), findsNothing);
      expect(find.byType(FcListRow), findsNWidgets(4));
    });

    for (final brightness in Brightness.values) {
      testWidgets(
          '文字 2.0・幅 320（${brightness.name}）: 知らせ・ラベルのある行・元の行が無い項目があふれず、'
          '切らずに折り返す。押せる行は 44 以上', (tester) async {
        await pumpOutbox(
          tester,
          items: allLabels(),
          size: const Size(320, 640),
          textScale: 2.0,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('送信待ち 3 件'), findsOneWidget);
        expect(find.text('送れなかった記録が 2 件あります'), findsOneWidget);

        await tester.ensureVisible(find.text('全期間'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('全期間'));
        await tester.pumpAndSettle();
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('weight-manual-2')),
          find.byType(ListView),
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // ラベルは省略せず、行は画面の幅に収まる（左右 16）
        for (final element
            in find.byType(OutboxRowStatusLabel).evaluate().toList()) {
          final text = tester.widget<Text>(
            find.descendant(
              of: find.byWidget(element.widget),
              matching: find.byType(Text),
            ),
          );
          expect(text.maxLines, isNull);
          expect(text.overflow, isNot(TextOverflow.ellipsis));
        }
        for (final element in find.byType(FcListRow).evaluate().toList()) {
          expect(tester.getRect(find.byWidget(element.widget)).right,
              lessThanOrEqualTo(320 - 16));
        }
        // 押せる行（送れなかった変更・送信待ちの変更）は高さ 44 以上
        for (final key in ['missing', 'weight-manual-1']) {
          final pressable = find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(FcPressable),
          );
          expect(
              tester.getSize(pressable.first).height, greaterThanOrEqualTo(44),
              reason: key);
        }
      });
    }
  });
}
