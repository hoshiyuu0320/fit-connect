import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/screens/meal_record_screen.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_card.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_summary_card.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_week_calendar.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_month_card.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_dialog.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/meal_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/storage_image.dart';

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

// ============================================
// 送信キュー（キューの状態は FakeOutboxQueue の決まった OutboxSnapshot。端末の写真はテストの一時ファイル）
// ============================================

const _uid = 'user-1';

/// 1×1 の PNG（端末の写真のコピーにする本物のファイル）
const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0x7A, 0x5E, 0xAB, 0x3F, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

/// 送信キューの写真のフォルダ（テストの一時フォルダ）
late Directory _photoDir;

/// まだ端末にしかない写真（photoId・上げる先・端末のコピー）
const _localPhotoId = 'pending-photo-1';
const _localPhotoPath = '$_uid/$_localPhotoId.jpg';
File get _localPhotoFile => File('${_photoDir.path}/$_localPhotoId.jpg');

/// 食事の項目（既定は待ちの作成。押した時刻は今日の 0:05）
OutboxItem _mealItem(
  String id, {
  required String recordId,
  OutboxOperation operation = OutboxOperation.create,
  OutboxState state = OutboxState.pending,
  RecordKind kind = RecordKind.meal,
  Map<String, Object?>? values,
  DateTime? recordedAt,
  DateTime? pressedAt,
  List<OutboxPhoto>? photos,
  String reason = OutboxFailureReason.rejected,
}) {
  final pressed = pressedAt ?? todayAt(0, 5);
  return OutboxItem(
    id: id,
    uid: _uid,
    clientId: 'client-1',
    kind: kind,
    operation: operation,
    recordId: recordId,
    values: values ??
        switch (operation) {
          OutboxOperation.create => const {
              'meal_type': 'dinner',
              'notes': '鮭の塩焼き',
            },
          OutboxOperation.update => const {'notes': '鮭の塩焼き定食'},
          OutboxOperation.delete => const {},
        },
    recordedAt: recordedAt,
    pressedAt: pressed,
    photos: photos,
    state: state,
    attempts: state == OutboxState.pending ? 0 : 1,
    lastReason: state == OutboxState.failed ? reason : null,
    queuedAt: pressed,
  );
}

/// 項目 [items] を持つ送信キュー（読み込み済み。写真のフォルダはテストの一時フォルダ）
FakeOutboxQueue _queue(List<OutboxItem> items) => FakeOutboxQueue(
      OutboxSnapshot(
        uid: _uid,
        items: items,
        photoDirectory: _photoDir.path,
        loaded: true,
      ),
    );

/// 記録 [id] の食事カード（key は記録の id）
Finder _card(String id) => find.byKey(ValueKey(id));

/// 記録 [id] の食事カードの中の、ラベル [label]
Finder _statusLabelIn(String id, OutboxRowLabel label) => find.descendant(
      of: _card(id),
      matching: find.byWidgetPredicate(
        (w) => w is OutboxRowStatusLabel && w.label == label,
      ),
    );

/// 一覧の食事カードの記録の id（上から）
List<String> _cardIds(WidgetTester tester) => tester
    .widgetList<MealCard>(find.byType(MealCard))
    .map((card) => card.record.id)
    .toList();

