import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:pocket_buddy/features/auth/providers/current_user_provider.dart';
import 'package:pocket_buddy/features/meal_records/presentation/screens/meal_record_screen.dart';
import 'package:pocket_buddy/features/meal_records/presentation/widgets/meal_card.dart';
import 'package:pocket_buddy/features/meal_records/presentation/widgets/meal_summary_card.dart';
import 'package:pocket_buddy/features/meal_records/presentation/widgets/meal_week_calendar.dart';
import 'package:pocket_buddy/features/meal_records/presentation/widgets/record_month_card.dart';
import 'package:pocket_buddy/features/quick_record/data/record_photo_storage.dart';
import 'package:pocket_buddy/features/quick_record/models/record_drafts.dart';
import 'package:pocket_buddy/features/quick_record/presentation/meal_record_sheet.dart';
import 'package:pocket_buddy/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:pocket_buddy/features/quick_record/providers/record_write_service.dart';
import 'package:pocket_buddy/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:pocket_buddy/shared/widgets/fc/fc.dart';

import '../../../quick_record/fakes.dart';
import '../meal_test_support.dart';

/// 記録のシートが使うプロバイダー（書き込みは [service] に、写真は偽物、担当トレーナーはいる、AI は使えない）
List<Override> _sheetOverrides(FakeRecordWriteService service) => [
      recordWriteServiceProvider.overrideWithValue(service),
      recordPhotoStorageProvider.overrideWithValue(FakeRecordPhotoStorage()),
      currentTrainerIdProvider.overrideWithValue('trainer-1'),
      aiFeaturesEnabledProvider.overrideWith((ref) async => false),
    ];

Finder get _sheet => find.byType(MealRecordSheet);

/// シートの入力欄（見出しで探す）
Finder _sheetField(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is FcTextField && w.label == label),
      matching: find.byType(TextField),
    );

