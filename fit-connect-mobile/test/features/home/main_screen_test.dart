import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/app_update/data/app_config_repository.dart';
import 'package:fit_connect_mobile/features/app_update/presentation/force_update_dialog.dart';
import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/consent/presentation/consent_dialog.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/screens/exercise_record_screen.dart';
import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/health/providers/health_provider.dart';
import 'package:fit_connect_mobile/features/health/providers/health_sync_provider.dart';
import 'package:fit_connect_mobile/features/home/presentation/screens/home_screen.dart';
import 'package:fit_connect_mobile/features/home/presentation/screens/main_screen.dart';
import 'package:fit_connect_mobile/features/home/providers/notification_navigation_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/screens/meal_record_screen.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/messages/presentation/screens/message_screen.dart';
import 'package:fit_connect_mobile/features/messages/providers/messages_provider.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/exercise_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/meal_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/weight_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/records_overview/models/daily_nutrition_stat.dart';
import 'package:fit_connect_mobile/features/records_overview/providers/nutrition_trend_provider.dart';
import 'package:fit_connect_mobile/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:fit_connect_mobile/features/weight_records/presentation/screens/weight_record_screen.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';
import 'package:fit_connect_mobile/features/workout/models/workout_screen_state.dart';
import 'package:fit_connect_mobile/features/workout/presentation/screens/workout_screen.dart';
import 'package:fit_connect_mobile/features/workout/providers/workout_provider.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

import '../exercise_records/presentation/exercise_test_support.dart'
    show FakeExerciseRepository, FakeWorkoutRepository;
import '../meal_records/presentation/meal_test_support.dart'
    show FakeMealRepository;
import '../messages/messages_test_support.dart';
import '../quick_record/fakes.dart';
import '../workout/presentation/workout_test_helpers.dart';
import 'home_test_support.dart';

/// メイン画面が、通知を押したときの「開く先」の要求（notificationNavigationProvider）を
/// 実行するテスト。
///
/// ホーム・メッセージ・プラン・記録の各タブと記録のシートが使うプロバイダーは、それぞれの画面の
/// テストと同じ偽物に差し替える（Supabase・HealthKit には出ない。記録のシートの書き込みは
/// FakeRecordWriteService）。表示前に置かれた要求を再現するため、ProviderContainer を先に作って
/// 要求を置いてから、UncontrolledProviderScope で pump する。
class _DisabledHealthSettings extends HealthSettings {
  @override
  Future<HealthSettingsState> build() async => const HealthSettingsState(
        isEnabled: false,
        isWeightEnabled: false,
        isSleepEnabled: false,
        isMorningDialogEnabled: false,
      );
}

class _FakeHealthSync extends HealthSync {
  @override
  Future<void> build() async {}
}

