import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/screens/exercise_record_screen.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/completed_workout_card.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_kind.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_month_calendar.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_record_card.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_week_calendar.dart';
import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_status_notice.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/exercise_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/workout/models/workout_assignment_model.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

import '../../../quick_record/fakes.dart';
import '../exercise_test_support.dart';

void main() {
  // 今週（月曜はじまり）に、正本と同じ 3 件: ランニング（有酸素）・プランの完了（筋トレ）・プランク（筋トレ）
  final running = testExercise(
    'run-1',
    'running',
    thisWeekAt(0, 18, 20),
    duration: 30,
    distance: 5,
    calories: 320,
    memo: '5km 30分 320kcal',
  );
  final plank = testExercise(
    'plank-1',
    'strength_training',
    thisWeekAt(0, 21, 0),
    memo: 'プランク 1分 × 3セット',
  );
  final plan = testAssignment(
    'plan-1',
    thisWeekAt(0, 7, 30),
    title: '全身',
    exerciseCount: 4,
    calories: 280,
    feedback: 'スクワットのフォームを意識できました。',
  );
  final yoga = testExercise(
    'yoga-1',
    'yoga',
    thisWeekAt(0, 6, 0),
    duration: 45,
  );

  FakeExerciseRepository exercises(List<ExerciseRecord> list) =>
      FakeExerciseRepository(list);

  Future<void> pumpDefault(
    WidgetTester tester, {
    FakeExerciseRepository? exerciseRepository,
    FakeWorkoutRepository? workoutRepository,
    Brightness brightness = Brightness.light,
    double textScale = 1.0,
    Size size = const Size(390, 2600),
    List<Override> overrides = const [],
  }) {
    return pumpExerciseScreen(
      tester,
      const ExerciseRecordScreen(),
      exercises: exerciseRepository ?? exercises([running, plank]),
      workouts: workoutRepository ?? FakeWorkoutRepository([plan]),
      brightness: brightness,
      textScale: textScale,
      size: size,
      overrides: overrides,
    );
  }

  // 型引数つき（FcSegmentedControl<PeriodFilter> など）は byType で拾えないので述語で探す
  final segmented = find.byWidgetPredicate((w) => w is FcSegmentedControl);
  final chips = find.byWidgetPredicate((w) => w is FcChips);

  /// 記録のシートが使うプロバイダー（書き込みは [service] に、担当トレーナーはいる）
  List<Override> sheetOverrides(FakeRecordWriteService service) => [
        recordWriteServiceProvider.overrideWithValue(service),
        currentTrainerIdProvider.overrideWithValue('trainer-1'),
      ];

  final sheet = find.byType(ExerciseRecordSheet);

  /// シートの入力欄（見出しで探す）
  Finder sheetField(String label) => find.descendant(
        of: find.byWidgetPredicate((w) => w is FcTextField && w.label == label),
        matching: find.byType(TextField),
      );

  String textOf(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  group('ExerciseRecordScreen', () {
    testWidgets('上から 「運動を記録」→ 期間（今週/今月/全期間）→ 種類 → 今週の記録 → 合計 → 記録一覧 → カード',
        (tester) async {
      await pumpDefault(tester);

      for (final label in ['今週', '今月', '全期間']) {
        expect(find.text(label), findsWidgets);
      }
      // 運動に「今日」の期間は無い（正本は今週・今月・全期間）
      expect(find.text('今日'), findsNothing);
      for (final label in ['すべて', '筋トレ', '有酸素']) {
        expect(find.text(label), findsWidgets);
      }
      expect(find.byType(ExerciseWeekCalendar), findsOneWidget);
      expect(find.byType(ExerciseMonthCalendar), findsNothing);
      expect(find.text('記録一覧'), findsOneWidget);

      double top(Finder finder) => tester.getTopLeft(finder.first).dy;
      expect(top(find.byType(RecordEntryButton)), lessThan(top(segmented)));
      expect(top(segmented), lessThan(top(chips)));
      expect(top(chips), lessThan(top(find.byType(ExerciseWeekCalendar))));
      expect(top(find.byType(ExerciseWeekCalendar)),
          lessThan(top(find.byType(FcStatList))));
      expect(top(find.byType(FcStatList)), lessThan(top(find.text('記録一覧'))));
      expect(top(find.text('記録一覧')),
          lessThan(top(find.byType(ExerciseRecordCard).first)));
    });

    testWidgets('合計: 合計 3回 / 筋トレ 2回 / 有酸素 1回 / 消費カロリー 600 kcal（入力があった2件）',
        (tester) async {
      await pumpDefault(tester);

      expect(find.text('${recordRange()}の運動記録'), findsOneWidget);
      expect(find.text('3回'), findsOneWidget);
      expect(find.text('2回'), findsOneWidget);
      expect(find.text('1回'), findsOneWidget);
      expect(find.text('入力があった2件の合計'), findsOneWidget);
      expect(find.text('600 kcal'), findsOneWidget);
    });

    testWidgets('合計の 筋トレ・有酸素 にはアイコン（dumbbell / footprints）が付く', (tester) async {
      await pumpDefault(tester);
      final stat = find.byType(FcStatList);
      expect(
        find.descendant(
          of: stat,
          matching: find.byWidgetPredicate(
            (w) => w is Icon && w.icon == LucideIcons.dumbbell,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: stat,
          matching: find.byWidgetPredicate(
            (w) => w is Icon && w.icon == LucideIcons.footprints,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('消費カロリーの入力が 1 件も無ければ「未記録」（0 kcal とは書かない）', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises([plank]),
        workoutRepository: FakeWorkoutRepository(const []),
      );
      expect(find.text('未記録'), findsOneWidget);
      expect(find.textContaining('0 kcal'), findsNothing);
      expect(find.textContaining('入力があった'), findsNothing);
      expect(find.text('1回'), findsNWidgets(2)); // 合計 1回・筋トレ 1回
      expect(find.text('0回'), findsOneWidget); // 有酸素 0回（回数は 0 が実際の値）
    });

    testWidgets('一覧は運動の記録とプランの完了を新しい順に並べる', (tester) async {
      await pumpDefault(tester);

      final titles = <String>[];
      for (final widget in tester.widgetList(find.byWidgetPredicate(
        (w) => w is ExerciseRecordCard || w is CompletedWorkoutCard,
      ))) {
        titles.add(widget is ExerciseRecordCard
            ? exerciseRecordTitle(widget.record)
            : completedWorkoutTitle(
                (widget as CompletedWorkoutCard).assignment));
      }
      // 月曜の 21:00 プランク → 18:20 ランニング → 7:30 プランの完了
      expect(titles, [
        'プランク 1分 × 3セット',
        'ランニング 5.0 km · 30分',
        '全身 · 4種目',
      ]);
      expect(find.text('プランの完了'), findsOneWidget);
      expect(find.text('消費 280 kcal'), findsOneWidget);
      expect(find.text('スクワットのフォームを意識できました。'), findsOneWidget);
    });

    testWidgets('種類フィルタ「筋トレ」: 筋トレの記録とプランの完了だけ。有酸素は消える', (tester) async {
      final repository = exercises([running, plank, yoga]);
      await pumpDefault(tester, exerciseRepository: repository);
      expect(find.byType(ExerciseRecordCard), findsNWidgets(3));

      await tester.tap(find.text('筋トレ').first);
      await tester.pumpAndSettle();
      expect(find.text('ランニング 5.0 km · 30分'), findsNothing);
      expect(find.text('ヨガ · 45分'), findsNothing);
      expect(find.text('プランク 1分 × 3セット'), findsOneWidget);
      expect(find.text('全身 · 4種目'), findsOneWidget);

      // 絞り込みは画面側。取得は常に全種類（種類は渡さない）
      expect(repository.requestedTypes.every((t) => t == null), isTrue);
    });

    testWidgets('種類フィルタ「有酸素」: プランの完了も出さない', (tester) async {
      await pumpDefault(tester,
          exerciseRepository: exercises([running, plank, yoga]));

      await tester.tap(find.text('有酸素').first);
      await tester.pumpAndSettle();
      expect(find.text('ランニング 5.0 km · 30分'), findsOneWidget);
      expect(find.text('プランク 1分 × 3セット'), findsNothing);
      expect(find.byType(CompletedWorkoutCard), findsNothing);
      expect(find.text('ヨガ · 45分'), findsNothing);
    });

    testWidgets('「すべて」に戻すと、ヨガのようにどちらにも入らない種類も出る', (tester) async {
      await pumpDefault(tester, exerciseRepository: exercises([running, yoga]));
      expect(find.text('ヨガ · 45分'), findsOneWidget);

      await tester.tap(find.text('筋トレ').first);
      await tester.pumpAndSettle();
      expect(find.text('ヨガ · 45分'), findsNothing);

      await tester.tap(find.text('すべて'));
      await tester.pumpAndSettle();
      expect(find.text('ヨガ · 45分'), findsOneWidget);
    });

    testWidgets('絞り込みで空になったときは、絞り込みのせいだと伝える', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises([running]),
        workoutRepository: FakeWorkoutRepository(const []),
      );
      await tester.tap(find.text('筋トレ').first);
      await tester.pumpAndSettle();
      expect(find.text('この種類の記録はありません'), findsOneWidget);
      expect(find.text('まだ記録がありません'), findsNothing);
    });

    testWidgets('種類フィルタは選択中の状態が伝わる（Semantics selected）', (tester) async {
      await pumpDefault(tester);
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.bySemanticsLabel('すべて')),
        isSemantics(isSelected: true, isButton: true),
      );
      await tester.tap(find.text('筋トレ').first);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsLabel('筋トレ').first),
        isSemantics(isSelected: true, isButton: true),
      );
      handle.dispose();
    });

    testWidgets('期間「今月」: 月カード（点）に切り替わり、前の月へ移せる', (tester) async {
      final now = DateTime.now();
      // 今週が月をまたぐ日でも崩れないよう、今月・先月の固定の日に置く
      final thisMonth = testExercise(
        'this-1',
        'running',
        DateTime(now.year, now.month, 1, 7, 0),
        duration: 30,
      );
      final thisMonthPlan =
          testAssignment('this-plan', DateTime(now.year, now.month, 1, 20, 0));
      final lastMonth = testExercise(
        'last-1',
        'cycling',
        DateTime(now.year, now.month - 1, 10, 9, 0),
        duration: 60,
      );
      await pumpDefault(
        tester,
        exerciseRepository: exercises([thisMonth, lastMonth]),
        workoutRepository: FakeWorkoutRepository([thisMonthPlan]),
      );

      await tester.tap(find.text('今月'));
      await tester.pumpAndSettle();
      expect(find.byType(ExerciseWeekCalendar), findsNothing);
      expect(find.byType(ExerciseMonthCalendar), findsOneWidget);
      expect(find.text('ランニング · 30分'), findsOneWidget);
      expect(find.text('サイクリング · 60分'), findsNothing);
      // 運動した日に単色の点（記録とプランの完了が同じ日なので 1 つ）
      expect(find.byType(FcDot), findsOneWidget);
      expect(find.text('${now.month}月の運動記録'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('前の月'));
      await tester.pumpAndSettle();
      expect(find.text('サイクリング · 60分'), findsOneWidget);
      expect(find.byType(FcDot), findsOneWidget);
      expect(find.text('ランニング · 30分'), findsNothing);
      expect(find.byType(CompletedWorkoutCard), findsNothing);
    });

    testWidgets('期間「全期間」: カレンダーは出さず、古い記録も出る', (tester) async {
      final now = DateTime.now();
      final old = testExercise(
        'old-1',
        'swimming',
        DateTime(now.year, now.month - 3, 5, 9, 0),
        duration: 40,
      );
      await pumpDefault(tester, exerciseRepository: exercises([running, old]));
      expect(find.text('水泳 · 40分'), findsNothing);

      await tester.tap(find.text('全期間'));
      await tester.pumpAndSettle();
      expect(find.text('水泳 · 40分'), findsOneWidget);
      expect(find.byType(ExerciseWeekCalendar), findsNothing);
      expect(find.byType(ExerciseMonthCalendar), findsNothing);
      expect(find.text('全期間の運動記録'), findsOneWidget);
    });

    testWidgets('記録が無いときは「まだ記録がありません」と記録の案内（メッセージの案内は出さない）', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises(const <ExerciseRecord>[]),
        workoutRepository: FakeWorkoutRepository(const []),
      );
      expect(find.text('まだ記録がありません'), findsOneWidget);
      expect(find.text('運動を記録すると、ここに記録が並びます。'), findsOneWidget);
      expect(find.textContaining('メッセージ'), findsNothing);
      expect(find.byType(ExerciseRecordCard), findsNothing);
      // 合計は 0回（実際の値）、消費カロリーは未記録
      expect(find.text('未記録'), findsOneWidget);
    });

    group('空の状態の「記録する」', () {
      testWidgets('説明は「運動を記録すると、ここに記録が並びます。」。「記録する」で作成のシートが開く', (tester) async {
        await pumpDefault(
          tester,
          exerciseRepository: exercises(const <ExerciseRecord>[]),
          workoutRepository: FakeWorkoutRepository(const []),
          overrides: sheetOverrides(FakeRecordWriteService()),
        );

        expect(find.text('まだ記録がありません'), findsOneWidget);
        expect(find.text('運動を記録すると、ここに記録が並びます。'), findsOneWidget);
        // メッセージへの入口とタグの書き方の案内は無くした
        expect(find.text('メッセージから記録する'), findsNothing);
        expect(find.byIcon(LucideIcons.messageCircle), findsNothing);
        expect(find.textContaining('#運動'), findsNothing);
        // 上の「運動を記録」も出ている
        expect(find.byType(RecordEntryButton), findsOneWidget);

        final empty = find.byType(FcStateMessage);
        final action = find.descendant(of: empty, matching: find.text('記録する'));
        expect(action, findsOneWidget);
        expect(
          find.descendant(of: empty, matching: find.byIcon(LucideIcons.plus)),
          findsOneWidget,
        );
        await tester.tap(action);
        await tester.pumpAndSettle();

        expect(sheet, findsOneWidget);
        expect(tester.widget<ExerciseRecordSheet>(sheet).editing, isNull);
      });

      testWidgets('記録があるときと、種類の絞り込みで空になったときは「記録する」を出さない', (tester) async {
        await pumpDefault(
          tester,
          exerciseRepository: exercises([running]),
          workoutRepository: FakeWorkoutRepository(const []),
        );
        expect(find.text('記録する'), findsNothing);

        await tester.tap(find.text('筋トレ').first);
        await tester.pumpAndSettle();
        expect(find.text('この種類の記録はありません'), findsOneWidget);
        expect(find.text('記録する'), findsNothing);
        expect(find.text('メッセージから記録する'), findsNothing);
      });
    });

    testWidgets('読み込みに失敗したときは失敗を伝えて再試行できる（合計は出さない）', (tester) async {
      final repository =
          FakeExerciseRepository([running], failWith: Exception('boom'));
      await pumpDefault(tester, exerciseRepository: repository);

      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
      expect(find.byType(FcStatList), findsNothing);

      repository.failWith = null;
      await tester.tap(find.text('再試行').first);
      await tester.pumpAndSettle();
      expect(find.byType(FcStatList), findsOneWidget);
      expect(find.text('ランニング 5.0 km · 30分'), findsOneWidget);
    });

    testWidgets('読み込み中はスケルトンで配置を保ち、0回や未記録とは見せない', (tester) async {
      final repository = FakeExerciseRepository([running])
        ..gate = Completer<void>();
      await pumpDefault(tester, exerciseRepository: repository);

      expect(find.byType(FcSkeleton), findsWidgets);
      expect(find.byType(FcStatList), findsNothing);
      expect(find.text('未記録'), findsNothing);
      expect(find.text('まだ記録がありません'), findsNothing);
      expect(find.text('記録一覧'), findsOneWidget);

      repository.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(FcStatList), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('文字 1.35 倍（${brightness.name}）でもはみ出さない', (tester) async {
        await pumpDefault(
          tester,
          exerciseRepository: exercises([running, plank, yoga]),
          brightness: brightness,
          textScale: 1.35,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('記録一覧'), findsOneWidget);
      });
    }

    testWidgets('幅 320 × 文字 1.35 倍でもはみ出さない', (tester) async {
      await pumpDefault(
        tester,
        textScale: 1.35,
        size: const Size(320, 3400),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('ワークアウトの完了報告から作られた運動の記録（プランの完了と二重にしない）', () {
    // アプリで完了すると、割り当てを completed にしたうえで完了報告（タグ #運動:完了）を送り、
    // サーバーがそれを運動の記録（種類 other・消費カロリーは本文から）にもする。
    // [plan]（月曜 7:30 に完了・280 kcal）を完了したときに届いた完了報告の記録
    final report = testCompletionReportExercise(
      'report-1',
      thisWeekAt(0, 7, 31),
      planTitle: '全身',
      calories: 280,
      feedback: 'スクワットのフォームを意識できました。',
    );

    /// 一覧に並んだカード（運動の記録は id、プランの完了は 'plan:' + 割り当ての id）
    List<String> listedIds(WidgetTester tester) => [
          for (final widget in tester.widgetList(find.byWidgetPredicate(
            (w) => w is ExerciseRecordCard || w is CompletedWorkoutCard,
          )))
            widget is ExerciseRecordCard
                ? widget.record.id
                : 'plan:${(widget as CompletedWorkoutCard).assignment.id}',
        ];

    testWidgets('一覧はプランの完了の 1 件だけ（完了報告の「その他」のカードを出さない）', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises([running, plank, report]),
      );

      // 月曜の 21:00 プランク → 18:20 ランニング → 7:30 プランの完了（7:31 の完了報告は出さない）
      expect(listedIds(tester), ['plank-1', 'run-1', 'plan:plan-1']);
      expect(find.text('プランの完了'), findsOneWidget);
      expect(find.textContaining('本日のワークアウトプラン'), findsNothing);
      expect(find.text('消費 280 kcal'), findsOneWidget);
    });

    testWidgets('合計は 1 回として数え、消費カロリーも 2 倍にしない', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises([running, plank, report]),
      );

      // 完了報告の記録が無いときと同じ: 合計 3回 / 筋トレ 2回 / 有酸素 1回 / 600 kcal（入力があった2件）
      expect(find.text('3回'), findsOneWidget);
      expect(find.text('2回'), findsOneWidget);
      expect(find.text('1回'), findsOneWidget);
      expect(find.text('入力があった2件の合計'), findsOneWidget);
      expect(find.text('600 kcal'), findsOneWidget);
    });

    testWidgets('週のカレンダーの印・種類の絞り込みにも入らない', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises([running, plank, report]),
      );

      // 月曜の系統に、完了報告の記録（その他）が混ざらない
      final week = tester.widget<ExerciseWeekCalendar>(
        find.byType(ExerciseWeekCalendar),
      );
      expect(week.kindsByDay, {
        thisWeekAt(0, 0, 0): {ExerciseKind.strength, ExerciseKind.cardio},
      });

      await tester.tap(find.text('筋トレ').first);
      await tester.pumpAndSettle();
      expect(listedIds(tester), ['plank-1', 'plan:plan-1']);

      await tester.tap(find.text('すべて'));
      await tester.pumpAndSettle();
      expect(listedIds(tester), ['plank-1', 'run-1', 'plan:plan-1']);
    });

    testWidgets('今月: 0 時をまたいで届いた完了報告の記録で、翌日に印を付けない', (tester) async {
      final now = DateTime.now();
      // 1 日の 23:50 に完了し、完了報告は 2 日の 0:05 に届いた
      final latePlan = testAssignment(
        'late-plan',
        DateTime(now.year, now.month, 1, 23, 50),
      );
      final lateReport = testCompletionReportExercise(
        'late-report',
        DateTime(now.year, now.month, 2, 0, 5),
        planTitle: '全身',
      );
      await pumpDefault(
        tester,
        exerciseRepository: exercises([lateReport]),
        workoutRepository: FakeWorkoutRepository([latePlan]),
      );

      await tester.tap(find.text('今月'));
      await tester.pumpAndSettle();
      final month = tester.widget<ExerciseMonthCalendar>(
        find.byType(ExerciseMonthCalendar),
      );
      expect(month.recordedDays, {DateTime(now.year, now.month, 1)});
      expect(listedIds(tester), ['plan:late-plan']);
    });

    testWidgets('2026-02 より前の形（本文の先頭に #運動:完了。種類がランニングになっていた）も除く',
        (tester) async {
      final legacy = testExercise(
        'legacy-1',
        'running',
        thisWeekAt(0, 7, 32),
        memo: '本日のワークアウトプラン「全身」を達成しました！',
        messageId: 'message-legacy-1',
        sourceMessage: const ExerciseRecordSourceMessage(
          tags: ['#運動:完了'],
          content: '#運動:完了 本日のワークアウトプラン「全身」を達成しました！',
        ),
      );
      await pumpDefault(tester, exerciseRepository: exercises([plank, legacy]));

      expect(listedIds(tester), ['plank-1', 'plan:plan-1']);
      // 合計 2回・筋トレ 2回。有酸素は 0回（ランニングとして数えない）
      expect(find.text('2回'), findsNWidgets(2));
      expect(find.text('0回'), findsOneWidget);
    });

    testWidgets('手で付けた記録・ほかのメッセージからの記録は残す（「完了」を含む運動のメッセージも）', (tester) async {
      final manual = testExercise(
        'manual-1',
        'strength_training',
        thisWeekAt(0, 20, 0),
        memo: 'ベンチプレス 3セット',
        source: 'manual',
      );
      final walking = testMessageExercise(
        'walk-1',
        'cardio',
        thisWeekAt(0, 19, 0),
        '#運動:有酸素 ウォーキング 30分',
        memo: 'ウォーキング 30分',
        duration: 30,
      );
      // アプリは「完了」を含むのでタグを #運動:完了 にする（サーバーの種類は other）が、完了報告ではない
      final squat = testMessageExercise(
        'squat-1',
        'other',
        thisWeekAt(0, 22, 0),
        '#運動:筋トレ スクワット完了 30分',
        memo: '#運動:筋トレ スクワット完了 30分',
        duration: 30,
      );
      expect(squat.sourceMessage?.tags, ['#運動:完了']);
      await pumpDefault(
        tester,
        exerciseRepository: exercises([manual, walking, squat, report]),
      );

      expect(
        listedIds(tester),
        ['squat-1', 'manual-1', 'walk-1', 'plan:plan-1'],
      );
      // 合計 4回 / 筋トレ 2回（手で付けた記録・プランの完了）/ 有酸素 1回
      expect(find.text('4回'), findsOneWidget);
      expect(find.text('2回'), findsOneWidget);
      expect(find.text('1回'), findsOneWidget);
    });

    testWidgets('完了報告の送信に失敗していた（記録が無い）ときは、プランの完了だけが出る', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository: exercises(const <ExerciseRecord>[]),
      );

      expect(listedIds(tester), ['plan:plan-1']);
      expect(find.text('まだ記録がありません'), findsNothing);
      // 合計 1回・筋トレ 1回・有酸素 0回・消費カロリー 280 kcal（入力があった1件）
      expect(find.text('1回'), findsNWidgets(2));
      expect(find.text('0回'), findsOneWidget);
      expect(find.text('入力があった1件の合計'), findsOneWidget);
      expect(find.text('280 kcal'), findsOneWidget);
    });
  });

  group('「運動を記録」（入口）', () {
    testWidgets('期間の切り替えの上に、横幅いっぱいの「運動を記録」。押すと作成のシートが開く', (tester) async {
      await pumpDefault(
        tester,
        overrides: sheetOverrides(FakeRecordWriteService()),
      );

      final entry = find.byType(RecordEntryButton);
      expect(entry, findsOneWidget);
      expect(
        tester.widget<RecordEntryButton>(entry).kind,
        RecordKind.exercise,
      );
      expect(
        find.descendant(of: entry, matching: find.text('運動を記録')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: entry, matching: find.byIcon(LucideIcons.plus)),
        findsOneWidget,
      );
      final rect = tester.getRect(entry);
      expect(rect.bottom, lessThan(tester.getRect(segmented).top));
      expect(rect.left, 20);
      expect(rect.width, 350);
      expect(rect.height, greaterThanOrEqualTo(44));

      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(sheet, findsOneWidget);
      expect(tester.widget<ExerciseRecordSheet>(sheet).editing, isNull);
      expect(find.text('記録する'), findsOneWidget);
    });

    testWidgets('シートで記録すると、閉じてタブに「記録しました」', (tester) async {
      final service = FakeRecordWriteService();
      await pumpDefault(tester, overrides: sheetOverrides(service));

      await tester.tap(find.byType(RecordEntryButton));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: sheet, matching: find.text('有酸素')));
      await tester.pumpAndSettle();
      await tester.enterText(sheetField('内容'), 'ジョギング');
      await tester.enterText(sheetField('時間'), '30');
      await tester.tap(find.text('記録する'));
      await tester.pumpAndSettle();

      final call = service.createExerciseCalls.single;
      expect(
        call.draft,
        ExerciseDraft(exerciseType: 'cardio', content: 'ジョギング', minutes: 30),
      );
      expect(call.recordedAt, isNull);
      expect(sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('読み込みに失敗していても「運動を記録」は出て、押すと作成のシートが開く', (tester) async {
      await pumpDefault(
        tester,
        exerciseRepository:
            FakeExerciseRepository([running], failWith: Exception('boom')),
        overrides: sheetOverrides(FakeRecordWriteService()),
      );
      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.byType(RecordEntryButton), findsOneWidget);

      await tester.tap(find.byType(RecordEntryButton));
      await tester.pumpAndSettle();
      expect(sheet, findsOneWidget);
    });
  });

  group('一覧のカード（直接記録した運動の記録だけ編集できる）', () {
    // 直接記録（manual）の月曜 20:00 のスクワット。メッセージから入った記録（21:00 のプランク・
    // 18:20 のランニング）とプランの完了（7:30）も並べる。
    // ワークアウトの完了報告から作られた記録は一覧に出ない（プランの完了と二重にしない）ので、押す場所も無い
    final manual = testExercise(
      'manual-1',
      'strength_training',
      thisWeekAt(0, 20, 0),
      memo: 'スクワット 3セット',
      duration: 20,
      calories: 200,
      source: 'manual',
    );

    Finder cardOf(String id) => find.byWidgetPredicate(
          (w) => w is ExerciseRecordCard && w.record.id == id,
        );

    final chevron = find.byIcon(LucideIcons.chevronRight);

    /// 一覧（縦）のスクロール。種類のチップの横スクロールより外側
    final listScrollable = find
        .descendant(
          of: find.byType(ExerciseRecordScreen),
          matching: find.byType(Scrollable),
        )
        .first;

    Future<FakeRecordWriteService> pumpMixed(
      WidgetTester tester, {
      Brightness brightness = Brightness.light,
      double textScale = 1.0,
      Size size = const Size(390, 2600),
    }) async {
      final service = FakeRecordWriteService();
      await pumpDefault(
        tester,
        exerciseRepository: exercises([running, plank, manual]),
        overrides: sheetOverrides(service),
        brightness: brightness,
        textScale: textScale,
        size: size,
      );
      return service;
    }

    testWidgets(
        '直接記録した記録のカードだけ押せて、日時の右に矢印が出る。'
        'メッセージから入った記録・プランの完了は押せない', (tester) async {
      await pumpMixed(tester);

      expect(
        tester.widget<ExerciseRecordCard>(cardOf('manual-1')).onTap,
        isNotNull,
      );
      expect(tester.widget<ExerciseRecordCard>(cardOf('run-1')).onTap, isNull);
      expect(
        tester.widget<ExerciseRecordCard>(cardOf('plank-1')).onTap,
        isNull,
      );

      // 矢印は押せるカードだけ（日時の右）
      expect(
        find.descendant(of: find.byType(ExerciseRecordCard), matching: chevron),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cardOf('manual-1'), matching: chevron),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(CompletedWorkoutCard),
          matching: chevron,
        ),
        findsNothing,
      );
      final time = tester.getRect(
        find.descendant(
          of: cardOf('manual-1'),
          matching: find.text(recordDateTimeLabel(manual.recordedAt)),
        ),
      );
      final arrow = tester.getRect(
        find.descendant(of: cardOf('manual-1'), matching: chevron),
      );
      expect(arrow.left, greaterThan(time.right));

      // 押せないカード（メッセージから入った記録・プランの完了）は押せる部品を持たない
      for (final card in [
        cardOf('run-1'),
        cardOf('plank-1'),
        find.byType(CompletedWorkoutCard),
      ]) {
        expect(
          find.descendant(of: card, matching: find.byType(FcPressable)),
          findsNothing,
        );
      }

      // 出どころ: メッセージから入った記録は「メッセージから」を小さく出したまま。直接記録には付けない
      expect(find.text('消費 320 kcal · メッセージから'), findsOneWidget);
      expect(find.text('メッセージから'), findsOneWidget);
      expect(
        find.descendant(
          of: cardOf('manual-1'),
          matching: find.text('消費 200 kcal'),
        ),
        findsOneWidget,
      );

      // 押せるカードのタッチ領域は 44 以上
      final size = tester.getSize(
        find.descendant(
          of: cardOf('manual-1'),
          matching: find.byType(FcPressable),
        ),
      );
      expect(size.height, greaterThanOrEqualTo(44));
    });

    testWidgets('押せるカードの読み上げは「…。編集する」のボタン。押せないカードは「編集する」を読まない', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpMixed(tester);

      final label = '筋トレ、${recordDateTimeLabel(manual.recordedAt)}、'
          'スクワット 3セット、消費 200 kcal。編集する';
      expect(exerciseRecordEditLabel(manual), label);
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      expect(find.bySemanticsLabel(RegExp('編集する')), findsOneWidget);
      handle.dispose();
    });

    testWidgets(
        '直接記録した記録のカードを押すと「運動の記録を編集」が開き、元の値が入っている。'
        '保存で閉じて「保存しました」', (tester) async {
      final service = await pumpMixed(tester);

      await tester.tap(find.text('スクワット 3セット'));
      await tester.pumpAndSettle();

      expect(find.text('運動の記録を編集'), findsOneWidget);
      expect(tester.widget<ExerciseRecordSheet>(sheet).editing, same(manual));
      expect(textOf(tester, sheetField('内容')), 'スクワット 3セット');
      expect(textOf(tester, sheetField('時間')), '20');
      expect(textOf(tester, sheetField('消費カロリー')), '200');
      expect(find.text('この記録を削除'), findsOneWidget);

      await tester.enterText(sheetField('時間'), '25');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final call = service.updateExerciseCalls.single;
      expect(call.original, same(manual));
      expect(
        call.draft,
        ExerciseDraft(
          exerciseType: 'strength_training',
          content: 'スクワット 3セット',
          minutes: 25,
          kcal: 200,
        ),
      );
      expect(call.recordedAt, isNull);
      expect(sheet, findsNothing);
      expect(find.text('保存しました'), findsOneWidget);
    });

    testWidgets('編集のシートから削除すると、閉じて「削除しました」', (tester) async {
      final service = await pumpMixed(tester);

      await tester.tap(find.text('スクワット 3セット'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      final call = service.deleteCalls.single;
      expect(call.kind, RecordKind.exercise);
      expect(call.id, manual.id);
      expect(sheet, findsNothing);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('メッセージから入った記録・プランの完了のカードを押しても、何も開かない', (tester) async {
      final service = await pumpMixed(tester);

      for (final title in [
        'ランニング 5.0 km · 30分',
        'プランク 1分 × 3セット',
        '全身 · 4種目',
      ]) {
        await tester.tap(find.text(title));
        await tester.pumpAndSettle();
      }

      expect(sheet, findsNothing);
      expect(service.log, isEmpty);
    });

    testWidgets('直接記録した筋トレ・有酸素以外（ヨガ）の記録は、種類にヨガを足した編集のシートが開く', (tester) async {
      final yogaManual = testExercise(
        'yoga-manual',
        'yoga',
        thisWeekAt(0, 6, 0),
        duration: 45,
        source: 'manual',
      );
      await pumpDefault(
        tester,
        exerciseRepository: exercises([yogaManual]),
        overrides: sheetOverrides(FakeRecordWriteService()),
      );

      await tester.tap(find.text('ヨガ · 45分'));
      await tester.pumpAndSettle();

      final types = tester.widget<FcSegmentedControl<String>>(
        find.byWidgetPredicate((w) => w is FcSegmentedControl<String>),
      );
      expect(
          [for (final item in types.items) item.label], ['筋トレ', '有酸素', 'ヨガ']);
      expect(types.selected, 'yoga');
    });

    for (final brightness in Brightness.values) {
      testWidgets(
          '文字 2.0・幅 320（${brightness.name}）: 入口と押せるカードがあふれず、押すと編集のシートが開く',
          (tester) async {
        await pumpMixed(
          tester,
          brightness: brightness,
          textScale: 2.0,
          size: const Size(320, 640),
        );
        expect(tester.takeException(), isNull);

        // 幅 360 未満は左右 16
        final entry = tester.getRect(find.byType(RecordEntryButton));
        expect(entry.left, 16);
        expect(entry.width, 320 - 32);

        await tester.scrollUntilVisible(
          find.text('スクワット 3セット'),
          300,
          scrollable: listScrollable,
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.descendant(of: cardOf('manual-1'), matching: chevron),
          findsOneWidget,
        );

        await tester.tap(find.text('スクワット 3セット'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('運動の記録を編集'), findsOneWidget);
      });
    }
  });

  group('送信キュー（送信待ち・送れなかった行。フェーズ10.4）', () {
    // 届いている直接記録（月曜）。変更を送信待ち・削除を送信待ち・送れなかった（変更）を重ねる
    final squat = testExercise(
      'squat-m',
      'strength_training',
      thisWeekAt(0, 20, 0),
      memo: 'スクワット 3セット',
      duration: 20,
      calories: 200,
      source: 'manual',
    );
    final jog = testExercise(
      'jog-m',
      'running',
      thisWeekAt(0, 19, 0),
      duration: 30,
      source: 'manual',
    );
    final yogaManual = testExercise(
      'yoga-m',
      'yoga',
      thisWeekAt(0, 6, 0),
      duration: 45,
      source: 'manual',
    );

    /// 記録 [recordId] の作成の送信待ち（日時は [at]。[state] を failed にすると送れなかった作成）
    OutboxItem createAt(
      String recordId,
      DateTime at, {
      String type = 'strength_training',
      String? memo,
      int? duration,
      double? calories,
      OutboxState state = OutboxState.pending,
    }) =>
        testExerciseCreateItem(
          'item-$recordId',
          recordId: recordId,
          recordedAt: at,
          type: type,
          memo: memo,
          duration: duration,
          calories: calories,
          state: state,
        );

    // 送信待ちの作成（月曜 10:00。届いている行には無い）
    final deadlift = createAt(
      'new-1',
      thisWeekAt(0, 10, 0),
      memo: 'デッドリフト 5セット',
      calories: 150,
    );
    final squatUpdate = testExerciseOutboxItem(
      'item-u',
      recordId: 'squat-m',
      operation: OutboxOperation.update,
      values: const {'memo': 'スクワット 5セット'},
    );
    final jogDelete = testExerciseOutboxItem(
      'item-d',
      recordId: 'jog-m',
      operation: OutboxOperation.delete,
    );
    final yogaFailed = testExerciseOutboxItem(
      'item-f',
      recordId: 'yoga-m',
      operation: OutboxOperation.update,
      state: OutboxState.failed,
      values: const {'duration': 50},
    );
    // 一覧に元の行が無い、送れなかった項目（届いている行に無い記録の変更）
    final orphan = testExerciseOutboxItem(
      'item-x',
      recordId: 'gone-1',
      operation: OutboxOperation.update,
      state: OutboxState.failed,
      values: const {'memo': 'ベンチプレス'},
    );
    // 数えない・出さない、ほかの種類（体重）の送信待ち
    final weightItem = testExerciseOutboxItem(
      'item-w',
      recordId: 'weight-1',
      kind: RecordKind.weight,
      values: const {'weight': 61.1},
    );

    Future<FakeRecordWriteService> pumpOutbox(
      WidgetTester tester,
      List<OutboxItem> items, {
      List<ExerciseRecord>? records,
      List<WorkoutAssignment>? plans,
      FakeExerciseRepository? repository,
      double textScale = 1.0,
      Size size = const Size(390, 2600),
      Brightness brightness = Brightness.light,
    }) async {
      final service = FakeRecordWriteService();
      await pumpExerciseScreen(
        tester,
        const ExerciseRecordScreen(),
        exercises: repository ?? exercises(records ?? [running, plank]),
        workouts: FakeWorkoutRepository(plans ?? [plan]),
        outbox: testOutbox(items),
        overrides: sheetOverrides(service),
        brightness: brightness,
        textScale: textScale,
        size: size,
      );
      return service;
    }

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(
          tester.element(find.byType(ExerciseRecordScreen)),
        );

    FakeOutboxQueue queueOf(WidgetTester tester) =>
        containerOf(tester).read(outboxQueueProvider.notifier)
            as FakeOutboxQueue;

    /// 一覧に並んだ行（運動の記録は記録の id、プランの完了は 'plan:' + 割り当ての id、
    /// 元の行が無い、送れなかった項目は 'outbox:' + 項目の id）
    List<String> listedIds(WidgetTester tester) => [
          for (final widget in tester.widgetList(find.byWidgetPredicate(
            (w) =>
                w is ExerciseRecordCard ||
                w is CompletedWorkoutCard ||
                w is OutboxFailedRow,
          )))
            switch (widget) {
              ExerciseRecordCard(:final record) => record.id,
              CompletedWorkoutCard(:final assignment) =>
                'plan:${assignment.id}',
              OutboxFailedRow(:final item) => 'outbox:${item.id}',
              _ => throw StateError('一覧の行ではありません: $widget'),
            },
        ];

    Finder cardOf(String id) => find.byWidgetPredicate(
          (w) => w is ExerciseRecordCard && w.record.id == id,
        );

    OutboxRowLabel? labelOf(WidgetTester tester, String id) =>
        tester.widget<ExerciseRecordCard>(cardOf(id)).label;

    final alertDialog = find.byType(AlertDialog);

    group('件数の知らせ', () {
      testWidgets('運動の送信待ち・送れなかった件数を「運動を記録」のすぐ上に出す（ほかの種類は数えない）',
          (tester) async {
        await pumpOutbox(
          tester,
          [deadlift, squatUpdate, jogDelete, yogaFailed, orphan, weightItem],
          records: [running, plank, squat, jog, yogaManual],
        );

        expect(find.text('送信待ち 3 件'), findsOneWidget);
        expect(find.text('今すぐ送る'), findsOneWidget);
        expect(find.text('送れなかった記録が 2 件あります'), findsOneWidget);

        final entry = tester.getRect(find.byType(RecordEntryButton));
        final notice = tester.getRect(find.byType(OutboxStatusNotice));
        final pending = tester.getRect(find.ancestor(
          of: find.text('送信待ち 3 件'),
          matching: find.byType(FcInlineNotice),
        ));
        // 一覧の上の余白（16）のすぐ下に知らせ、間を 12 空けて「運動を記録」
        expect(notice.top, 16);
        expect(notice.bottom, entry.top);
        expect(entry.top - pending.bottom, 12);
        expect(entry.bottom, lessThan(tester.getRect(segmented).top));
      });

      testWidgets('運動の送信待ちが無ければ出さず（高さ 0）、「運動を記録」の位置と間隔は今のまま', (tester) async {
        await pumpOutbox(tester, [weightItem]);

        expect(find.byType(FcInlineNotice), findsNothing);
        expect(tester.getSize(find.byType(OutboxStatusNotice)).height, 0);
        final entry = tester.getRect(find.byType(RecordEntryButton));
        expect(entry.top, 16);
        expect(tester.getRect(segmented).top - entry.bottom, 16);
      });
    });

    group('一覧の行', () {
      testWidgets('送信待ちの作成の行は、届いている行・プランの完了と日時の新しい順に混ざる（同じ日時は送信待ちを先に）',
          (tester) async {
        await pumpOutbox(tester, [
          deadlift, // 月曜 10:00
          createAt('new-2', running.recordedAt,
              type: 'walking'), // ランニングと同じ 18:20
        ]);

        // 月曜の 21:00 プランク → 18:20 送信待ち・ランニング → 10:00 送信待ち → 7:30 プランの完了
        expect(
          listedIds(tester),
          ['plank-1', 'new-2', 'run-1', 'new-1', 'plan:plan-1'],
        );
        expect(labelOf(tester, 'new-1'), OutboxRowLabel.pending);
        expect(labelOf(tester, 'new-2'), OutboxRowLabel.pending);
        expect(labelOf(tester, 'run-1'), isNull);
        // key は記録の id から作る（届いた行と同じ形）
        expect(
          tester.widget(cardOf('new-1')).key,
          const ValueKey('record-new-1'),
        );
      });

      testWidgets('一覧の期間の外の送信待ちの作成は出さない（今週・今月。全期間ならすべて出る）', (tester) async {
        final now = DateTime.now();
        final monday = thisWeekAt(0, 9, 0);
        final beforeWeek =
            DateTime(monday.year, monday.month, monday.day - 3, 9, 0);
        final thisMonth = DateTime(now.year, now.month, 1, 8, 0);
        final lastMonth = DateTime(now.year, now.month - 1, 10, 9, 0);
        await pumpOutbox(
          tester,
          [
            createAt('in-week', monday),
            createAt('before-week', beforeWeek),
            createAt('this-month', thisMonth),
            createAt('last-month', lastMonth),
          ],
          records: const [],
          plans: const [],
        );

        // 今週（今週の月曜から）
        final week = listedIds(tester);
        expect(week, contains('in-week'));
        expect(week, isNot(contains('before-week')));
        expect(week, isNot(contains('last-month')));
        expect(
          week.contains('this-month'),
          !thisMonth.isBefore(thisWeekAt(0, 0, 0)),
        );

        // 今月（選んだ月の初めから終わりまで）
        await tester.tap(find.text('今月'));
        await tester.pumpAndSettle();
        bool inMonth(DateTime at, DateTime month) =>
            at.year == month.year && at.month == month.month;
        final month = listedIds(tester);
        expect(month, contains('this-month'));
        expect(month, isNot(contains('last-month')));
        expect(month.contains('in-week'), inMonth(monday, now));
        expect(month.contains('before-week'), inMonth(beforeWeek, now));

        // 前の月
        await tester.tap(find.bySemanticsLabel('前の月'));
        await tester.pumpAndSettle();
        final previous = listedIds(tester);
        expect(previous, contains('last-month'));
        expect(previous, isNot(contains('this-month')));

        // 全期間
        await tester.tap(find.text('全期間'));
        await tester.pumpAndSettle();
        expect(
          listedIds(tester).toSet(),
          {'in-week', 'before-week', 'this-month', 'last-month'},
        );
      });

      testWidgets('種類の絞り込みに入らない送信待ちの作成は出さない', (tester) async {
        await pumpOutbox(
          tester,
          [
            createAt('new-cardio', thisWeekAt(0, 9, 0),
                type: 'cardio', memo: 'ジョギング'),
            createAt('new-strength', thisWeekAt(0, 8, 0), memo: 'ベンチプレス'),
          ],
          records: const [],
          plans: const [],
        );
        expect(listedIds(tester), ['new-cardio', 'new-strength']);

        await tester.tap(find.text('筋トレ').first);
        await tester.pumpAndSettle();
        expect(listedIds(tester), ['new-strength']);

        await tester.tap(find.text('有酸素').first);
        await tester.pumpAndSettle();
        expect(listedIds(tester), ['new-cardio']);
      });

      testWidgets('送れなかった作成の行は一覧の期間の外でも出す（送信待ちの作成は期間で絞ったまま。合計・カレンダーには入れない）',
          (tester) async {
        final now = DateTime.now();
        final monday = thisWeekAt(0, 9, 0);
        // 先週の日曜（既定の「今週」は月曜からなので期間の外）と、前の月
        final lastSunday =
            DateTime(monday.year, monday.month, monday.day - 1, 9, 0);
        final lastMonth = DateTime(now.year, now.month - 1, 10, 9, 0);
        await pumpOutbox(tester, [
          createAt('failed-sunday', lastSunday,
              memo: 'ベンチプレス', state: OutboxState.failed),
          createAt('pending-sunday', lastSunday, memo: 'ローイング'),
          createAt('failed-last-month', lastMonth,
              type: 'running', duration: 40, state: OutboxState.failed),
          createAt('pending-last-month', lastMonth, type: 'running'),
        ]);

        // 今週: 送れなかった作成の 2 件だけを、日時の新しい順のまま今週の行のあとに出す
        expect(listedIds(tester), [
          'plank-1',
          'run-1',
          'plan:plan-1',
          'failed-sunday',
          'failed-last-month',
        ]);
        expect(labelOf(tester, 'failed-sunday'), OutboxRowLabel.failed);
        expect(labelOf(tester, 'failed-last-month'), OutboxRowLabel.failed);
        // 件数の知らせに数えた 2 件の行がある
        expect(find.text('送れなかった記録が 2 件あります'), findsOneWidget);
        // 合計・週のカレンダーは届いている行とプランの完了だけ（合計 3回 / 筋トレ 2回 / 有酸素 1回。月曜だけ）
        expect(find.text('3回'), findsOneWidget);
        expect(find.text('2回'), findsOneWidget);
        expect(find.text('1回'), findsOneWidget);
        expect(
          tester
              .widget<ExerciseWeekCalendar>(find.byType(ExerciseWeekCalendar))
              .kindsByDay,
          {
            thisWeekAt(0, 0, 0): {ExerciseKind.strength, ExerciseKind.cardio},
          },
        );

        // 今月: 送れなかった作成は前の月のものも出す。送信待ちの作成は今月に入るものだけ
        await tester.tap(find.text('今月'));
        await tester.pumpAndSettle();
        bool inThisMonth(DateTime at) =>
            at.year == now.year && at.month == now.month;
        final month = listedIds(tester);
        expect(month, containsAll(['failed-sunday', 'failed-last-month']));
        expect(month, isNot(contains('pending-last-month')));
        expect(month.contains('pending-sunday'), inThisMonth(lastSunday));
        // 月のカレンダーに送れなかった作成の日の印を付けない
        final recordedDays = tester
            .widget<ExerciseMonthCalendar>(find.byType(ExerciseMonthCalendar))
            .recordedDays;
        expect(recordedDays, isNot(contains(recordDayOf(lastSunday))));
        expect(recordedDays, isNot(contains(recordDayOf(lastMonth))));
      });

      testWidgets('送れなかった作成の行は種類の絞り込みの外でも出す（送信待ちの作成は種類で絞ったまま。合計・カレンダーには入れない）',
          (tester) async {
        await pumpOutbox(tester, [
          createAt('failed-cardio', thisWeekAt(0, 9, 0),
              type: 'cardio', memo: 'ジョギング', state: OutboxState.failed),
          createAt('pending-cardio', thisWeekAt(0, 8, 0),
              type: 'running', duration: 20),
          createAt('failed-yoga', thisWeekAt(0, 7, 0),
              type: 'yoga', duration: 30, state: OutboxState.failed),
          createAt('pending-strength', thisWeekAt(0, 6, 0), memo: 'ベンチプレス'),
        ]);

        // 月曜 21:00 プランク → 18:20 ランニング → 9:00 → 8:00 → 7:30 プランの完了 → 7:00 → 6:00
        expect(listedIds(tester), [
          'plank-1',
          'run-1',
          'failed-cardio',
          'pending-cardio',
          'plan:plan-1',
          'failed-yoga',
          'pending-strength',
        ]);

        // 筋トレ: 有酸素・ヨガの送れなかった作成は残す。有酸素の送信待ちの作成・届いている行は消える
        await tester.tap(find.text('筋トレ').first);
        await tester.pumpAndSettle();
        expect(listedIds(tester), [
          'plank-1',
          'failed-cardio',
          'plan:plan-1',
          'failed-yoga',
          'pending-strength',
        ]);
        expect(labelOf(tester, 'failed-cardio'), OutboxRowLabel.failed);
        expect(labelOf(tester, 'failed-yoga'), OutboxRowLabel.failed);
        // 合計・週のカレンダーは届いている行とプランの完了だけ（ヨガの「その他」の印も付けない）
        expect(find.text('3回'), findsOneWidget);
        expect(find.text('2回'), findsOneWidget);
        expect(find.text('1回'), findsOneWidget);
        expect(
          tester
              .widget<ExerciseWeekCalendar>(find.byType(ExerciseWeekCalendar))
              .kindsByDay,
          {
            thisWeekAt(0, 0, 0): {ExerciseKind.strength, ExerciseKind.cardio},
          },
        );

        // 有酸素: 筋トレの送信待ちの作成・届いている行・プランの完了は消え、送れなかったヨガは残す
        await tester.tap(find.text('有酸素').first);
        await tester.pumpAndSettle();
        expect(listedIds(tester), [
          'run-1',
          'failed-cardio',
          'pending-cardio',
          'failed-yoga',
        ]);
      });

      testWidgets('種類の絞り込みの外の届いている行も、送れなかった変更・削除を重ねていれば出す（変更を送信待ちの行は絞ったまま）',
          (tester) async {
        await pumpOutbox(
          tester,
          [
            yogaFailed, // ヨガ（どちらにも入らない）の送れなかった変更
            testExerciseOutboxItem(
              'item-fd',
              recordId: 'jog-m',
              operation: OutboxOperation.delete,
              state: OutboxState.failed,
            ), // 有酸素の送れなかった削除
            testExerciseOutboxItem(
              'item-ru',
              recordId: 'run-1',
              operation: OutboxOperation.update,
              values: const {'memo': '6km 35分'},
            ), // 有酸素の変更を送信待ち
          ],
          records: [running, plank, squat, jog, yogaManual],
          plans: const [],
        );

        // 月曜 21:00 プランク → 20:00 スクワット → 19:00 ジョグ → 18:20 ランニング → 6:00 ヨガ
        expect(
          listedIds(tester),
          ['plank-1', 'squat-m', 'jog-m', 'run-1', 'yoga-m'],
        );
        expect(labelOf(tester, 'yoga-m'), OutboxRowLabel.failed);
        expect(labelOf(tester, 'jog-m'), OutboxRowLabel.failed);
        expect(labelOf(tester, 'run-1'), OutboxRowLabel.pendingUpdate);

        // 筋トレ: 有酸素の送れなかった削除・ヨガの送れなかった変更は残し、有酸素の変更を送信待ちの行は消える
        await tester.tap(find.text('筋トレ').first);
        await tester.pumpAndSettle();
        expect(
          listedIds(tester),
          ['plank-1', 'squat-m', 'jog-m', 'yoga-m'],
        );

        // 有酸素: ヨガの送れなかった変更は残す
        await tester.tap(find.text('有酸素').first);
        await tester.pumpAndSettle();
        expect(listedIds(tester), ['jog-m', 'run-1', 'yoga-m']);
      });

      testWidgets('合計・週のカレンダーに送信待ちを入れない（届いてから数える。削除を送信待ちの行も数えたまま）',
          (tester) async {
        // 水曜の送信待ちの作成（有酸素・500 kcal）と、届いている直接記録の削除の送信待ち
        await pumpOutbox(
          tester,
          [
            createAt('new-run', thisWeekAt(2, 9, 0),
                type: 'running', duration: 30, calories: 500),
            testExerciseOutboxItem(
              'item-del',
              recordId: 'squat-m',
              operation: OutboxOperation.delete,
            ),
          ],
          records: [running, plank, squat],
        );

        expect(listedIds(tester), contains('new-run'));
        expect(labelOf(tester, 'squat-m'), OutboxRowLabel.pendingDelete);
        // 届いている分だけ: 合計 4回 / 筋トレ 3回（プランク・スクワット・プランの完了）/ 有酸素 1回 /
        // 800 kcal（入力があった3件）
        expect(find.text('4回'), findsOneWidget);
        expect(find.text('3回'), findsOneWidget);
        expect(find.text('1回'), findsOneWidget);
        expect(find.text('入力があった3件の合計'), findsOneWidget);
        expect(find.text('800 kcal'), findsOneWidget);
        // 週のカレンダーは月曜だけ（水曜に印を付けない）
        final week = tester.widget<ExerciseWeekCalendar>(
          find.byType(ExerciseWeekCalendar),
        );
        expect(week.kindsByDay, {
          thisWeekAt(0, 0, 0): {ExerciseKind.strength, ExerciseKind.cardio},
        });
      });

      testWidgets('月のカレンダーにも送信待ちを入れない', (tester) async {
        final now = DateTime.now();
        await pumpOutbox(
          tester,
          [createAt('new-3', DateTime(now.year, now.month, 3, 9, 0))],
          records: [
            testExercise('m1', 'running', DateTime(now.year, now.month, 1, 7),
                duration: 30),
          ],
          plans: const [],
        );

        await tester.tap(find.text('今月'));
        await tester.pumpAndSettle();
        expect(listedIds(tester), ['new-3', 'm1']);
        final month = tester.widget<ExerciseMonthCalendar>(
          find.byType(ExerciseMonthCalendar),
        );
        expect(month.recordedDays, {DateTime(now.year, now.month, 1)});
        expect(find.text('1回'), findsNWidgets(2)); // 合計 1回・有酸素 1回
      });

      testWidgets('ラベルは補足の行の先頭に文字とアイコンで出し、読み上げの最後に足す', (tester) async {
        final handle = tester.ensureSemantics();
        await pumpOutbox(
          tester,
          [deadlift, squatUpdate, jogDelete, yogaFailed],
          records: [squat, jog, yogaManual],
          plans: const [],
        );

        final expected = {
          'new-1': OutboxRowLabel.pending,
          'squat-m': OutboxRowLabel.pendingUpdate,
          'jog-m': OutboxRowLabel.pendingDelete,
          'yoga-m': OutboxRowLabel.failed,
        };
        for (final MapEntry(key: id, value: label) in expected.entries) {
          expect(labelOf(tester, id), label, reason: id);
          final status = find.descendant(
            of: cardOf(id),
            matching: find.byType(OutboxRowStatusLabel),
          );
          expect(status, findsOneWidget, reason: id);
          expect(
            find.descendant(
                of: status, matching: find.textContaining(label.text)),
            findsOneWidget,
            reason: id,
          );
          expect(
            find.descendant(of: status, matching: find.byType(Icon)),
            findsOneWidget,
            reason: id,
          );
        }

        String at(DateTime date) => recordDateTimeLabel(date);
        final spoken = {
          '筋トレ、${at(thisWeekAt(0, 10, 0))}、デッドリフト 5セット、消費 150 kcal。送信待ち。編集する':
              true,
          '筋トレ、${at(squat.recordedAt)}、スクワット 5セット、消費 200 kcal。変更を送信待ち。編集する':
              true,
          '有酸素、${at(jog.recordedAt)}、ランニング · 30分。削除を送信待ち': false,
          'ヨガ、${at(yogaManual.recordedAt)}、ヨガ · 50分。送れませんでした': true,
        };
        for (final MapEntry(key: label, value: tappable) in spoken.entries) {
          expect(
            tester.getSemantics(find.bySemanticsLabel(label)),
            isSemantics(
              label: label,
              isButton: tappable,
              hasTapAction: tappable,
            ),
            reason: label,
          );
        }
        // 「編集する」は送信待ち・変更を送信待ちの 2 枚だけ
        expect(find.bySemanticsLabel(RegExp('編集する')), findsNWidgets(2));

        // 削除を送信待ちの行は押せない（矢印も出さない）。ほかの 3 枚は押せる
        expect(
          find.descendant(
              of: cardOf('jog-m'), matching: find.byType(FcPressable)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: cardOf('jog-m'),
            matching: find.byIcon(LucideIcons.chevronRight),
          ),
          findsNothing,
        );
        for (final id in ['new-1', 'squat-m', 'yoga-m']) {
          expect(
            find.descendant(
              of: cardOf(id),
              matching: find.byIcon(LucideIcons.chevronRight),
            ),
            findsOneWidget,
            reason: id,
          );
        }
        handle.dispose();
      });

      testWidgets('届いた行と同じ id の送信待ちの作成は二重に出さない（届いた行に重ねて「送信待ち」）',
          (tester) async {
        // 前の試行は届いていた（結果が分からないまま送り直し待ち）: 届いている行と同じ id
        final delivered = testExercise(
          'new-1',
          'strength_training',
          thisWeekAt(0, 10, 0),
          memo: 'デッドリフト 5セット',
          calories: 150,
          source: 'manual',
        );
        await pumpOutbox(tester, [deadlift],
            records: [running, plank, delivered]);

        expect(cardOf('new-1'), findsOneWidget);
        expect(
          listedIds(tester),
          ['plank-1', 'run-1', 'new-1', 'plan:plan-1'],
        );
        expect(labelOf(tester, 'new-1'), OutboxRowLabel.pending);
      });

      testWidgets('届いたら（キューから消え、一覧に届いた行が来たら）ラベルが消え、同じ key のまま', (tester) async {
        final repository = exercises([running, plank]);
        await pumpOutbox(tester, [deadlift], repository: repository);
        expect(
          tester.widget(cardOf('new-1')).key,
          const ValueKey('record-new-1'),
        );

        repository.records.add(testExercise(
          'new-1',
          'strength_training',
          thisWeekAt(0, 10, 0),
          memo: 'デッドリフト 5セット',
          calories: 150,
          source: 'manual',
        ));
        queueOf(tester).replace(testOutbox(const []));
        containerOf(tester).invalidate(exerciseRecordsProvider);
        await tester.pumpAndSettle();

        expect(cardOf('new-1'), findsOneWidget);
        expect(labelOf(tester, 'new-1'), isNull);
        expect(
          tester.widget(cardOf('new-1')).key,
          const ValueKey('record-new-1'),
        );
        expect(find.byType(FcInlineNotice), findsNothing);
      });
    });

    group('押したとき', () {
      testWidgets('送信待ちの作成の行: その値で「運動の記録を編集」が開く', (tester) async {
        await pumpOutbox(tester, [deadlift]);

        await tester.tap(find.text('デッドリフト 5セット'));
        await tester.pumpAndSettle();

        expect(find.text('運動の記録を編集'), findsOneWidget);
        final editing = tester.widget<ExerciseRecordSheet>(sheet).editing!;
        expect(editing.id, 'new-1');
        expect(editing.memo, 'デッドリフト 5セット');
        expect(editing.calories, 150);
        expect(editing.source, 'manual');
        expect(textOf(tester, sheetField('内容')), 'デッドリフト 5セット');
        expect(textOf(tester, sheetField('消費カロリー')), '150');
        expect(find.text('この記録を削除'), findsOneWidget);
      });

      testWidgets('変更を送信待ちの行: 送信待ちの値を重ねた記録で編集のシートが開く', (tester) async {
        await pumpOutbox(tester, [squatUpdate], records: [squat]);

        await tester.tap(find.text('スクワット 5セット'));
        await tester.pumpAndSettle();

        final editing = tester.widget<ExerciseRecordSheet>(sheet).editing!;
        expect(editing.id, 'squat-m');
        expect(editing.memo, 'スクワット 5セット');
        expect(editing.duration, 20);
        expect(textOf(tester, sheetField('内容')), 'スクワット 5セット');
      });

      testWidgets('削除を送信待ちの行: 押しても何も開かない', (tester) async {
        final service = await pumpOutbox(tester, [jogDelete], records: [jog]);

        await tester.tap(find.text('ランニング · 30分'));
        await tester.pumpAndSettle();

        expect(sheet, findsNothing);
        expect(alertDialog, findsNothing);
        expect(service.log, isEmpty);
      });

      testWidgets('送れなかった行: ダイアログ。「直して送る」で、送信待ちの値を重ねた記録の編集のシートが開く',
          (tester) async {
        await pumpOutbox(tester, [yogaFailed], records: [yogaManual]);

        await tester.tap(find.text('ヨガ · 50分'));
        await tester.pumpAndSettle();

        expect(alertDialog, findsOneWidget);
        expect(
          find.descendant(of: alertDialog, matching: find.text('送れませんでした')),
          findsOneWidget,
        );
        expect(find.text('この内容では送れませんでした。'), findsOneWidget);
        expect(find.text('消す'), findsOneWidget);
        expect(find.text('閉じる'), findsOneWidget);

        await tester.tap(find.text('直して送る'));
        await tester.pumpAndSettle();

        expect(alertDialog, findsNothing);
        expect(find.text('運動の記録を編集'), findsOneWidget);
        final editing = tester.widget<ExerciseRecordSheet>(sheet).editing!;
        expect(editing.id, 'yoga-m');
        expect(editing.duration, 50);
      });

      testWidgets('元の行が無い、送れなかった項目: 一覧の先頭。押すとダイアログ（「直して送る」は出さない）。「消す」でキューから消す',
          (tester) async {
        final handle = tester.ensureSemantics();
        await pumpOutbox(tester, [deadlift, orphan]);

        expect(
          listedIds(tester),
          ['outbox:item-x', 'plank-1', 'run-1', 'new-1', 'plan:plan-1'],
        );
        final row = find.byType(OutboxFailedRow);
        expect(
          find.ancestor(of: row, matching: find.byType(FcRowsCard)),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(find.bySemanticsLabel('運動の記録の変更、送れませんでした')),
          isSemantics(isButton: true, hasTapAction: true),
        );
        expect(
          tester
              .getSize(
                  find.descendant(of: row, matching: find.byType(FcPressable)))
              .height,
          greaterThanOrEqualTo(44),
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(alertDialog, findsOneWidget);
        expect(find.text('この内容では送れませんでした。'), findsOneWidget);
        expect(find.text('直して送る'), findsNothing);

        await tester.tap(find.text('消す'));
        await tester.pumpAndSettle();
        expect(queueOf(tester).discarded, ['item-x']);
        expect(row, findsNothing);
        expect(sheet, findsNothing);
        handle.dispose();
      });
    });

    group('読み込みの失敗・記録なし', () {
      testWidgets('一覧の読み込みに失敗しても送信待ちの行は出す（元の行が無い項目 → 送信待ちの作成の行 → 失敗の表示）',
          (tester) async {
        final repository = FakeExerciseRepository(
          [running, squat],
          failWith: Exception('boom'),
        );
        await pumpOutbox(
          tester,
          [deadlift, squatUpdate, orphan],
          repository: repository,
        );

        expect(find.text('読み込めませんでした'), findsOneWidget);
        // 届いている行が読めないので、その変更（squat-m）は出さない
        expect(listedIds(tester), ['outbox:item-x', 'new-1']);
        final failedRow = tester.getRect(find.byType(OutboxFailedRow));
        final pendingCard = tester.getRect(cardOf('new-1'));
        final error = tester.getRect(find.byType(FcStateMessage));
        expect(failedRow.bottom, lessThan(pendingCard.top));
        expect(pendingCard.bottom, lessThan(error.top));
        expect(find.byType(FcStatList), findsNothing);
        expect(find.text('送信待ち 2 件'), findsOneWidget);

        // 再試行で届いている行が来たら、送信待ちを重ねて日時の順に混ぜる
        repository.failWith = null;
        await tester.tap(find.text('再試行').first);
        await tester.pumpAndSettle();
        expect(find.text('読み込めませんでした'), findsNothing);
        expect(
          listedIds(tester),
          ['outbox:item-x', 'squat-m', 'run-1', 'new-1', 'plan:plan-1'],
        );
        expect(labelOf(tester, 'squat-m'), OutboxRowLabel.pendingUpdate);
      });

      testWidgets('記録が 1 件も無くても、送信待ちの行があれば空の状態の代わりに行を出す', (tester) async {
        await pumpOutbox(tester, [deadlift],
            records: const [], plans: const []);

        expect(listedIds(tester), ['new-1']);
        expect(find.text('まだ記録がありません'), findsNothing);
        expect(find.text('記録する'), findsNothing);

        // 種類の絞り込みで空になったら、絞り込みのせいだと伝える（送信待ちの行も記録に数える）
        await tester.tap(find.text('有酸素').first);
        await tester.pumpAndSettle();
        expect(find.text('この種類の記録はありません'), findsOneWidget);
        expect(find.text('まだ記録がありません'), findsNothing);
      });

      testWidgets('元の行が無い、送れなかった項目だけでも、空の状態の代わりに行を出す', (tester) async {
        await pumpOutbox(tester, [orphan], records: const [], plans: const []);

        expect(listedIds(tester), ['outbox:item-x']);
        expect(find.byType(FcStateMessage), findsNothing);
      });
    });

    for (final brightness in Brightness.values) {
      testWidgets(
          '文字 2.0・幅 320（${brightness.name}）: 知らせ・ラベルの行・元の行が無い項目があふれず、押せる大きさは 44 以上',
          (tester) async {
        await pumpOutbox(
          tester,
          [orphan, deadlift, squatUpdate, jogDelete, yogaFailed],
          records: [squat, jog, yogaManual],
          plans: const [],
          textScale: 2.0,
          size: const Size(320, 7000),
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('送信待ち 3 件'), findsOneWidget);

        for (final id in ['new-1', 'squat-m', 'jog-m', 'yoga-m']) {
          expect(tester.getRect(cardOf(id)).right, lessThanOrEqualTo(320 - 16),
              reason: id);
        }
        for (final id in ['new-1', 'squat-m', 'yoga-m']) {
          expect(
            tester
                .getSize(find.descendant(
                  of: cardOf(id),
                  matching: find.byType(FcPressable),
                ))
                .height,
            greaterThanOrEqualTo(44),
            reason: id,
          );
        }
        for (final text in tester.widgetList<Text>(find.descendant(
          of: find.byType(OutboxRowStatusLabel),
          matching: find.byType(Text),
        ))) {
          expect(text.maxLines, isNull);
          expect(text.overflow, isNot(TextOverflow.ellipsis));
        }
      });
    }
  });
}

/// 今週の範囲の文字（「9/28〜10/4」）
String recordRange() {
  final monday = thisWeekAt(0, 0, 0);
  final sunday = thisWeekAt(6, 0, 0);
  return '${monday.month}/${monday.day}〜${sunday.month}/${sunday.day}';
}