void main() {
  final lunch = testMeal(
    'lunch-1',
    'lunch',
    todayAt(12, 30),
    notes: '鶏むね肉のグリル定食',
    calories: 640,
    protein: 38,
    fat: 18,
    carbs: 82,
    estimatedByAi: true,
  );
  final breakfast = testMeal(
    'breakfast-1',
    'breakfast',
    todayAt(8, 10),
    notes: 'ごはん・卵・ヨーグルト',
  );
  final now = DateTime.now();
  final old = testMeal(
    'old-1',
    'dinner',
    DateTime(now.year, now.month, now.day - 40, 19, 0),
    notes: '40日前の夕食',
  );

  group('MealRecordScreen', () {
    testWidgets('上から 期間 → 今日の食事 → 今週の記録 → 月 → 記録一覧 → 食事カード の順に出る',
        (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch, breakfast]),
      );

      for (final label in ['今日', '今週', '今月', '全期間']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.text('今日の食事'), findsOneWidget);
      expect(find.text('今週の記録'), findsOneWidget);
      expect(find.text('記録一覧'), findsOneWidget);
      expect(find.byType(MealSummaryCard), findsOneWidget);
      expect(find.byType(MealWeekCard), findsOneWidget);
      expect(find.byType(RecordMonthCard), findsOneWidget);
      expect(find.byType(MealCard), findsNWidgets(2));

      // 縦の並び
      double top(Finder finder) => tester.getTopLeft(finder).dy;
      expect(top(find.byType(MealSummaryCard)),
          lessThan(top(find.byType(MealWeekCard))));
      expect(top(find.byType(MealWeekCard)),
          lessThan(top(find.byType(RecordMonthCard))));
      expect(
          top(find.byType(RecordMonthCard)), lessThan(top(find.text('記録一覧'))));
      expect(
          top(find.text('記録一覧')), lessThan(top(find.byType(MealCard).first)));
    });

    testWidgets('今日の食事: 朝食・昼食は記録あり（時刻つき）、夕食・間食は未記録', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch, breakfast]),
      );

      final card = find.byType(MealSummaryCard);
      expect(
        find.descendant(of: card, matching: find.text('8:10')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('12:30')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('未記録')),
        findsNWidgets(2),
      );
    });

    testWidgets('食事カード: AI の推定は「推定」と明記し、推定が無い食事は推定の行が無い', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch, breakfast]),
      );

      expect(
        find.text('推定 640 kcal · たんぱく質 38 g · 脂質 18 g · 炭水化物 82 g'),
        findsOneWidget,
      );
      expect(find.textContaining('推定'), findsOneWidget);
      expect(find.text('鶏むね肉のグリル定食'), findsOneWidget);
      expect(find.text('ごはん・卵・ヨーグルト'), findsOneWidget);
    });

    testWidgets('一覧は新しい順', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([breakfast, lunch]),
      );

      final cards = tester.widgetList<MealCard>(find.byType(MealCard)).toList();
      expect(cards.map((c) => c.record.id), ['lunch-1', 'breakfast-1']);
    });

    testWidgets('期間を「全期間」に切り替えると、古い記録も一覧に出る', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch, old]),
      );

      expect(find.text('40日前の夕食'), findsNothing);
      await tester.tap(find.text('全期間'));
      await tester.pumpAndSettle();
      expect(find.text('40日前の夕食'), findsOneWidget);
      expect(find.text('鶏むね肉のグリル定食'), findsOneWidget);

      // 今日の食事・今週・月の 3 枚は期間を替えても残る
      expect(find.byType(MealSummaryCard), findsOneWidget);
      expect(find.byType(MealWeekCard), findsOneWidget);
      expect(find.byType(RecordMonthCard), findsOneWidget);
    });

    testWidgets('期間の選択は選択中の状態が伝わる（Semantics selected）', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch]),
      );
      final handle = tester.ensureSemantics();
      expect(
        tester.getSemantics(find.bySemanticsLabel('今日')),
        isSemantics(isSelected: true, isButton: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('今週')),
        isSemantics(isSelected: false, isButton: true),
      );
      handle.dispose();
    });

    testWidgets('月カードの前の月を押すと月が替わり、「今月」の一覧もその月になる', (tester) async {
      final lastMonthRecord = testMeal(
        'last-month',
        'lunch',
        DateTime(now.year, now.month - 1, 10, 12, 0),
        notes: '先月の昼食',
      );
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch, lastMonthRecord]),
      );

      await tester.tap(find.text('今月'));
      await tester.pumpAndSettle();
      expect(find.text('先月の昼食'), findsNothing);

      await tester.tap(find.bySemanticsLabel('前の月'));
      await tester.pumpAndSettle();
      expect(find.text('先月の昼食'), findsOneWidget);
      expect(find.text('鶏むね肉のグリル定食'), findsNothing);

      // 次の月へ戻る
      await tester.tap(find.bySemanticsLabel('次の月'));
      await tester.pumpAndSettle();
      expect(find.text('先月の昼食'), findsNothing);
      expect(find.text('鶏むね肉のグリル定食'), findsOneWidget);
    });

    testWidgets('記録が無いときは「まだ記録がありません」と「食事を記録すると、ここに記録が並びます。」', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository(const []),
      );

      expect(find.text('まだ記録がありません'), findsOneWidget);
      expect(find.text('食事を記録すると、ここに記録が並びます。'), findsOneWidget);
      // メッセージへの入口とタグの書き方の案内は無くした
      expect(find.textContaining('メッセージ'), findsNothing);
      expect(find.textContaining('#食事'), findsNothing);
      expect(find.byIcon(LucideIcons.messageCircle), findsNothing);
      expect(find.byType(MealCard), findsNothing);
      // 今日の食事は 4 区分とも未記録
      expect(find.text('未記録'), findsNWidgets(4));
    });

    group('空の状態の「記録する」', () {
      testWidgets('「記録する」（plus）を押すと、作成の記録のシートが開く', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository(const []),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        final action = find.descendant(
          of: find.byType(FcStateMessage),
          matching: find.text('記録する'),
        );
        expect(action, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(FcStateMessage),
            matching: find.byIcon(LucideIcons.plus),
          ),
          findsOneWidget,
        );
        // 右下の「食事を記録」も出ている
        expect(find.byType(RecordEntryButton), findsOneWidget);

        await tester.tap(action);
        await tester.pumpAndSettle();

        expect(_sheet, findsOneWidget);
        expect(tester.widget<MealRecordSheet>(_sheet).editing, isNull);
        expect(find.text('食事を記録'), findsWidgets);
      });

      testWidgets('記録があるときは「記録する」を出さない', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch]),
        );

        expect(find.text('まだ記録がありません'), findsNothing);
        expect(find.text('記録する'), findsNothing);
        expect(find.text('メッセージから記録する'), findsNothing);
      });
    });

    group('「食事を記録」（入口）', () {
      testWidgets('右下に浮かぶピルの「＋ 食事を記録」（一覧の外）。押すと作成のシートが開く', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch]),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        final entry = find.byType(RecordEntryButton);
        expect(entry, findsOneWidget);
        expect(tester.widget<RecordEntryButton>(entry).kind, RecordKind.meal);
        expect(
          find.descendant(of: entry, matching: find.text('食事を記録')),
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

        expect(_sheet, findsOneWidget);
        expect(tester.widget<MealRecordSheet>(_sheet).editing, isNull);
        expect(find.text('記録する'), findsOneWidget);
      });

      testWidgets('シートで記録すると、閉じてタブに「記録しました」', (tester) async {
        final service = FakeRecordWriteService();
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch]),
          overrides: _sheetOverrides(service),
        );

        await tester.tap(find.byType(RecordEntryButton));
        await tester.pumpAndSettle();
        await tester.enterText(_sheetField('内容'), '鮭とごはん');
        await tester.tap(find.text('記録する'));
        await tester.pumpAndSettle();

        final call = service.createMealCalls.single;
        expect(call.draft.content, '鮭とごはん');
        expect(call.imagePaths, isEmpty);
        expect(call.recordedAt, isNull);
        expect(_sheet, findsNothing);
        expect(find.text('記録しました'), findsOneWidget);
      });
    });

    group('記録一覧（直接記録した行だけ編集できる）', () {
      final manual = testMeal(
        'manual-1',
        'dinner',
        todayAt(0, 30),
        notes: '鮭の塩焼き',
        images: const ['user-1/photo-1.jpg'],
        source: 'manual',
      );

      testWidgets('直接記録の行だけ右に矢印。メッセージの行は「メッセージから」で押せない', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch, manual]),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        MealCard cardOf(String id) => tester
            .widgetList<MealCard>(
              find.byType(MealCard),
            )
            .singleWhere((card) => card.record.id == id);
        expect(cardOf('manual-1').editable, isTrue);
        expect(cardOf('lunch-1').editable, isFalse);
        expect(
          find.descendant(
            of: find.byType(MealCard),
            matching: find.byIcon(LucideIcons.chevronRight),
          ),
          findsOneWidget,
        );
        expect(find.text('メッセージから'), findsOneWidget);

        // メッセージの行を押しても何も開かない
        await tester.tap(find.text('鶏むね肉のグリル定食'));
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
      });

      testWidgets('直接記録の行を押すと「食事の記録を編集」が開き、元の値と写真が入っている。保存で閉じて「保存しました」',
          (tester) async {
        final service = FakeRecordWriteService();
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch, manual]),
          overrides: _sheetOverrides(service),
        );

        await tester.tap(find.text('鮭の塩焼き'));
        await tester.pumpAndSettle();

        expect(find.text('食事の記録を編集'), findsOneWidget);
        expect(tester.widget<MealRecordSheet>(_sheet).editing, same(manual));
        expect(
          tester.widget<TextField>(_sheetField('内容')).controller!.text,
          '鮭の塩焼き',
        );
        expect(find.bySemanticsLabel('写真 1 を削除'), findsOneWidget);
        expect(find.text('この記録を削除'), findsOneWidget);

        await tester.enterText(_sheetField('内容'), '鮭の塩焼き定食');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();

        final call = service.updateMealCalls.single;
        expect(call.original, same(manual));
        expect(call.draft, MealDraft(mealType: 'dinner', content: '鮭の塩焼き定食'));
        expect(call.imagePaths, ['user-1/photo-1.jpg']);
        expect(_sheet, findsNothing);
        expect(find.text('保存しました'), findsOneWidget);
      });
    });

    testWidgets('読み込みに失敗したときは失敗を伝えて再試行できる（例外の文字は出さない）', (tester) async {
      final repository =
          FakeMealRepository([lunch], failWith: Exception('boom'));
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: repository,
      );

      expect(find.text('読み込めませんでした'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
      // 今日の食事も「未記録」とは見せない
      expect(find.text('今日の食事を読み込めませんでした'), findsOneWidget);

      repository.failWith = null;
      await tester.tap(find.text('再試行').first);
      await tester.pumpAndSettle();
      expect(find.text('鶏むね肉のグリル定食'), findsOneWidget);
    });

    testWidgets('読み込み中はスケルトンで配置を保ち、「未記録」とは見せない', (tester) async {
      final repository = FakeMealRepository([lunch])..gate = Completer<void>();
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: repository,
      );

      expect(find.byType(FcSkeleton), findsWidgets);
      expect(find.byType(MealCard), findsNothing);
      expect(find.text('未記録'), findsNothing);
      expect(find.text('まだ記録がありません'), findsNothing);
      // 見出しと期間の切り替えは出ている
      expect(find.text('今日の食事'), findsOneWidget);
      expect(find.text('記録一覧'), findsOneWidget);

      repository.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(MealCard), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('文字 1.35 倍（${brightness.name}）でもはみ出さない', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch, breakfast]),
          brightness: brightness,
          textScale: 1.35,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('今日の食事'), findsOneWidget);
        expect(find.byType(MealCard), findsNWidgets(2));
      });
    }

    testWidgets('幅 320 × 文字 1.35 倍でもはみ出さない', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([lunch, breakfast]),
        textScale: 1.35,
        size: const Size(320, 3200),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
