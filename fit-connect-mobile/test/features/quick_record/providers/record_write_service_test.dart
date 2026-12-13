import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestException, SupabaseClient, User;

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/data/exercise_repository.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/data/meal_repository.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/utils/meal_estimation_payload.dart';
import 'package:fit_connect_mobile/features/messages/data/message_repository.dart';
import 'package:fit_connect_mobile/features/messages/providers/messages_provider.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/record_streak/data/record_streak_repository.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';
import 'package:fit_connect_mobile/features/records_overview/models/daily_nutrition_stat.dart';
import 'package:fit_connect_mobile/features/records_overview/providers/nutrition_trend_provider.dart';
import 'package:fit_connect_mobile/features/weight_records/data/weight_repository.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_rest_server.dart';
import '../../record_reminders/fake_record_reminder_sync.dart';
import '../fakes.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _trainerId = '11111111-1111-1111-1111-111111111111';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _messageId = '33333333-3333-4333-8333-333333333333';

const _weightPath = '/rest/v1/weight_records';
const _mealPath = '/rest/v1/meal_records';
const _exercisePath = '/rest/v1/exercise_records';
const _messagesPath = '/rest/v1/messages';
const _streakPath = '/rest/v1/rpc/get_record_streak';

/// 書き込み・送信の時間切れの確認を待たせない
const _writeTimeout = Duration(milliseconds: 300);

/// 端末の今の時刻（記録の連続の先取りが、送ってからの時間を数える起点）。日本時間 12-06 10:00:05
final _deviceNow = DateTime.parse('2026-12-06T10:00:05+09:00');

/// 直す・消す記録の日時（日本時間 12-06 7:30）
final _recordedAt = DateTime.parse('2026-12-05T22:30:00Z');

/// get_record_streak の行（DB の今日は 2026-12-06。今日はまだ・昨日まで 3 日続いている）
const _streakRows = [
  {
    'as_of_date': '2026-12-06',
    'recorded_today': false,
    'streak_until_yesterday': 3,
  },
];

/// 体重の直接記録（直す前の行）
WeightRecord _weightRecord({double weight = 64.8, String? notes = '朝イチ'}) =>
    WeightRecord(
      id: _recordId,
      clientId: _clientId,
      weight: weight,
      notes: notes,
      recordedAt: _recordedAt,
      source: 'manual',
      createdAt: _recordedAt,
      updatedAt: _recordedAt,
    );

/// 食事の直接記録（直す前の行）
MealRecord _mealRecord({
  String mealType = 'dinner',
  String? notes = '鮭の塩焼き',
  List<String>? images,
  double? calories,
  DateTime? recordedAt,
}) =>
    MealRecord(
      id: _recordId,
      clientId: _clientId,
      mealType: mealType,
      notes: notes,
      images: images,
      calories: calories,
      recordedAt: recordedAt ?? _recordedAt,
      source: 'manual',
      createdAt: _recordedAt,
      updatedAt: _recordedAt,
    );

/// 運動の直接記録（直す前の行）。距離・写真は、記録のシートの下書きに無い列
ExerciseRecord _exerciseRecord({
  String exerciseType = 'strength_training',
  String? memo = 'スクワット',
  int? duration = 30,
  double? calories = 200,
}) =>
    ExerciseRecord(
      id: _recordId,
      clientId: _clientId,
      exerciseType: exerciseType,
      memo: memo,
      images: const ['user-1/exercise.jpg'],
      duration: duration,
      distance: 3.2,
      calories: calories,
      recordedAt: _recordedAt,
      source: 'manual',
      createdAt: _recordedAt,
      updatedAt: _recordedAt,
    );

/// messages の 1 行（送信の応答・送り直しで読む既存の行）。送信時刻は日本時間の 12-06 10:00
Map<String, dynamic> _messageRow({
  String content = '#体重 64.8kg',
  List<String> tags = const ['#体重'],
}) =>
    {
      'id': _messageId,
      'sender_id': _clientId,
      'receiver_id': _trainerId,
      'sender_type': 'client',
      'receiver_type': 'trainer',
      'content': content,
      'image_urls': null,
      'tags': tags,
      'reply_to_message_id': null,
      'created_at': '2026-12-06T01:00:00Z',
      'read_at': null,
      'edited_at': null,
      'is_edited': false,
      'updated_at': '2026-12-06T01:00:00Z',
      'metadata': null,
    };

/// 同じ id の 2 回目の INSERT で PostgREST が返す本文（409）
const _duplicateMessage = {
  'code': '23505',
  'details': 'Key (id)=($_messageId) already exists.',
  'hint': null,
  'message': 'duplicate key value violates unique constraint "messages_pkey"',
};

/// DB の書き込みのガード（5.14）・RLS の拒否（403）
Map<String, dynamic> _rejection(String message) => {
      'code': '42501',
      'details': null,
      'hint': null,
      'message': message,
    };

final _monthStart = DateTime(2026, 12, 1);
final _monthEnd = DateTime(2026, 12, 31);

