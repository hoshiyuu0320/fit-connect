import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:pocket_buddy/features/auth/providers/current_user_provider.dart';
import 'package:pocket_buddy/features/exercise_records/models/exercise_record_model.dart';
import 'package:pocket_buddy/features/exercise_records/presentation/screens/exercise_record_screen.dart';
import 'package:pocket_buddy/features/exercise_records/presentation/widgets/completed_workout_card.dart';
import 'package:pocket_buddy/features/exercise_records/presentation/widgets/exercise_kind.dart';
import 'package:pocket_buddy/features/exercise_records/presentation/widgets/exercise_month_calendar.dart';
import 'package:pocket_buddy/features/exercise_records/presentation/widgets/exercise_record_card.dart';
import 'package:pocket_buddy/features/exercise_records/presentation/widgets/exercise_week_calendar.dart';
import 'package:pocket_buddy/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:pocket_buddy/features/quick_record/models/record_drafts.dart';
import 'package:pocket_buddy/features/quick_record/presentation/exercise_record_sheet.dart';
import 'package:pocket_buddy/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:pocket_buddy/features/quick_record/providers/record_write_service.dart';
import 'package:pocket_buddy/shared/widgets/fc/fc.dart';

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
    testWidgets(
        '上から 期間（今週/今月/全期間）→ 種類 → 今週の記録 → 合計 → 記録一覧 → カード（「運動を記録」は右下に浮かぶ）',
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
      // 「運動を記録」は一覧の先頭ではなく、右下に浮かぶ
      expect(top(segmented), lessThan(top(find.byType(RecordEntryButton))));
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
        // 右下の「運動を記録」も出ている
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
    testWidgets('右下に浮かぶピルの「＋ 運動を記録」（一覧の外）。押すと作成のシートが開く', (tester) async {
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
      // 一覧の中ではなく、上に重ねる（スクロールしても流れない）
      expect(
        find.descendant(of: find.byType(ListView), matching: entry),
        findsNothing,
      );
      // 右は画面の余白 20、下はナビが無いので 16（画面 390 × 2600）
      final rect = tester.getRect(entry);
      expect(rect.right, 390 - 20);
      expect(rect.bottom, 2600 - 16);
      expect(rect.height, 52);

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

        // 幅 360 未満は右 16。文言は 1 行のまま画面に収まる
        final entry = tester.getRect(find.byType(RecordEntryButton));
        expect(entry.right, 320 - 16);
        expect(entry.left, greaterThanOrEqualTo(16));
        expect(entry.height, 52);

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
}

/// 今週の範囲の文字（「9/28〜10/4」）
String recordRange() {
  final monday = thisWeekAt(0, 0, 0);
  final sunday = thisWeekAt(6, 0, 0);
  return '${monday.month}/${monday.day}〜${sunday.month}/${sunday.day}';
}