void main() {
  /// 記録のシートの書き込み（テストごとに作り直す）
  late FakeRecordWriteService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeMessages.sent.clear();
    service = FakeRecordWriteService();
  });

  List<Override> overrides() => [
        // ホーム（trainerProfileProvider はメッセージ・プランと共通）
        ...normalHomeOverrides(),
        unreadMessageCountProvider.overrideWith((ref) async => 0),
        healthSettingsProvider.overrideWith(_DisabledHealthSettings.new),
        healthSyncProvider.overrideWith(_FakeHealthSync.new),
        // メッセージ
        authNotifierProvider.overrideWith(FakeAuth.new),
        paginatedMessagesProvider.overrideWith(() => FakeMessages(const [])),
        aiFeaturesEnabledProvider.overrideWith((ref) async => false),
        // プラン
        workoutScreenNotifierProvider.overrideWith(
          () => FakeWorkoutScreenNotifier(
            const WorkoutScreenState(
              overdueAssignments: [],
              todayAssignments: [],
              upcomingAssignments: [],
              weeklyData: {},
            ),
          ),
        ),
        // 記録（サマリ・体重・食事・運動。どれも記録なし）
        for (final period in PeriodFilter.values) ...[
          nutritionTrendProvider(period: period)
              .overrideWith((ref) async => const <DailyNutritionStat>[]),
          // 3 か月の分はホームの差し替え（normalHomeOverrides）にある
          if (period != PeriodFilter.threeMonths)
            weightRecordsProvider(period: period)
                .overrideWith(() => FakeWeightRecordsForHome(const [])),
        ],
        mealRepositoryProvider.overrideWithValue(FakeMealRepository(const [])),
        exerciseRepositoryProvider
            .overrideWithValue(FakeExerciseRepository(const [])),
        workoutRepositoryProvider
            .overrideWithValue(FakeWorkoutRepository(const [])),
        // 記録のシート（担当トレーナーはホームの差し替えのクライアントから分かる）
        recordWriteServiceProvider.overrideWithValue(service),
        recordPhotoStorageProvider.overrideWithValue(FakeRecordPhotoStorage()),
      ];

  /// [showMain] を渡すと、それが true になるまでは別の画面を出し、true で MainScreen に切り替わる
  /// （app.dart の _AuthLoadingScreen が、読み込みの後で MainScreen を出すのと同じ）
  Future<ProviderContainer> pumpMain(
    WidgetTester tester, {
    NotificationNavigationRequest? initialRequest,
    ValueListenable<bool>? showMain,
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(overrides: overrides());
    addTearDown(container.dispose);
    if (initialRequest != null) {
      container
          .read(notificationNavigationProvider.notifier)
          .request(initialRequest);
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          home: showMain == null
              ? const MainScreen()
              : ValueListenableBuilder<bool>(
                  valueListenable: showMain,
                  builder: (context, show, _) => show
                      ? const MainScreen()
                      : const Scaffold(body: Center(child: Text('読み込み中...'))),
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  int currentTab(WidgetTester tester) =>
      tester.widget<FcBottomNav>(find.byType(FcBottomNav)).currentIndex;

  /// 記録タブのサブタブの選択（0 サマリ・1 体重・2 食事・3 運動。上の画面に覆われていても読む）
  int currentSubTab(WidgetTester tester) => tester
      .widget<FcSubTabs<int>>(find.byType(FcSubTabs<int>, skipOffstage: false))
      .selected;

  /// 記録タブのサブタブ（本文にも同じ文字が出るので、サブタブの中に絞る）
  Finder subTab(String label) => find.descendant(
        of: find.byType(FcSubTabs<int>),
        matching: find.text(label),
      );

  /// 開いている食事の記録のシートの区分
  String sheetMealType(WidgetTester tester) => tester
      .widget<FcSegmentedControl<String>>(find.descendant(
        of: find.byType(MealRecordSheet),
        matching: find.byType(FcSegmentedControl<String>),
      ))
      .selected;

  /// 体重の記録のシートの体重の欄
  final weightField = find.descendant(
    of: find.byWidgetPredicate((w) => w is FcTextField && w.label == '体重'),
    matching: find.byType(TextField),
  );

  /// 記録のシートの「閉じる」
  Finder closeButtonOf(Finder sheet) =>
      find.descendant(of: sheet, matching: find.byType(FcCloseButton));

  void request(ProviderContainer container, NotificationNavigationRequest r) =>
      container.read(notificationNavigationProvider.notifier).request(r);

  testWidgets('要求が無ければホームのまま', (tester) async {
    final container = await pumpMain(tester);

    expect(currentTab(tester), 0);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(container.read(notificationNavigationProvider), isNull);
  });

  testWidgets('表示前に置かれた要求（体重）: 記録タブの体重を開き、体重の記録のシートを出して、要求を消す', (tester) async {
    final container = await pumpMain(
      tester,
      initialRequest: const OpenRecordSheet(kind: RecordKind.weight),
    );

    expect(currentTab(tester), 3);
    expect(currentSubTab(tester), 1);
    expect(find.byType(WeightRecordScreen), findsOneWidget);
    expect(find.byType(WeightRecordSheet), findsOneWidget);
    // 作成のシート（空）で、書き込みはしない
    expect(find.text('体重を記録'), findsWidgets);
    expect(tester.widget<TextField>(weightField).controller!.text, isEmpty);
    expect(service.log, isEmpty);
    expect(container.read(notificationNavigationProvider), isNull);
    // メッセージタブへは移らず、送信もしない
    expect(find.byType(MessageScreen), findsNothing);
    expect(FakeMessages.sent, isEmpty);
  });

  for (final (mealType, label) in [
    ('breakfast', '朝食'),
    ('lunch', '昼食'),
    ('dinner', '夕食'),
  ]) {
    testWidgets('表示前に置かれた要求（$label）: 記録タブの食事を開き、区分を$labelにして食事の記録のシートを出す',
        (tester) async {
      final container = await pumpMain(
        tester,
        initialRequest:
            OpenRecordSheet(kind: RecordKind.meal, mealType: mealType),
      );

      expect(currentTab(tester), 3);
      expect(currentSubTab(tester), 2);
      expect(find.byType(MealRecordScreen), findsOneWidget);
      expect(find.byType(MealRecordSheet), findsOneWidget);
      expect(sheetMealType(tester), mealType);
      expect(service.log, isEmpty);
      expect(container.read(notificationNavigationProvider), isNull);
    });
  }

  testWidgets('表示前に置かれた要求（運動）: プランタブを開く', (tester) async {
    final container = await pumpMain(
      tester,
      initialRequest: const OpenPlanTab(),
    );

    expect(currentTab(tester), 2);
    expect(find.byType(WorkoutScreen), findsOneWidget);
    expect(container.read(notificationNavigationProvider), isNull);
  });

  testWidgets('表示中に置かれた要求も、置かれたときに実行して消す', (tester) async {
    final container = await pumpMain(tester);
    final navigation = container.read(notificationNavigationProvider.notifier);
    expect(currentTab(tester), 0);

    navigation.request(const OpenPlanTab());
    await tester.pumpAndSettle();
    expect(currentTab(tester), 2);
    expect(find.byType(WorkoutScreen), findsOneWidget);
    expect(container.read(notificationNavigationProvider), isNull);

    navigation.request(
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'));
    await tester.pumpAndSettle();
    expect(currentTab(tester), 3);
    expect(currentSubTab(tester), 2);
    expect(find.byType(MealRecordSheet), findsOneWidget);
    expect(sheetMealType(tester), 'dinner');
    expect(container.read(notificationNavigationProvider), isNull);
  });

  testWidgets('記録タブを開いたまま、サブタブを替えたあとに前と同じ体重を求められても、体重へ移ってシートを出す',
      (tester) async {
    final container = await pumpMain(
      tester,
      initialRequest: const OpenRecordSheet(kind: RecordKind.weight),
    );
    expect(find.byType(WeightRecordSheet), findsOneWidget);

    // 何も入れずに閉じ、食事のサブタブへ移る（MainScreen は作り直されない）
    await tester.tap(closeButtonOf(find.byType(WeightRecordSheet)));
    await tester.pumpAndSettle();
    expect(find.byType(WeightRecordSheet), findsNothing);
    await tester.tap(subTab('食事'));
    await tester.pumpAndSettle();
    expect(currentSubTab(tester), 2);
    expect(find.byType(MealRecordScreen), findsOneWidget);

    request(container, const OpenRecordSheet(kind: RecordKind.weight));
    await tester.pumpAndSettle();

    expect(currentTab(tester), 3);
    expect(currentSubTab(tester), 1);
    expect(find.byType(WeightRecordScreen), findsOneWidget);
    expect(find.byType(MealRecordScreen), findsNothing);
    expect(find.byType(WeightRecordSheet), findsOneWidget);
    expect(container.read(notificationNavigationProvider), isNull);
  });

  testWidgets('記録タブのサマリを開いているときも、求めたサブタブ（食事）へ移り、通知の区分でシートを出す', (tester) async {
    final container = await pumpMain(tester);
    await tester.tap(find.text('記録').last);
    await tester.pumpAndSettle();
    expect(currentTab(tester), 3);
    expect(currentSubTab(tester), 0);

    request(
      container,
      const OpenRecordSheet(kind: RecordKind.meal, mealType: 'breakfast'),
    );
    await tester.pumpAndSettle();

    expect(currentSubTab(tester), 2);
    expect(find.byType(MealRecordScreen), findsOneWidget);
    expect(find.byType(MealRecordSheet), findsOneWidget);
    expect(sheetMealType(tester), 'breakfast');
  });

  testWidgets('運動の記録のシートを求められたら、記録タブの運動を開き、運動の記録のシートを出す', (tester) async {
    final container = await pumpMain(
      tester,
      initialRequest: const OpenRecordSheet(kind: RecordKind.exercise),
    );

    expect(currentTab(tester), 3);
    expect(currentSubTab(tester), 3);
    expect(find.byType(ExerciseRecordScreen), findsOneWidget);
    expect(find.byType(ExerciseRecordSheet), findsOneWidget);
    expect(container.read(notificationNavigationProvider), isNull);
  });

  /// 記録のシートは、タブを切り替えたフレームのあとで開く。その間に起きたことで開くのをやめる
  group('タブを切り替えてからシートを開くまでの間', () {
    testWidgets('次の要求（運動）が来たら、前の要求の記録のシートは開かない', (tester) async {
      final container = await pumpMain(tester);

      // 1 つ目を実行させ（タブの切り替えまで）、フレームを進めないうちに 2 つ目を置く
      request(container, const OpenRecordSheet(kind: RecordKind.weight));
      await tester.idle();
      request(container, const OpenPlanTab());
      await tester.idle();
      await tester.pumpAndSettle();

      expect(currentTab(tester), 2);
      expect(find.byType(WorkoutScreen), findsOneWidget);
      expect(find.byType(WeightRecordSheet), findsNothing);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('次の要求（夕食）が来たら、最後の要求のシートだけを開く', (tester) async {
      final container = await pumpMain(tester);

      request(container, const OpenRecordSheet(kind: RecordKind.weight));
      await tester.idle();
      request(
        container,
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
      );
      await tester.idle();
      await tester.pumpAndSettle();

      expect(currentSubTab(tester), 2);
      expect(find.byType(WeightRecordSheet), findsNothing);
      expect(find.byType(MealRecordSheet), findsOneWidget);
      expect(sheetMealType(tester), 'dinner');
    });

    testWidgets('その間に上へ画面が開いたら、その上にシートを重ねない', (tester) async {
      const dialogText = 'あとから開いたダイアログ';
      final container = await pumpMain(tester);

      request(container, const OpenRecordSheet(kind: RecordKind.weight));
      await tester.idle();
      // 同意・強制アップデートのダイアログが、フレームの前に開いた場合の代わり
      showDialog<void>(
        context: tester.element(find.byType(MainScreen)),
        builder: (_) => const AlertDialog(content: Text(dialogText)),
      );
      await tester.pumpAndSettle();

      expect(find.text(dialogText), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.text(dialogText)))!.isCurrent,
        isTrue,
      );
      expect(currentTab(tester), 3);
      expect(currentSubTab(tester), 1);
      expect(find.byType(WeightRecordSheet, skipOffstage: false), findsNothing);
    });
  });

  /// 記録のシートは同時に 1 つだけ。入力の途中・保存中のシートは、通知を押しても閉じない（設計 Review Focus 4）
  group('記録のシートがもう開いているとき', () {
    testWidgets('入力のある記録のシートは残し、タブも替えず、新しいシートを重ねない', (tester) async {
      final container = await pumpMain(
        tester,
        initialRequest: const OpenRecordSheet(kind: RecordKind.weight),
      );
      await tester.enterText(weightField, '65.2');
      await tester.pumpAndSettle();

      request(
        container,
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
      );
      await tester.pumpAndSettle();

      // 体重のシートは入力ごと残り、破棄の確認も出さない
      expect(find.byType(WeightRecordSheet), findsOneWidget);
      expect(tester.widget<TextField>(weightField).controller!.text, '65.2');
      expect(find.text('入力を破棄しますか？'), findsNothing);
      // 食事のシートは開かず、サブタブも体重のまま
      expect(find.byType(MealRecordSheet), findsNothing);
      expect(currentTab(tester), 3);
      expect(currentSubTab(tester), 1);
      expect(find.byType(MealRecordScreen), findsNothing);
      // 要求は消える（あとで開いたりしない）
      expect(container.read(notificationNavigationProvider), isNull);
      expect(service.log, isEmpty);

      // 閉じたあとも、取っておいた要求で開いたりしない
      await tester.tap(closeButtonOf(find.byType(WeightRecordSheet)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('破棄する'));
      await tester.pumpAndSettle();
      expect(find.byType(WeightRecordSheet), findsNothing);
      expect(find.byType(MealRecordSheet), findsNothing);
      expect(currentSubTab(tester), 1);
    });

    testWidgets('保存中の記録のシートは残し、何もしない（保存が終われば閉じる）', (tester) async {
      final container = await pumpMain(
        tester,
        initialRequest: const OpenRecordSheet(kind: RecordKind.weight),
      );
      await tester.enterText(weightField, '65.2');
      await tester.pumpAndSettle();
      final hold = Completer<void>();
      service.hold = hold;
      await tester.tap(find.text('記録する'));
      await tester.pump();
      expect(find.text('記録しています…'), findsOneWidget);

      request(
        container,
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'breakfast'),
      );
      // 保存中はスピナーが回り続けるので、settle は待たない
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.byType(WeightRecordSheet), findsOneWidget);
      expect(find.text('記録しています…'), findsOneWidget);
      expect(find.byType(MealRecordSheet), findsNothing);
      expect(currentSubTab(tester), 1);
      expect(container.read(notificationNavigationProvider), isNull);

      hold.complete();
      await tester.pumpAndSettle();
      expect(find.byType(WeightRecordSheet), findsNothing);
      expect(find.byType(MealRecordSheet), findsNothing);
      expect(service.log, ['createWeight']);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('入力の無い記録のシートは閉じ、求めた記録のシートを開き直す', (tester) async {
      final container = await pumpMain(
        tester,
        initialRequest: const OpenRecordSheet(kind: RecordKind.weight),
      );
      expect(find.byType(WeightRecordSheet), findsOneWidget);

      request(
        container,
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'lunch'),
      );
      await tester.pumpAndSettle();

      expect(find.byType(WeightRecordSheet), findsNothing);
      expect(find.byType(MealRecordSheet), findsOneWidget);
      expect(sheetMealType(tester), 'lunch');
      expect(currentSubTab(tester), 2);
      // 開いているのは 1 枚だけ
      expect(
          Navigator.of(tester.element(find.byType(MealRecordSheet))).canPop(),
          isTrue);
      Navigator.of(tester.element(find.byType(MealRecordSheet))).pop();
      await tester.pumpAndSettle();
      expect(find.byType(MealRecordSheet), findsNothing);
      expect(
        Navigator.of(tester.element(find.byType(MainScreen))).canPop(),
        isFalse,
      );
    });
  });

  /// 通知を押したとき、メイン画面の上に画面が重なっていたら（アプリを離れたときに開いていた画面）、
  /// それを閉じてからタブを切り替える。閉じないと、切り替えが下で起きて見えないまま。
  /// ただし閉じるのを拒む画面（PopScope の canPop: false。同意・強制アップデートのダイアログなど）は
  /// 閉じずに残し、そこで止める
  group('メイン画面の上に画面が重なっているとき', () {
    const coveringText = '上に重なった画面';

    /// 上に積む画面（設定から開いた「記録のリマインダー」・記録の詳細などの代わり）
    Route<void> coveringRoute() => MaterialPageRoute<void>(
          builder: (_) =>
              const Scaffold(body: Center(child: Text(coveringText))),
        );

    testWidgets('表示中に置かれた要求（体重）: 上の画面とボトムシートを閉じてから、記録タブの体重を見せ、記録のシートを出す',
        (tester) async {
      final container = await pumpMain(tester);
      final navigator = Navigator.of(tester.element(find.byType(MainScreen)));
      navigator.push(coveringRoute());
      await tester.pumpAndSettle();
      showModalBottomSheet<void>(
        context: tester.element(find.text(coveringText)),
        builder: (_) => const SizedBox(
          height: 200,
          child: Center(child: Text('ボトムシート')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ボトムシート'), findsOneWidget);
      // 覆われている間、メイン画面は見えていない
      expect(find.byType(MainScreen), findsNothing);

      request(container, const OpenRecordSheet(kind: RecordKind.weight));
      await tester.pumpAndSettle();

      expect(find.text('ボトムシート'), findsNothing);
      expect(find.text(coveringText), findsNothing);
      // 切り替えたタブが見えている（finder は覆われた画面を数えない）
      expect(currentTab(tester), 3);
      expect(currentSubTab(tester), 1);
      expect(find.byType(WeightRecordScreen), findsOneWidget);
      // その上に開いているのは、体重の記録のシートだけ
      expect(find.byType(WeightRecordSheet), findsOneWidget);
      Navigator.of(tester.element(find.byType(WeightRecordSheet))).pop();
      await tester.pumpAndSettle();
      expect(navigator.canPop(), isFalse);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('表示前に置かれた要求（運動）: MainScreen が現れたら、上の画面を閉じてからプランタブを見せる',
        (tester) async {
      final showMain = ValueNotifier(false);
      addTearDown(showMain.dispose);
      final container = await pumpMain(tester, showMain: showMain);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(coveringRoute());
      await tester.pumpAndSettle();

      container
          .read(notificationNavigationProvider.notifier)
          .request(const OpenPlanTab());
      showMain.value = true;
      await tester.pumpAndSettle();

      expect(find.text(coveringText), findsNothing);
      expect(navigator.canPop(), isFalse);
      expect(currentTab(tester), 2);
      expect(find.byType(WorkoutScreen), findsOneWidget);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('要求が無ければ、MainScreen が現れても上の画面は閉じない', (tester) async {
      final showMain = ValueNotifier(false);
      addTearDown(showMain.dispose);
      await pumpMain(tester, showMain: showMain);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.push(coveringRoute());
      await tester.pumpAndSettle();

      showMain.value = true;
      await tester.pumpAndSettle();

      expect(find.text(coveringText), findsOneWidget);
      expect(navigator.canPop(), isTrue);
    });

    testWidgets('同意ダイアログは閉じずに一番上に残し、その下で記録タブに切り替える（記録のシートは重ねない）',
        (tester) async {
      final container = await pumpMain(tester);
      showConsentDialog(
        tester.element(find.byType(MainScreen)),
        userId: 'client-1',
      );
      await tester.pumpAndSettle();
      expect(find.byType(ConsentDialog), findsOneWidget);

      request(
        container,
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
      );
      await tester.pumpAndSettle();

      // 同意が記録されるまで閉じない（一番上のまま）
      expect(find.byType(ConsentDialog), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.byType(ConsentDialog)))!.isCurrent,
        isTrue,
      );
      // その下では記録タブの食事に切り替わっているが、シートは開かない
      expect(currentTab(tester), 3);
      expect(currentSubTab(tester), 2);
      expect(find.byType(MealRecordSheet, skipOffstage: false), findsNothing);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('同意ダイアログは名前でも見分ける（PopScope が無くなっても閉じない）', (tester) async {
      const nameOnlyText = '同意ダイアログの名前だけを持つ画面';
      final container = await pumpMain(tester);
      // PopScope の無い、同意ダイアログの名前だけを持つ route
      showDialog<void>(
        context: tester.element(find.byType(MainScreen)),
        routeSettings: const RouteSettings(name: consentDialogRouteName),
        builder: (_) => const AlertDialog(content: Text(nameOnlyText)),
      );
      await tester.pumpAndSettle();

      container
          .read(notificationNavigationProvider.notifier)
          .request(const OpenPlanTab());
      await tester.pumpAndSettle();

      expect(find.text(nameOnlyText), findsOneWidget);
      expect(currentTab(tester), 2);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('強制アップデートのダイアログも閉じずに一番上に残し、その下でタブを切り替える', (tester) async {
      final container = await pumpMain(tester);
      showForceUpdateDialog(
        tester.element(find.byType(MainScreen)),
        config: const AppConfig(minSupportedVersion: '9.9.9'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ForceUpdateDialog), findsOneWidget);

      container
          .read(notificationNavigationProvider.notifier)
          .request(const OpenPlanTab());
      await tester.pumpAndSettle();

      // アップデートするまで閉じない（一番上のまま）
      expect(find.byType(ForceUpdateDialog), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.byType(ForceUpdateDialog)))!
            .isCurrent,
        isTrue,
      );
      // その下ではプランタブに切り替わっている
      expect(currentTab(tester), 2);
      expect(find.byType(WorkoutScreen), findsOneWidget);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('強制アップデートのダイアログが残っていれば、その下で記録タブに切り替えるだけ（シートは開かない）',
        (tester) async {
      final container = await pumpMain(tester);
      showForceUpdateDialog(
        tester.element(find.byType(MainScreen)),
        config: const AppConfig(minSupportedVersion: '9.9.9'),
      );
      await tester.pumpAndSettle();

      request(container, const OpenRecordSheet(kind: RecordKind.weight));
      await tester.pumpAndSettle();

      expect(
        ModalRoute.of(tester.element(find.byType(ForceUpdateDialog)))!
            .isCurrent,
        isTrue,
      );
      expect(currentTab(tester), 3);
      expect(currentSubTab(tester), 1);
      expect(find.byType(WeightRecordSheet, skipOffstage: false), findsNothing);
      expect(container.read(notificationNavigationProvider), isNull);
    });

    testWidgets('閉じるのを拒む画面（canPop: false）は残し、その上の画面だけ閉じる', (tester) async {
      const guardedText = '閉じるのを拒む画面';
      final container = await pumpMain(tester);
      final navigator = Navigator.of(tester.element(find.byType(MainScreen)));
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const PopScope(
            canPop: false,
            child: Scaffold(body: Center(child: Text(guardedText))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      navigator.push(coveringRoute());
      await tester.pumpAndSettle();

      request(container, const OpenRecordSheet(kind: RecordKind.weight));
      await tester.pumpAndSettle();

      // 上の画面は閉じ、拒む画面はそこで止まって一番上に残る
      expect(find.text(coveringText), findsNothing);
      expect(find.text(guardedText), findsOneWidget);
      expect(
        ModalRoute.of(tester.element(find.text(guardedText)))!.isCurrent,
        isTrue,
      );
      // 要求は実行済み（覆われたメイン画面の中で記録タブの体重に切り替わっている）が、
      // 拒む画面の上にも下にも記録のシートは開かない
      expect(
        tester
            .widget<FcBottomNav>(find.byType(FcBottomNav, skipOffstage: false))
            .currentIndex,
        3,
      );
      expect(currentSubTab(tester), 1);
      expect(find.byType(WeightRecordSheet, skipOffstage: false), findsNothing);
      expect(container.read(notificationNavigationProvider), isNull);

      // 拒む画面を閉じても、あとからシートは開かない
      navigator.pop();
      await tester.pumpAndSettle();
      expect(find.text(guardedText), findsNothing);
      expect(find.byType(WeightRecordScreen), findsOneWidget);
      expect(find.byType(WeightRecordSheet), findsNothing);
    });
  });
}