/// 記録タブ・ホームの画面の代わりに購読する provider（どれも自動破棄なので、購読して保つ）。
/// family は引数の違う 2 つ（引数の要るものは 1 つ）を購読して、family がまるごと読み直されることを確かめる。
///
/// 1 つ読むと記録の表への GET が 1 回。表ごとに 体重 4（一覧 2・最新・統計）、
/// 食事 4（一覧 2・月のカレンダー・今日の件数）、運動 7（一覧 2・今週の回数・種類ごとの回数・
/// 週のカレンダー・月のカレンダー・消費カロリーの合計）。記録の連続は RPC が 1 回
final List<ProviderListenable<Future<Object?>>> _screens = [
  weightRecordsProvider().future,
  weightRecordsProvider(period: PeriodFilter.week).future,
  latestWeightRecordProvider.future,
  weightStatsProvider().future,
  mealRecordsProvider().future,
  mealRecordsProvider(period: PeriodFilter.week).future,
  mealRecordCountsProvider(startDate: _monthStart, endDate: _monthEnd).future,
  todayMealCountProvider.future,
  exerciseRecordsProvider().future,
  exerciseRecordsProvider(period: PeriodFilter.week).future,
  weeklyExerciseCountProvider.future,
  exerciseTypeCountsProvider().future,
  weeklyExerciseDataProvider(
    startDate: DateTime(2026, 11, 30),
    endDate: DateTime(2026, 12, 6),
  ).future,
  exerciseRecordCountsProvider(startDate: _monthStart, endDate: _monthEnd)
      .future,
  exerciseTotalCaloriesProvider().future,
  recordStreakProvider.future,
];

/// 体重を保存したあとの読み直し（体重を読む 4 つと記録の連続）
const _weightReloaded = {'weight': 4, 'meal': 0, 'exercise': 0, 'streak': 1};

/// 食事を保存したあとの読み直し（食事を読む 4 つと記録の連続）
const _mealReloaded = {'weight': 0, 'meal': 4, 'exercise': 0, 'streak': 1};

/// 運動を保存したあとの読み直し（運動を読む 7 つと記録の連続）
const _exerciseReloaded = {'weight': 0, 'meal': 0, 'exercise': 7, 'streak': 1};

/// 読み直していない
const _notReloaded = {'weight': 0, 'meal': 0, 'exercise': 0, 'streak': 0};

/// ログインしている（ユーザーの id は顧客の id と同じ。clients.client_id は auth のユーザーの id）
class _SignedIn extends AuthNotifier {
  @override
  Future<User?> build() async => const User(
        id: _clientId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
}

/// ログインしていない
class _SignedOut extends AuthNotifier {
  @override
  Future<User?> build() async => null;
}

/// RecordWriteService（記録のシートの保存・送信）のテスト。
///
/// repository（体重・食事・運動・メッセージ・記録の連続）は、偽のサーバー（FakeSupabaseRestServer）へ向けた
/// 本物を使い、送る本文と、保存のあとに一覧の provider が読み直されること（GET の回数）を確かめる。
/// リマインダーの予約し直し・写真の保存は偽物（Supabase・端末の予約には出ない）
void main() {
  late FakeSupabaseRestServer server;
  late SupabaseClient client;
  late FakeRecordReminderSync sync;
  late FakeRecordPhotoStorage photos;

  setUp(() async {
    server = await FakeSupabaseRestServer.start();
    client = server.client();
    sync = FakeRecordReminderSync();
    photos = FakeRecordPhotoStorage();
    // 一覧・件数の読み取り（記録はまだ無い）と、記録の連続
    server
      ..respond(_weightPath, <Object?>[], method: 'GET')
      ..respond(_mealPath, <Object?>[], method: 'GET')
      ..respond(_exercisePath, <Object?>[], method: 'GET')
      ..respond(_streakPath, _streakRows);
  });

  tearDown(() async {
    await client.dispose();
    await server.close();
  });

  int count(String method, String path) =>
      server.requests.where((r) => r.method == method && r.path == path).length;

  /// 読み直しの問い合わせの数（表ごとの GET と、記録の連続の RPC）
  Map<String, int> reads() => {
        'weight': count('GET', _weightPath),
        'meal': count('GET', _mealPath),
        'exercise': count('GET', _exercisePath),
        'streak': count('POST', _streakPath),
      };

  /// [before] からの読み直しの数
  Map<String, int> readsSince(Map<String, int> before) {
    final now = reads();
    return {for (final key in now.keys) key: now[key]! - before[key]!};
  }

  /// 画面の代わりに購読している provider の読み込み（読み直し）が終わるのを待つ
  Future<void> settle(ProviderContainer container) =>
      Future.wait([for (final screen in _screens) container.read(screen)]);

  /// 偽物で差し替えた ProviderContainer を作り、ログインの状態と、画面の代わりに購読する provider の
  /// 最初の読み込みを終えておく
  Future<ProviderContainer> start({
    Duration refreshDelay = Duration.zero,
    bool signedIn = true,
    String? clientId = _clientId,
    String? trainerId = _trainerId,
  }) async {
    final AuthNotifier Function() auth =
        signedIn ? _SignedIn.new : _SignedOut.new;
    final container = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(auth),
      currentClientIdProvider.overrideWith((ref) => clientId),
      currentTrainerIdProvider.overrideWith((ref) => trainerId),
      weightRepositoryProvider.overrideWithValue(
        WeightRepository(client: client, writeTimeout: _writeTimeout),
      ),
      mealRepositoryProvider.overrideWithValue(
        MealRepository(client: client, writeTimeout: _writeTimeout),
      ),
      exerciseRepositoryProvider.overrideWithValue(
        ExerciseRepository(client: client, writeTimeout: _writeTimeout),
      ),
      messageRepositoryProvider.overrideWithValue(
        MessageRepository(client: client, timeout: _writeTimeout),
      ),
      recordStreakRepositoryProvider
          .overrideWithValue(RecordStreakRepository(client)),
      recordStreakTagOverlayProvider
          .overrideWith(() => RecordStreakTagOverlay(now: () => _deviceNow)),
      recordReminderSyncProvider.overrideWithValue(sync),
      recordPhotoStorageProvider.overrideWithValue(photos),
      recordWriteServiceProvider.overrideWith(
        (ref) => RecordWriteService(ref, refreshDelay: refreshDelay),
      ),
    ]);
    addTearDown(container.dispose);

