import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/data/meal_repository.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

/// 食事の画面テスト用の偽リポジトリ（Supabase に出ない）。
/// 本物と同じ向きで期間・日付の範囲を絞る。
class FakeMealRepository implements MealRepository {
  FakeMealRepository(this.records, {this.failWith});

  final List<MealRecord> records;

  /// 非 null なら一覧の取得がこの例外で失敗する
  Object? failWith;

  /// 一覧の取得を呼んだ回数
  int listCalls = 0;

  /// 非 null のあいだは一覧の取得が完了しない（読込中の見た目を確かめる）
  Completer<void>? gate;

  @override
  Future<List<MealRecord>> getMealRecords({
    required String clientId,
    PeriodFilter? period,
    String? mealType,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    listCalls++;
    if (gate != null) await gate!.future;
    if (failWith != null) throw failWith!;
    final result = records.where((r) {
      if (startDate != null || endDate != null) {
        if (startDate != null && r.recordedAt.isBefore(startDate)) {
          return false;
        }
        if (endDate != null && r.recordedAt.isAfter(endDate)) return false;
        return true;
      }
      if (period != null && period != PeriodFilter.all) {
        return !r.recordedAt.isBefore(period.getStartDate());
      }
      return true;
    }).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    return result;
  }

  @override
  Future<Map<DateTime, int>> getMealRecordCounts({
    required String clientId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final counts = <DateTime, int>{};
    for (final r in records) {
      if (r.recordedAt.isBefore(startDate) || r.recordedAt.isAfter(endDate)) {
        continue;
      }
      final day =
          DateTime(r.recordedAt.year, r.recordedAt.month, r.recordedAt.day);
      counts[day] = (counts[day] ?? 0) + 1;
    }
    return counts;
  }

  @override
  Future<int> getTodayMealCount(String clientId) async => 0;

  @override
  Duration get writeTimeout => recordWriteTimeout;

  @override
  Future<MealRecord> createMealRecord({
    required String id,
    required String clientId,
    required String mealType,
    String? notes,
    List<String>? images,
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  }) =>
      throw UnimplementedError();

  @override
  Future<MealRecord> updateMealRecordColumns(
    String id,
    Map<String, Object?> changes,
  ) =>
      throw UnimplementedError();

  @override
  Future<void> deleteMealRecord(String id) => throw UnimplementedError();
}

/// 送信キューの偽物（決まった状態 [initial] を返す。端末のファイル・Supabase に出ない）。
/// 「消す」「もう一度送る」は、呼ばれた項目の id を残すだけ（状態は変えない）
class FakeOutboxQueue extends OutboxQueue {
  FakeOutboxQueue([this.initial = OutboxSnapshot.empty]);

  final OutboxSnapshot initial;

  /// discard した項目の id（呼ばれた順）
  final discarded = <String>[];

  /// resetToPending した項目の id（呼ばれた順）
  final resetToPendingIds = <String>[];

  @override
  OutboxSnapshot build() => initial;

  @override
  Future<void> discard(String itemId) async => discarded.add(itemId);

  @override
  Future<void> resetToPending(String itemId) async =>
      resetToPendingIds.add(itemId);
}

/// 送る係の偽物（「今すぐ送る」を数えるだけ。送らない）
class FakeOutboxSender extends OutboxSender {
  FakeOutboxSender(super.ref);

  int sendNowCalls = 0;

  @override
  Future<void> sendNow() async => sendNowCalls++;
}

MealRecord testMeal(
  String id,
  String type,
  DateTime recordedAt, {
  String? notes,
  List<String>? images,
  double? calories,
  double? protein,
  double? fat,
  double? carbs,
  bool estimatedByAi = false,
  String source = 'message',
}) {
  return MealRecord(
    id: id,
    clientId: 'client-1',
    mealType: type,
    notes: notes,
    images: images,
    calories: calories,
    proteinG: protein,
    fatG: fat,
    carbsG: carbs,
    estimatedByAi: estimatedByAi,
    recordedAt: recordedAt,
    source: source,
    createdAt: recordedAt,
    updatedAt: recordedAt,
  );
}

/// 今日の指定時刻
DateTime todayAt(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute);
}

/// 縦に長い画面（一覧の下の方まで作られるように）で pump する。
/// [overrides] は足したいプロバイダーの差し替え（記録のシートを開くテストの書き込み・写真など）。
/// 送信キューは [outboxQueue]（省略時は空の [FakeOutboxQueue]）、送る係は [FakeOutboxSender] に差し替える
Future<void> pumpMealScreen(
  WidgetTester tester,
  Widget screen, {
  required FakeMealRepository repository,
  FakeOutboxQueue? outboxQueue,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 2600),
  List<Override> overrides = const [],
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentClientIdProvider.overrideWith((ref) => 'client-1'),
        mealRepositoryProvider.overrideWithValue(repository),
        outboxQueueProvider
            .overrideWith(() => outboxQueue ?? FakeOutboxQueue()),
        outboxSenderProvider.overrideWith((ref) => FakeOutboxSender(ref)),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: screen),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