/// 端末のファイル [file] を出す Image
Finder _fileImageOf(File file) => find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is FileImage &&
          (w.image as FileImage).file.path == file.path,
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
        // 上の「食事を記録」も出ている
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
      testWidgets('期間の切り替えの上に、横幅いっぱいの「食事を記録」。押すと作成のシートが開く', (tester) async {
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
        final rect = tester.getRect(entry);
        expect(rect.bottom, lessThan(tester.getRect(find.text('今週')).top));
        expect(rect.left, 20);
        expect(rect.width, 350);
        expect(rect.height, greaterThanOrEqualTo(44));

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

  group('MealRecordScreen（送信キュー）', () {
    setUpAll(() {
      _photoDir =
          Directory.systemTemp.createTempSync('meal_record_screen_test');
      _localPhotoFile.writeAsBytesSync(_png);
    });
    tearDownAll(() => _photoDir.deleteSync(recursive: true));

    final lunch = testMeal(
      'lunch-1',
      'lunch',
      todayAt(12, 30),
      notes: '鶏むね肉のグリル定食',
    );
    final breakfast = testMeal(
      'breakfast-1',
      'breakfast',
      todayAt(8, 10),
      notes: 'ごはん・卵・ヨーグルト',
    );
    // 直接記録の行（送信待ちの編集・削除・送れなかった編集を重ねる）
    final toUpdate = testMeal(
      'manual-update',
      'lunch',
      todayAt(12, 0),
      notes: '鶏むね肉のグリル定食',
      source: 'manual',
    );
    final toDelete = testMeal(
      'manual-delete',
      'snack',
      todayAt(15, 0),
      notes: 'ナッツ',
      source: 'manual',
    );
    final toFail = testMeal(
      'manual-failed',
      'breakfast',
      todayAt(8, 0),
      notes: 'ごはん・卵',
      source: 'manual',
    );
    final now = DateTime.now();

    /// 送信待ちの編集・削除・送れなかった編集（[toUpdate]・[toDelete]・[toFail] に重ねる）
    List<OutboxItem> overlaidItems() => [
          _mealItem(
            'u1',
            recordId: toUpdate.id,
            operation: OutboxOperation.update,
            values: const {'notes': '鶏むね肉のグリル定食（ごはん少なめ）'},
          ),
          _mealItem(
            'd1',
            recordId: toDelete.id,
            operation: OutboxOperation.delete,
          ),
          _mealItem(
            'f1',
            recordId: toFail.id,
            operation: OutboxOperation.update,
            state: OutboxState.failed,
            values: const {'notes': 'ごはん・卵・納豆'},
          ),
        ];

    /// 一覧に元の行が無い、送れなかった編集（ほかの端末で消された記録）
    OutboxItem goneItem() => _mealItem(
          'gone-item',
          recordId: 'gone-record',
          operation: OutboxOperation.update,
          state: OutboxState.failed,
          reason: OutboxFailureReason.notFound,
        );

    group('件数の知らせ', () {
      testWidgets('食事の送信待ち・送れなかったものを「食事を記録」のすぐ上に出す（ほかの種類は数えない）',
          (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toFail]),
          outboxQueue: _queue([
            _mealItem('c1', recordId: 'pending-1', recordedAt: todayAt(10, 0)),
            overlaidItems().last,
            _mealItem(
              'w1',
              recordId: 'weight-1',
              kind: RecordKind.weight,
              values: const {'weight': 61.1},
            ),
          ]),
        );

        expect(find.text('送信待ち 1 件'), findsOneWidget);
        expect(find.text('今すぐ送る'), findsOneWidget);
        expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);

        // 送れなかった知らせが上、送信待ちの知らせが「食事を記録」のすぐ上（間 12）
        final notices = find.byType(FcInlineNotice);
        expect(notices, findsNWidgets(2));
        final failed = tester.getRect(notices.first);
        final pending = tester.getRect(notices.last);
        final button = tester.getRect(find.byType(RecordEntryButton));
        expect(failed.top, AppSpacing.lg);
        expect(failed.bottom, lessThan(pending.top));
        expect(button.top - pending.bottom, AppSpacing.md);
        // 「食事を記録」は今までどおり横幅いっぱい
        expect(button.left, 20);
        expect(button.width, 350);
      });

      testWidgets('食事の項目が無ければ何も出さず、「食事を記録」の位置は今のまま', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch]),
          outboxQueue: _queue([
            _mealItem(
              'w1',
              recordId: 'weight-1',
              kind: RecordKind.weight,
              values: const {'weight': 61.1},
              state: OutboxState.failed,
            ),
          ]),
        );

        expect(find.byType(FcInlineNotice), findsNothing);
        expect(find.textContaining('送信待ち'), findsNothing);
        expect(find.textContaining('送れなかった'), findsNothing);
        expect(
            tester.getRect(find.byType(RecordEntryButton)).top, AppSpacing.lg);
      });
    });

    group('一覧の行', () {
      testWidgets('送信待ちの作成の行は、届いている行と日時の新しい順に混ざる（同じ日時は送信待ちが先）', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch, breakfast]),
          outboxQueue: _queue([
            _mealItem('c1', recordId: 'pending-10', recordedAt: todayAt(10, 0)),
            // 日時を選ばなかった作成は、押した時刻の行（昼食と同じ 12:30）
            _mealItem('c2',
                recordId: 'pending-1230', pressedAt: todayAt(12, 30)),
            _mealItem('c3', recordId: 'pending-7', recordedAt: todayAt(7, 0)),
          ]),
        );

        expect(_cardIds(tester), [
          'pending-1230',
          'lunch-1',
          'pending-10',
          'breakfast-1',
          'pending-7',
        ]);
        for (final id in ['pending-1230', 'pending-10', 'pending-7']) {
          expect(_statusLabelIn(id, OutboxRowLabel.pending), findsOneWidget);
        }
        // 項目が重なっていない届いている行にはラベルが無い
        expect(
          find.descendant(
            of: _card('lunch-1'),
            matching: find.byType(OutboxRowStatusLabel),
          ),
          findsNothing,
        );
        // 今日の食事は届いた記録だけ（送信待ちの夕食は未記録のまま）
        expect(
          find.descendant(
            of: find.byType(MealSummaryCard),
            matching: find.text('未記録'),
          ),
          findsNWidgets(2),
        );
      });

      testWidgets('一覧の期間の外の送信待ちは出さない（今月は月カードで選んだ月。全期間はすべて）', (tester) async {
        final lastMonth = DateTime(now.year, now.month - 1, 10, 12, 0);
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository(const []),
          outboxQueue: _queue([
            _mealItem('c1',
                recordId: 'pending-today', recordedAt: todayAt(10, 0)),
            _mealItem('c2',
                recordId: 'pending-last-month', recordedAt: lastMonth),
          ]),
        );

        expect(_cardIds(tester), ['pending-today']);

        await tester.tap(find.text('今月'));
        await tester.pumpAndSettle();
        expect(_cardIds(tester), ['pending-today']);

        await tester.tap(find.bySemanticsLabel('前の月'));
        await tester.pumpAndSettle();
        expect(_cardIds(tester), ['pending-last-month']);

        await tester.tap(find.text('全期間'));
        await tester.pumpAndSettle();
        expect(_cardIds(tester), ['pending-today', 'pending-last-month']);
        // 件数の知らせは期間によらない
        expect(find.text('送信待ち 2 件'), findsOneWidget);
      });

      testWidgets('送れなかった作成の行は、一覧の期間の外でも出す（日時の新しい順に混ぜる）。期間の外の送信待ち・送信中の作成は出さない',
          (tester) async {
        DateTime yesterdayAt(int hour) =>
            DateTime(now.year, now.month, now.day - 1, hour, 0);
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch, breakfast]),
          outboxQueue: _queue([
            _mealItem(
              'c-failed',
              recordId: 'failed-yesterday',
              recordedAt: yesterdayAt(19),
              state: OutboxState.failed,
            ),
            _mealItem('c-pending',
                recordId: 'pending-yesterday', recordedAt: yesterdayAt(20)),
            _mealItem(
              'c-sending',
              recordId: 'sending-yesterday',
              recordedAt: yesterdayAt(21),
              state: OutboxState.sending,
            ),
          ]),
        );

        // 既定の期間（今日）: 昨日の送れなかった作成は出す（いちばん古いので最後）。昨日の送信待ち・送信中は出さない
        expect(
            _cardIds(tester), ['lunch-1', 'breakfast-1', 'failed-yesterday']);
        expect(_statusLabelIn('failed-yesterday', OutboxRowLabel.failed),
            findsOneWidget);
        // 件数の知らせ（期間によらない）で数えた送れなかった作成に、直す・消す行がある
        expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);
        expect(find.text('送信待ち 2 件'), findsOneWidget);

        // 全期間: 送信待ち・送信中の作成も出て、どれも日時の新しい順
        await tester.tap(find.text('全期間'));
        await tester.pumpAndSettle();
        expect(_cardIds(tester), [
          'lunch-1',
          'breakfast-1',
          'sending-yesterday',
          'pending-yesterday',
          'failed-yesterday',
        ]);
      });

      testWidgets('届いている行に重ねる: 変更を送信待ち（値を重ねる）・削除を送信待ち・送れませんでした。読み上げにラベルを足す',
          (tester) async {
        final handle = tester.ensureSemantics();
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toUpdate, toDelete, toFail]),
          outboxQueue: _queue([
            _mealItem('c1', recordId: 'pending-1', recordedAt: todayAt(19, 0)),
            ...overlaidItems(),
          ]),
        );

        expect(_statusLabelIn('pending-1', OutboxRowLabel.pending),
            findsOneWidget);
        expect(
          _statusLabelIn(toUpdate.id, OutboxRowLabel.pendingUpdate),
          findsOneWidget,
        );
        expect(
          _statusLabelIn(toDelete.id, OutboxRowLabel.pendingDelete),
          findsOneWidget,
        );
        expect(
            _statusLabelIn(toFail.id, OutboxRowLabel.failed), findsOneWidget);
        // 変更を送信待ち・送れなかった行は、キューの値で出す
        expect(find.text('鶏むね肉のグリル定食（ごはん少なめ）'), findsOneWidget);
        expect(find.text('鶏むね肉のグリル定食'), findsNothing);
        expect(find.text('ごはん・卵・納豆'), findsOneWidget);

        String spoken(String type, DateTime at, String memo) =>
            '$type、${recordDateTimeLabel(at)}、$memo';
        void expectButton(String label) => expect(
              tester.getSemantics(find.bySemanticsLabel(label)),
              isSemantics(label: label, isButton: true, hasTapAction: true),
            );
        expectButton('${spoken('夕食', todayAt(19, 0), '鮭の塩焼き')}。送信待ち。編集する');
        expectButton(
          '${spoken('昼食', todayAt(12, 0), '鶏むね肉のグリル定食（ごはん少なめ）')}'
          '。変更を送信待ち。編集する',
        );
        expectButton('${spoken('朝食', todayAt(8, 0), 'ごはん・卵・納豆')}。送れませんでした');
        // 削除を送信待ちの行は押せない（ボタンと読まない・矢印が無い）
        final deleteLabel = '${spoken('間食', todayAt(15, 0), 'ナッツ')}。削除を送信待ち';
        expect(
          tester.getSemantics(find.bySemanticsLabel(deleteLabel)),
          isSemantics(label: deleteLabel, isButton: false, hasTapAction: false),
        );
        Finder chevronIn(String id) => find.descendant(
              of: _card(id),
              matching: find.byIcon(LucideIcons.chevronRight),
            );
        expect(chevronIn(toDelete.id), findsNothing);
        expect(chevronIn(toUpdate.id), findsOneWidget);
        expect(chevronIn(toFail.id), findsOneWidget);
        expect(chevronIn('pending-1'), findsOneWidget);
        handle.dispose();
      });

      testWidgets('届いた行と同じ id の作成の項目は、届いた行に重ねて 1 行だけ出す', (tester) async {
        final delivered = testMeal(
          'manual-1',
          'dinner',
          todayAt(19, 0),
          notes: '鮭の塩焼き',
          source: 'manual',
        );
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([delivered, lunch]),
          outboxQueue: _queue([
            _mealItem('c1', recordId: 'manual-1', recordedAt: todayAt(19, 0)),
          ]),
        );

        expect(_cardIds(tester), ['manual-1', 'lunch-1']);
        expect(_card('manual-1'), findsOneWidget);
        expect(find.text('鮭の塩焼き'), findsOneWidget);
        expect(
            _statusLabelIn('manual-1', OutboxRowLabel.pending), findsOneWidget);
      });

      testWidgets('まだ端末にしかない写真は端末のファイルで出す（署名 URL を読まない）。大きさ・読み上げはストレージの写真と同じ',
          (tester) async {
        final handle = tester.ensureSemantics();
        final withPhoto = testMeal(
          'stored-1',
          'lunch',
          todayAt(12, 0),
          notes: '定食',
          images: const ['$_uid/stored-1.jpg'],
          source: 'manual',
        );
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([withPhoto]),
          outboxQueue: _queue([
            _mealItem(
              'c1',
              recordId: 'pending-1',
              recordedAt: todayAt(19, 0),
              photos: const [OutboxPhoto.local(_localPhotoId)],
            ),
          ]),
        );

        final card = _card('pending-1');
        final local = find.descendant(
          of: card,
          matching: _fileImageOf(_localPhotoFile),
        );
        expect(local, findsOneWidget);
        expect(
          find.descendant(of: card, matching: find.byType(StorageImage)),
          findsNothing,
        );
        expect(
          find.byWidgetPredicate(
            (w) => w is StorageImage && w.value == _localPhotoPath,
          ),
          findsNothing,
        );
        // 届いている行の写真（ストレージ）と同じ大きさ・読み上げ
        final stored = find.descendant(
          of: _card('stored-1'),
          matching: find.byType(StorageImage),
        );
        expect(stored, findsOneWidget);
        expect(tester.getSize(local), tester.getSize(stored));
        expect(tester.getSize(local).height, MealCard.photoHeight);
        expect(find.bySemanticsLabel('食事の写真、拡大して見る'), findsNWidgets(2));
        handle.dispose();
      });
    });

    group('押したとき', () {
      testWidgets('送信待ちの作成の行: 重ねた値と、まだ端末にしかない写真（localPhotos）で編集のシートが開く',
          (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch]),
          outboxQueue: _queue([
            _mealItem(
              'c1',
              recordId: 'pending-1',
              recordedAt: todayAt(19, 0),
              photos: const [OutboxPhoto.local(_localPhotoId)],
            ),
          ]),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        await tester.tap(find.text('鮭の塩焼き'));
        await tester.pumpAndSettle();

        expect(find.text('食事の記録を編集'), findsOneWidget);
        final sheet = tester.widget<MealRecordSheet>(_sheet);
        expect(sheet.editing!.id, 'pending-1');
        expect(sheet.editing!.mealType, 'dinner');
        expect(sheet.editing!.notes, '鮭の塩焼き');
        expect(sheet.editing!.images, [_localPhotoPath]);
        expect(sheet.localPhotos.keys, [_localPhotoPath]);
        expect(sheet.localPhotos[_localPhotoPath]!.path, _localPhotoFile.path);
      });

      testWidgets('変更を送信待ちの行: 重ねた値で編集のシートが開く', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toUpdate]),
          outboxQueue: _queue([overlaidItems().first]),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        await tester.tap(find.text('鶏むね肉のグリル定食（ごはん少なめ）'));
        await tester.pumpAndSettle();

        final sheet = tester.widget<MealRecordSheet>(_sheet);
        expect(sheet.editing!.id, toUpdate.id);
        expect(sheet.editing!.notes, '鶏むね肉のグリル定食（ごはん少なめ）');
        expect(sheet.localPhotos, isEmpty);
      });

      testWidgets('削除を送信待ちの行は押せない（シートもダイアログも開かない）', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toDelete]),
          outboxQueue: _queue([overlaidItems()[1]]),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        await tester.tap(find.text('ナッツ'));
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
        expect(find.byType(OutboxFailedDialog), findsNothing);
      });

      testWidgets('送れなかった行: ダイアログ。「直して送る」で、重ねた値の編集のシートが開く', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toFail]),
          outboxQueue: _queue([overlaidItems().last]),
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        await tester.tap(find.text('ごはん・卵・納豆'));
        await tester.pumpAndSettle();
        expect(find.byType(OutboxFailedDialog), findsOneWidget);
        expect(find.text('この内容では送れませんでした。'), findsOneWidget);
        expect(_sheet, findsNothing);

        await tester.tap(find.text('直して送る'));
        await tester.pumpAndSettle();
        expect(find.byType(OutboxFailedDialog), findsNothing);
        expect(find.text('食事の記録を編集'), findsOneWidget);
        final sheet = tester.widget<MealRecordSheet>(_sheet);
        expect(sheet.editing!.id, toFail.id);
        expect(sheet.editing!.notes, 'ごはん・卵・納豆');
      });

      testWidgets('送れなかった削除の行: ダイアログの「もう一度送る」で、待ちに戻して送る', (tester) async {
        final queue = _queue([
          _mealItem(
            'd9',
            recordId: toDelete.id,
            operation: OutboxOperation.delete,
            state: OutboxState.failed,
          ),
        ]);
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toDelete]),
          outboxQueue: queue,
        );

        expect(
            _statusLabelIn(toDelete.id, OutboxRowLabel.failed), findsOneWidget);
        await tester.tap(find.text('ナッツ'));
        await tester.pumpAndSettle();
        expect(find.text('直して送る'), findsNothing);
        await tester.tap(find.text('もう一度送る'));
        await tester.pumpAndSettle();

        expect(queue.resetToPendingIds, ['d9']);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(MealRecordScreen)),
        );
        expect(
          (container.read(outboxSenderProvider) as FakeOutboxSender)
              .sendNowCalls,
          1,
        );
      });

      testWidgets('一覧に元の行が無い、送れなかった項目: 期間によらず一覧の先頭。押すとダイアログ（直して送るは無い）で「消す」',
          (tester) async {
        final queue = _queue([
          _mealItem('c1', recordId: 'pending-1', recordedAt: todayAt(19, 0)),
          goneItem(),
        ]);
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch]),
          outboxQueue: queue,
          overrides: _sheetOverrides(FakeRecordWriteService()),
        );

        final row = find.byType(OutboxFailedRow);
        expect(row, findsOneWidget);
        expect(find.byKey(const ValueKey('gone-item')), findsOneWidget);
        expect(find.text('食事の記録の変更'), findsOneWidget);
        expect(
          tester.getRect(row).top,
          greaterThan(tester.getRect(find.text('記録一覧')).bottom),
        );
        expect(
          tester.getRect(row).bottom,
          lessThan(tester.getRect(find.byType(MealCard).first).top),
        );

        // 全期間でも先頭のまま
        await tester.tap(find.text('全期間'));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(row).bottom,
          lessThan(tester.getRect(find.byType(MealCard).first).top),
        );

        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.byType(OutboxFailedDialog), findsOneWidget);
        expect(
          find.text('記録が見つかりませんでした。ほかの端末で削除された可能性があります。'),
          findsOneWidget,
        );
        expect(find.text('直して送る'), findsNothing);

        await tester.tap(find.text('消す'));
        await tester.pumpAndSettle();
        expect(find.byType(OutboxFailedDialog), findsNothing);
        expect(queue.discarded, ['gone-item']);
        expect(_sheet, findsNothing);
      });
    });

    group('読み込みの失敗・記録なし', () {
      testWidgets('一覧の読み込みに失敗しても、送信キューの行（作成の行・元の行が無い項目）を出し、失敗の知らせはその後ろ',
          (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([lunch], failWith: Exception('boom')),
          outboxQueue: _queue([
            _mealItem('c1', recordId: 'pending-1', recordedAt: todayAt(19, 0)),
            goneItem(),
          ]),
        );

        expect(find.text('読み込めませんでした'), findsOneWidget);
        expect(_cardIds(tester), ['pending-1']);
        expect(find.byType(OutboxFailedRow), findsOneWidget);
        double top(Finder finder) => tester.getRect(finder).top;
        expect(top(find.byType(OutboxFailedRow)),
            lessThan(top(_card('pending-1'))));
        expect(top(_card('pending-1')), lessThan(top(find.text('読み込めませんでした'))));
      });

      testWidgets('届いた記録が無くても、送信待ちの作成の行があれば空の状態の代わりに出す', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository(const []),
          outboxQueue: _queue([
            _mealItem('c1', recordId: 'pending-1', recordedAt: todayAt(19, 0)),
          ]),
        );

        expect(find.text('まだ記録がありません'), findsNothing);
        expect(_cardIds(tester), ['pending-1']);
        // 今日の食事は届いた記録だけ（4 区分とも未記録のまま）
        expect(
          find.descendant(
            of: find.byType(MealSummaryCard),
            matching: find.text('未記録'),
          ),
          findsNWidgets(4),
        );
      });

      testWidgets('元の行が無い、送れなかった項目だけでも、空の状態の代わりに出す', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository(const []),
          outboxQueue: _queue([goneItem()]),
        );

        expect(find.text('まだ記録がありません'), findsNothing);
        expect(find.byType(OutboxFailedRow), findsOneWidget);
        expect(find.byType(MealCard), findsNothing);
      });

      testWidgets('期間の外の送信待ちだけなら、空の状態のまま', (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository(const []),
          outboxQueue: _queue([
            _mealItem(
              'c1',
              recordId: 'pending-old',
              recordedAt: DateTime(now.year, now.month, now.day - 40, 12, 0),
            ),
          ]),
        );

        expect(find.text('まだ記録がありません'), findsOneWidget);
        expect(find.byType(MealCard), findsNothing);
      });

      testWidgets('期間の外の送れなかった作成だけでも、空の状態の代わりに出す。押すとダイアログで直す・消すができる',
          (tester) async {
        final queue = _queue([
          _mealItem(
            'c-failed',
            recordId: 'failed-yesterday',
            recordedAt: DateTime(now.year, now.month, now.day - 1, 19, 0),
            state: OutboxState.failed,
          ),
        ]);
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository(const []),
          outboxQueue: queue,
        );

        expect(find.text('まだ記録がありません'), findsNothing);
        expect(_cardIds(tester), ['failed-yesterday']);

        await tester.tap(find.text('鮭の塩焼き'));
        await tester.pumpAndSettle();
        expect(find.byType(OutboxFailedDialog), findsOneWidget);
        expect(find.text('直して送る'), findsOneWidget);
        await tester.tap(find.text('消す'));
        await tester.pumpAndSettle();
        expect(queue.discarded, ['c-failed']);
      });
    });

    /// 送信キューの行（すべてのラベル・端末の写真・長い内容・元の行が無い項目）と知らせ
    FakeOutboxQueue fullQueue() => _queue([
          _mealItem(
            'c1',
            recordId: 'pending-1',
            recordedAt: todayAt(19, 0),
            values: const {
              'meal_type': 'dinner',
              'notes': '鮭のムニエル、温野菜のサラダ、もち麦ごはん、わかめと豆腐の味噌汁',
            },
            photos: const [OutboxPhoto.local(_localPhotoId)],
          ),
          ...overlaidItems(),
          goneItem(),
        ]);

    for (final brightness in Brightness.values) {
      testWidgets('送信キューの行と知らせ: 文字 2.0（${brightness.name}）でもはみ出さない',
          (tester) async {
        await pumpMealScreen(
          tester,
          const MealRecordScreen(),
          repository: FakeMealRepository([toUpdate, toDelete, toFail]),
          outboxQueue: fullQueue(),
          brightness: brightness,
          textScale: 2.0,
          size: const Size(390, 8000),
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(MealCard), findsNWidgets(4));
        expect(find.byType(OutboxFailedRow), findsOneWidget);
        expect(find.byType(FcInlineNotice), findsNWidgets(2));
      });
    }

    // 幅 320 × 文字 2.0 は、月カードの見出しの行（record_month_card.dart。この変更の前から）がはみ出すので、
    // 画面は 1.35 倍で見る。行（MealCard・元の行が無い項目）の 320 × 2.0 は meal_card_test で見る
    testWidgets('送信キューの行と知らせ: 幅 320 × 文字 1.35 倍でもはみ出さない', (tester) async {
      await pumpMealScreen(
        tester,
        const MealRecordScreen(),
        repository: FakeMealRepository([toUpdate, toDelete, toFail]),
        outboxQueue: fullQueue(),
        textScale: 1.35,
        size: const Size(320, 6000),
      );

      expect(tester.takeException(), isNull);
      expect(find.byType(MealCard), findsNWidgets(4));
      expect(find.byType(OutboxFailedRow), findsOneWidget);
    });
  });
}