    container.listen(authNotifierProvider, (_, __) {});
    await container.read(authNotifierProvider.future);
    for (final screen in _screens) {
      container.listen(screen, (_, __) {});
    }
    await settle(container);
    return container;
  }

  RecordWriteService serviceOf(ProviderContainer container) =>
      container.read(recordWriteServiceProvider);

  test('遅れた読み直しまで待つ長さの既定は 3 秒', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(RecordWriteService.defaultRefreshDelay, const Duration(seconds: 3));
    expect(
      container.read(recordWriteServiceProvider).refreshDelay,
      const Duration(seconds: 3),
    );
  });

  group('作成', () {
    test(
        '体重: 端末で決めた id で POST する（日時を選ばなければ recorded_at を送らない）。'
        'そのあと体重を読む provider（family はまるごと）と記録の連続を読み直し、'
        'リマインダーを record_saved で予約し直す', () async {
      server.respond(_weightPath, _weightRecord().toJson(),
          status: 201, method: 'POST');
      final container = await start();
      final before = reads();

      await serviceOf(container).createWeight(
        id: _recordId,
        draft: WeightDraft(weightKg: 64.8, note: ' 朝イチ '),
      );

      final post = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _weightPath);
      expect(post.body, {
        'id': _recordId,
        'client_id': _clientId,
        'weight': 64.8,
        'notes': '朝イチ',
        'source': 'manual',
      });
      expect(sync.refreshReasons, [RecordWriteService.reminderRefreshReason]);
      expect(RecordWriteService.reminderRefreshReason, 'record_saved');
      await settle(container);
      // 食事・運動の provider は読み直さない
      expect(readsSince(before), _weightReloaded);
    });

    test('体重: 日時を選んだら、時差付きの UTC（末尾 Z）で送る', () async {
      server.respond(_weightPath, _weightRecord().toJson(),
          status: 201, method: 'POST');
      final container = await start();
      // 日本の端末では UTC で前日の 22:30 になる時刻
      final recordedAt = DateTime(2026, 12, 6, 7, 30);

      await serviceOf(container).createWeight(
        id: _recordId,
        draft: WeightDraft(weightKg: 64.8),
        recordedAt: recordedAt,
      );

      final body = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _weightPath)
          .body! as Map<String, dynamic>;
      expect(body['recorded_at'], recordedAt.toUtc().toIso8601String());
      expect(body['recorded_at'], endsWith('Z'));
      expect(body['notes'], isNull);
      await settle(container);
    });

    test('食事: 写真が無く推定もしなければ、写真の列は null で、推定の列は 1 つも送らない', () async {
      server.respond(_mealPath, _mealRecord().toJson(),
          status: 201, method: 'POST');
      final container = await start();
      final before = reads();

      await serviceOf(container).createMeal(
        id: _recordId,
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
      );

      final post = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _mealPath);
      // estimated_by_ai などは DB の既定のまま（null を送らない）
      expect(post.body, {
        'id': _recordId,
        'client_id': _clientId,
        'meal_type': 'dinner',
        'notes': '鮭の塩焼き',
        'images': null,
        'source': 'manual',
      });
      expect(sync.refreshReasons, ['record_saved']);
      await settle(container);
      expect(readsSince(before), _mealReloaded);
    });

    test('食事: 上げ終えた写真のパス（画面の順）と推定の列と日時をそのまま送る', () async {
      server.respond(_mealPath, _mealRecord().toJson(),
          status: 201, method: 'POST');
      final container = await start();
      final estimateColumns = mealEstimationColumns(
        fakeMealEstimation,
        source: mealEstimationSource(hasImages: true),
      );
      final recordedAt = DateTime(2026, 12, 6, 12, 15);

      await serviceOf(container).createMeal(
        id: _recordId,
        draft: MealDraft(mealType: 'lunch'),
        imagePaths: ['user-1/ai/photo-2.jpg', 'user-1/photo-1.jpg'],
        estimateColumns: estimateColumns,
        recordedAt: recordedAt,
      );

      final post = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _mealPath);
      expect(post.body, {
        'id': _recordId,
        'client_id': _clientId,
        'meal_type': 'lunch',
        'notes': null,
        'images': ['user-1/ai/photo-2.jpg', 'user-1/photo-1.jpg'],
        'source': 'manual',
        'recorded_at': recordedAt.toUtc().toIso8601String(),
        'calories': 520.0,
        'protein_g': 28.5,
        'fat_g': 12.0,
        'carbs_g': 70.0,
        'ai_foods': [
          {
            'name': '鮭の塩焼き',
            'calories': 200.0,
            'protein_g': 22.0,
            'fat_g': 11.0,
            'carbs_g': 0.0,
          },
          {
            'name': 'ごはん',
            'calories': 320.0,
            'protein_g': 6.5,
            'fat_g': 1.0,
            'carbs_g': 70.0,
          },
        ],
        'estimated_by_ai': true,
        'ai_source': 'photo',
      });
      await settle(container);
    });

    test('運動: 時間は分（整数）・消費カロリーは小数で送る。そのあと運動を読む provider をすべて読み直す', () async {
      server.respond(_exercisePath, _exerciseRecord().toJson(),
          status: 201, method: 'POST');
      final container = await start();
      final before = reads();

      await serviceOf(container).createExercise(
        id: _recordId,
        draft: ExerciseDraft(
          exerciseType: 'strength_training',
          content: 'スクワット 3セット',
          minutes: 30,
          kcal: 200,
        ),
      );

      final post = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _exercisePath);
      expect(post.body, {
        'id': _recordId,
        'client_id': _clientId,
        'exercise_type': 'strength_training',
        'memo': 'スクワット 3セット',
        'duration': 30,
        'calories': 200.0,
        'source': 'manual',
      });
      expect(sync.refreshReasons, ['record_saved']);
      await settle(container);
      expect(readsSince(before), _exerciseReloaded);
    });

    test('食事を記録すると、食事の一覧を watch している provider（サマリの栄養の推移）も新しい記録で作り直される',
        () async {
      final container = await start();
      final trend = nutritionTrendProvider(period: PeriodFilter.threeMonths);
      container.listen(trend.future, (_, __) {});
      double totalCalories(List<DailyNutritionStat> days) =>
          days.fold(0, (sum, day) => sum + day.calories);
      expect(totalCalories(await container.read(trend.future)), 0);

      // 記録したあとの食事の一覧には、推定の値の入った行がある（期間の中の 2 日前）
      final recordedAt = DateTime.now().subtract(const Duration(days: 2));
      final saved = _mealRecord(calories: 520, recordedAt: recordedAt.toUtc());
      server
        ..respond(_mealPath, saved.toJson(), status: 201, method: 'POST')
        ..respond(_mealPath, [saved.toJson()], method: 'GET');

      await serviceOf(container).createMeal(
        id: _recordId,
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
        estimateColumns: mealEstimationColumns(
          fakeMealEstimation,
          source: mealEstimationSource(hasImages: false),
        ),
        recordedAt: recordedAt,
      );

      expect(totalCalories(await container.read(trend.future)), 520);
      await settle(container);
    });

    test('顧客が分からなければ、送らずに StateError（保存のあとの処理もしない）', () async {
      final container = await start(clientId: null);

      await expectLater(
        serviceOf(container).createWeight(
          id: _recordId,
          draft: WeightDraft(weightKg: 64.8),
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        serviceOf(container).createMeal(
          id: _recordId,
          draft: MealDraft(mealType: 'dinner'),
        ),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        serviceOf(container).createExercise(
          id: _recordId,
          draft: ExerciseDraft(exerciseType: 'cardio'),
        ),
        throwsA(isA<StateError>()),
      );

      expect(server.requests.where((r) => r.method != 'GET'), isEmpty);
      expect(sync.refreshReasons, isEmpty);
    });
  });

  group('更新', () {
    test('体重: 変えた列だけを送る（ひとことは前後の空白を除いて比べ、空にしたら null）。そのあと読み直す', () async {
      server.respond(
          _weightPath, _weightRecord(weight: 65, notes: null).toJson(),
          method: 'PATCH');
      final container = await start();
      final before = reads();

      await serviceOf(container).updateWeight(
        original: _weightRecord(weight: 64.8, notes: '朝イチ'),
        draft: WeightDraft(weightKg: 65.0, note: '   '),
      );

      final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.path, _weightPath);
      expect(patch.query['id'], 'eq.$_recordId');
      expect(patch.body, {'weight': 65.0, 'notes': null});
      expect(sync.refreshReasons, ['record_saved']);
      await settle(container);
      expect(readsSince(before), _weightReloaded);
    });

    test(
        '何も変えていなければ（空白だけの違い・日時を渡さない・同じ時刻）、何も送らずに成功し、'
        '保存のあとの処理もしない', () async {
      final container = await start();
      final service = serviceOf(container);
      final requests = server.requests.length;
      final before = reads();

      await service.updateWeight(
        original: _weightRecord(),
        draft: WeightDraft(weightKg: 64.8, note: ' 朝イチ '),
      );
      // 同じ時刻（端末のローカルの表し方でも同じ瞬間）
      await service.updateWeight(
        original: _weightRecord(),
        draft: WeightDraft(weightKg: 64.8, note: '朝イチ'),
        recordedAt: _recordedAt.toLocal(),
      );
      await service.updateMeal(
        original: _mealRecord(images: const ['user-1/a.jpg']),
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き '),
        imagePaths: const ['user-1/a.jpg'],
      );
      // 消費カロリーは小数の列。下書きの整数 200 と元の 200.0 は同じ
      await service.updateExercise(
        original: _exerciseRecord(),
        draft: ExerciseDraft(
          exerciseType: 'strength_training',
          content: 'スクワット',
          minutes: 30,
          kcal: 200,
        ),
      );

      expect(server.requests.length, requests);
      expect(sync.refreshReasons, isEmpty);
      expect(photos.deleted, isEmpty);
      await settle(container);
      expect(readsSince(before), _notReloaded);
    });

    test('日時を変えたら、時差付きの UTC（末尾 Z）で送る', () async {
      server.respond(_weightPath, _weightRecord().toJson(), method: 'PATCH');
      final container = await start();
      final moved = DateTime(2026, 12, 6, 6, 45);

      await serviceOf(container).updateWeight(
        original: _weightRecord(),
        draft: WeightDraft(weightKg: 64.8, note: '朝イチ'),
        recordedAt: moved,
      );

      final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.body, {'recorded_at': moved.toUtc().toIso8601String()});
      await settle(container);
    });

    test('食事: 区分・内容・写真の変えた列だけを送り、成功したあとで外した写真をストレージから消す', () async {
      server.respond(_mealPath, _mealRecord().toJson(), method: 'PATCH');
      final container = await start();
      final before = reads();

      await serviceOf(container).updateMeal(
        original: _mealRecord(
          mealType: 'dinner',
          notes: '鮭の塩焼き',
          images: const ['user-1/a.jpg', 'user-1/b.jpg'],
        ),
        draft: MealDraft(mealType: 'lunch', content: ''),
        imagePaths: const ['user-1/b.jpg', 'user-1/ai/c.jpg'],
      );

      final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.path, _mealPath);
      expect(patch.query['id'], 'eq.$_recordId');
      expect(patch.body, {
        'meal_type': 'lunch',
        'notes': null,
        'images': ['user-1/b.jpg', 'user-1/ai/c.jpg'],
      });
      expect(photos.deleted, ['user-1/a.jpg']);
      expect(sync.refreshReasons, ['record_saved']);
      await settle(container);
      expect(readsSince(before), _mealReloaded);
    });

    test('食事: 写真の並びを変えただけでも送る（消す写真は無い）', () async {
      server.respond(_mealPath, _mealRecord().toJson(), method: 'PATCH');
      final container = await start();

      await serviceOf(container).updateMeal(
        original: _mealRecord(images: const ['user-1/a.jpg', 'user-1/b.jpg']),
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
        imagePaths: const ['user-1/b.jpg', 'user-1/a.jpg'],
      );

      final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.body, {
        'images': ['user-1/b.jpg', 'user-1/a.jpg'],
      });
      expect(photos.deleted, isEmpty);
      await settle(container);
    });

    test(
        '食事: 写真なしは、元の行の null と空の配列（メッセージから作られた行）を同じとみなす。'
        '写真を全部外したら null を送る', () async {
      server.respond(_mealPath, _mealRecord().toJson(), method: 'PATCH');
      final container = await start();
      final service = serviceOf(container);
      final draft = MealDraft(mealType: 'dinner', content: '鮭の塩焼き');

      await service.updateMeal(
        original: _mealRecord(images: null),
        draft: draft,
        imagePaths: const [],
      );
      await service.updateMeal(
        original: _mealRecord(images: const []),
        draft: draft,
        imagePaths: const [],
      );
      expect(server.requests.where((r) => r.method == 'PATCH'), isEmpty);

      await service.updateMeal(
        original: _mealRecord(images: const ['user-1/a.jpg']),
        draft: draft,
        imagePaths: const [],
      );

      final patch = server.requests.singleWhere((r) => r.method == 'PATCH');
      expect(patch.body, {'images': null});
      expect(photos.deleted, ['user-1/a.jpg']);
      await settle(container);
    });

    test('食事: 直せなかったら、外した写真を消さず、保存のあとの処理もしない', () async {
      server.respond(
        _mealPath,
        _rejection('RECORDS_COLUMN_LOCKED'),
        status: 403,
        method: 'PATCH',
      );
      final container = await start();
      final before = reads();

      await expectLater(
        serviceOf(container).updateMeal(
          original: _mealRecord(images: const ['user-1/a.jpg']),
          draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
          imagePaths: const [],
        ),
        throwsA(isA<PostgrestException>()),
      );

      expect(photos.deleted, isEmpty);
      expect(sync.refreshReasons, isEmpty);
      await settle(container);
      expect(readsSince(before), _notReloaded);
    });

    test(
        '運動: 種類・内容・時間・消費カロリーの変えた列だけを送り、下書きに無い列（距離・写真）は送らない。'
        '空にしたら null', () async {
      server.respond(_exercisePath, _exerciseRecord().toJson(),
          method: 'PATCH');
      final container = await start();
      final service = serviceOf(container);
      final before = reads();

      await service.updateExercise(
        original: _exerciseRecord(),
        draft: ExerciseDraft(
          exerciseType: 'cardio',
          content: 'スクワット',
          minutes: 45,
          kcal: 200,
        ),
      );
      await service.updateExercise(
        original: _exerciseRecord(),
        draft: ExerciseDraft(
          exerciseType: 'strength_training',
          content: ' ',
          kcal: 250,
        ),
      );

      final patches =
          server.requests.where((r) => r.method == 'PATCH').toList();
      expect(patches.map((r) => r.path), [_exercisePath, _exercisePath]);
      expect(patches.map((r) => r.query['id']), everyElement('eq.$_recordId'));
      expect(patches.map((r) => r.body), [
        {'exercise_type': 'cardio', 'duration': 45},
        {'memo': null, 'duration': null, 'calories': 250.0},
      ]);
      expect(sync.refreshReasons, ['record_saved', 'record_saved']);
      await settle(container);
      expect(readsSince(before), {
        'weight': 0,
        'meal': 0,
        'exercise': 14,
        'streak': 2,
      });
    });
  });

  group('削除', () {
    for (final (kind, path, reloaded) in [
      (RecordKind.weight, _weightPath, _weightReloaded),
      (RecordKind.meal, _mealPath, _mealReloaded),
      (RecordKind.exercise, _exercisePath, _exerciseReloaded),
    ]) {
      test('${kind.name}: id で絞って DELETE し、そのあと読み直してリマインダーを予約し直す', () async {
        // PostgREST は返す行を頼まない DELETE に、消えた件数によらず 204 を返す（もう無い行でも成功）
        server.respond(path, null, status: 204, method: 'DELETE');
        final container = await start();
        final before = reads();

        await serviceOf(container).deleteRecord(kind: kind, id: _recordId);

        final delete = server.requests.singleWhere((r) => r.method == 'DELETE');
        expect(delete.path, path);
        expect(delete.query['id'], 'eq.$_recordId');
        expect(photos.deleted, isEmpty);
        expect(sync.refreshReasons, ['record_saved']);
        await settle(container);
        expect(readsSince(before), reloaded);
      });
    }

    test('食事: 消せたあとで、記録の写真をストレージから消す', () async {
      server.respond(_mealPath, null, status: 204, method: 'DELETE');
      final container = await start();

      await serviceOf(container).deleteRecord(
        kind: RecordKind.meal,
        id: _recordId,
        imagePaths: const ['user-1/a.jpg', 'user-1/ai/b.jpg'],
      );

      expect(photos.deleted, ['user-1/a.jpg', 'user-1/ai/b.jpg']);
      await settle(container);
    });

    test('写真を消せなくても（ストレージの失敗）、削除は成功のまま', () async {
      server.respond(_mealPath, null, status: 204, method: 'DELETE');
      photos.deleteError = StateError('storage is down');
      final container = await start();

      await serviceOf(container).deleteRecord(
        kind: RecordKind.meal,
        id: _recordId,
        imagePaths: const ['user-1/a.jpg'],
      );

      expect(photos.deleted, ['user-1/a.jpg']);
      expect(sync.refreshReasons, ['record_saved']);
      await settle(container);
    });

    test('消せなかったら（ガードの拒否）、写真を消さず、保存のあとの処理もしない', () async {
      server.respond(
        _mealPath,
        _rejection('RECORDS_DELETE_FORBIDDEN'),
        status: 403,
        method: 'DELETE',
      );
      final container = await start();
      final before = reads();

      await expectLater(
        serviceOf(container).deleteRecord(
          kind: RecordKind.meal,
          id: _recordId,
          imagePaths: const ['user-1/a.jpg'],
        ),
        throwsA(isA<PostgrestException>()),
      );

      expect(photos.deleted, isEmpty);
      expect(sync.refreshReasons, isEmpty);
      await settle(container);
      expect(readsSince(before), _notReloaded);
    });
  });

  group('トレーナーにも送る', () {
    test(
        'メッセージを POST し（端末で決めた id・本文・タグ・写真・metadata）、送れたあとの処理を 1 回動かし、'
        'refreshDelay のあとで送った種類の記録と記録の連続を読み直す', () async {
      server.respond(
        _messagesPath,
        _messageRow(content: '#食事:夕食 鮭の塩焼き', tags: ['#食事:夕食']),
        status: 201,
        method: 'POST',
      );
      final container = await start();
      final before = reads();
      final metadata = mealEstimationMetadata(
        fakeMealEstimation,
        source: mealEstimationSource(hasImages: true),
      );

      await serviceOf(container).sendToTrainer(
        messageId: _messageId,
        kind: RecordKind.meal,
        text: '#食事:夕食 鮭の塩焼き',
        tags: ['#食事:夕食'],
        imagePaths: ['user-1/ai/photo-1.jpg'],
        metadata: metadata,
      );

      final post = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _messagesPath);
      expect(post.body, {
        'id': _messageId,
        'sender_id': _clientId,
        'receiver_id': _trainerId,
        'sender_type': 'client',
        'receiver_type': 'trainer',
        'content': '#食事:夕食 鮭の塩焼き',
        'image_urls': ['user-1/ai/photo-1.jpg'],
        'tags': ['#食事:夕食'],
        'reply_to_message_id': null,
        'is_edited': false,
        'metadata': metadata,
      });
      // 送れたあとの処理: リマインダーの推定（送ったタグ）と、記録の連続の先取り（サーバーの送信時刻の日付）。
      // 予約し直しは onMessageSent が扱うので、refresh は呼ばない
      expect(sync.sentTags, [
        ['#食事:夕食'],
      ]);
      expect(sync.refreshReasons, isEmpty);
      final overlay = container.read(recordStreakTagOverlayProvider);
      expect(overlay?.clientId, _clientId);
      expect(overlay?.jstDateKey, '2026-12-06');
      // 記録はサーバーがあとで作るので、送った直後には読み直さない
      expect(readsSince(before), _notReloaded);

      // refreshDelay（0）を過ぎると読み直す
      await Future<void>.delayed(Duration.zero);
      await settle(container);
      expect(readsSince(before), _mealReloaded);
    });

    test('写真が無ければ image_urls は null、metadata が無ければ送らない', () async {
      server.respond(_messagesPath, _messageRow(), status: 201, method: 'POST');
      final container = await start();

      await serviceOf(container).sendToTrainer(
        messageId: _messageId,
        kind: RecordKind.weight,
        text: '#体重 64.8kg',
        tags: ['#体重'],
        imagePaths: const [],
      );

      final post = server.requests
          .singleWhere((r) => r.method == 'POST' && r.path == _messagesPath);
      expect(post.body, {
        'id': _messageId,
        'sender_id': _clientId,
        'receiver_id': _trainerId,
        'sender_type': 'client',
        'receiver_type': 'trainer',
        'content': '#体重 64.8kg',
        'image_urls': null,
        'tags': ['#体重'],
        'reply_to_message_id': null,
        'is_edited': false,
      });
      await Future<void>.delayed(Duration.zero);
      await settle(container);
    });

    test('refreshDelay を過ぎるまでは読み直さない', () async {
      server.respond(_messagesPath, _messageRow(), status: 201, method: 'POST');
      final container =
          await start(refreshDelay: const Duration(milliseconds: 100));
      final before = reads();

      await serviceOf(container).sendToTrainer(
        messageId: _messageId,
        kind: RecordKind.weight,
        text: '#体重 64.8kg',
        tags: ['#体重'],
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await settle(container);
      expect(readsSince(before), _notReloaded);

      await Future<void>.delayed(const Duration(milliseconds: 150));
      await settle(container);
      expect(readsSince(before), _weightReloaded);
    });

    test(
        '同じメッセージで 2 回目に送れた（送り直しで既存の行が返った）ときは、'
        '送れたあとの処理も遅れた読み直しももう動かさない', () async {
      server.respond(_messagesPath, _messageRow(), status: 201, method: 'POST');
      final container = await start();
      final service = serviceOf(container);
      final before = reads();
      Future<void> send() => service.sendToTrainer(
            messageId: _messageId,
            kind: RecordKind.weight,
            text: '#体重 64.8kg',
            tags: ['#体重'],
          );

      await send();
      // 2 回目: 同じ id の INSERT は主キーの重複になり、repository が前の行を読んで返す
      server
        ..respond(_messagesPath, _duplicateMessage, status: 409, method: 'POST')
        ..respond(_messagesPath, [_messageRow()], method: 'GET');
      await send();
      await Future<void>.delayed(Duration.zero);
      await settle(container);

      expect(
        server.requests
            .where((r) => r.path == _messagesPath)
            .map((r) => r.method),
        ['POST', 'POST', 'GET'],
      );
      expect(sync.sentTags, [
        ['#体重'],
      ]);
      expect(readsSince(before), _weightReloaded);
    });

    test('時間切れのあと同じ id で送り直し、前の試行の行が返ったら、送れたあとの処理はそのとき 1 回だけ', () async {
      server.hang(_messagesPath, method: 'POST');
      final container = await start();
      final service = serviceOf(container);
      final before = reads();
      Future<void> send() => service.sendToTrainer(
            messageId: _messageId,
            kind: RecordKind.weight,
            text: '#体重 64.8kg',
            tags: ['#体重'],
          );

      await expectLater(send(), throwsA(isA<TimeoutException>()));
      expect(sync.sentTags, isEmpty);
      expect(container.read(recordStreakTagOverlayProvider), isNull);

      // 前の試行はサーバーに届いていた
      server
        ..respond(_messagesPath, _duplicateMessage, status: 409, method: 'POST')
        ..respond(_messagesPath, [_messageRow()], method: 'GET');
      await send();
      await Future<void>.delayed(Duration.zero);
      await settle(container);

      expect(sync.sentTags, [
        ['#体重'],
      ]);
      expect(container.read(recordStreakTagOverlayProvider), isNotNull);
      expect(readsSince(before), _weightReloaded);
    });

    test('送れなかったら、例外がそのまま届き、送れたあとの処理も読み直しもしない', () async {
      server.respond(
        _messagesPath,
        _rejection(
            'new row violates row-level security policy for table "messages"'),
        status: 403,
        method: 'POST',
      );
      final container = await start();
      final before = reads();

      await expectLater(
        serviceOf(container).sendToTrainer(
          messageId: _messageId,
          kind: RecordKind.weight,
          text: '#体重 64.8kg',
          tags: ['#体重'],
        ),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', '42501'),
        ),
      );

      expect(sync.sentTags, isEmpty);
      expect(container.read(recordStreakTagOverlayProvider), isNull);
      await Future<void>.delayed(Duration.zero);
      await settle(container);
      expect(readsSince(before), _notReloaded);
    });

    test('provider が破棄されたら、待っている遅れた読み直しを止める', () async {
      server.respond(_messagesPath, _messageRow(), status: 201, method: 'POST');
      final container =
          await start(refreshDelay: const Duration(milliseconds: 50));
      final before = reads();

      await serviceOf(container).sendToTrainer(
        messageId: _messageId,
        kind: RecordKind.weight,
        text: '#体重 64.8kg',
        tags: ['#体重'],
      );
      container.invalidate(recordWriteServiceProvider);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      await settle(container);

      // 送れたあとの処理は送れたときに動いている。読み直しは止まった
      expect(sync.sentTags, [
        ['#体重'],
      ]);
      expect(readsSince(before), _notReloaded);
    });

    test('ログインしていない・担当のトレーナーが分からないときは、送らずに StateError', () async {
      final signedOut = await start(signedIn: false);
      await expectLater(
        serviceOf(signedOut).sendToTrainer(
          messageId: _messageId,
          kind: RecordKind.weight,
          text: '#体重 64.8kg',
          tags: ['#体重'],
        ),
        throwsA(isA<StateError>()),
      );

      final noTrainer = await start(trainerId: null);
      await expectLater(
        serviceOf(noTrainer).sendToTrainer(
          messageId: _messageId,
          kind: RecordKind.weight,
          text: '#体重 64.8kg',
          tags: ['#体重'],
        ),
        throwsA(isA<StateError>()),
      );

      expect(server.requests.where((r) => r.path == _messagesPath), isEmpty);
      expect(sync.sentTags, isEmpty);
    });
  });

  group('失敗', () {
    test(
        'DB の書き込みのガードの拒否（42501）は、そのまま届き（拒否として見分けられる）、'
        '保存のあとの処理は動かない', () async {
      server.respond(
        _weightPath,
        _rejection('RECORDS_RECORDED_AT_OUT_OF_RANGE'),
        status: 403,
        method: 'POST',
      );
      final container = await start();
      final before = reads();

      Object? error;
      try {
        await serviceOf(container).createWeight(
          id: _recordId,
          draft: WeightDraft(weightKg: 64.8),
          recordedAt: DateTime(2026, 10, 1, 7),
        );
      } catch (e) {
        error = e;
      }

      expect(
        error,
        isA<PostgrestException>().having((e) => e.code, 'code', '42501').having(
            (e) => e.message, 'message', 'RECORDS_RECORDED_AT_OUT_OF_RANGE'),
      );
      expect(recordWriteRejectionOf(error!)?.isRecordedAtOutOfRange, isTrue);
      expect(sync.refreshReasons, isEmpty);
      await settle(container);
      expect(readsSince(before), _notReloaded);
    });

    test('時間切れ（TimeoutException）もそのまま届き、保存のあとの処理は動かない', () async {
      server.hang(_exercisePath, method: 'PATCH');
      final container = await start();
      final before = reads();

      await expectLater(
        serviceOf(container).updateExercise(
          original: _exerciseRecord(),
          draft: ExerciseDraft(exerciseType: 'cardio'),
        ),
        throwsA(isA<TimeoutException>()),
      );

      expect(sync.refreshReasons, isEmpty);
      await settle(container);
      expect(readsSince(before), _notReloaded);
    });
  });
}
