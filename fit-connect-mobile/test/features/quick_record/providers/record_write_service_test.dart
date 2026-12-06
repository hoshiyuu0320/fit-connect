import 'dart:async';
import 'dart:io';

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
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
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
import '../../outbox/fakes.dart';
import '../../outbox/services/sender_fakes.dart';
import '../../record_reminders/fake_record_reminder_sync.dart';
import '../fakes.dart';

/// ログインしているユーザー（送信キューのアカウント。送信キューのテストでは顧客の id と分けて、項目の uid と
/// client_id がどこから来るかを確かめる）
const _userId = '55555555-5555-4555-8555-555555555555';
const _clientId = '22222222-2222-2222-2222-222222222222';
const _trainerId = '11111111-1111-1111-1111-111111111111';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _otherRecordId = '66666666-6666-4666-8666-666666666666';
const _messageId = '33333333-3333-4333-8333-333333333333';

const _weightPath = '/rest/v1/weight_records';
const _mealPath = '/rest/v1/meal_records';
const _exercisePath = '/rest/v1/exercise_records';
const _messagesPath = '/rest/v1/messages';
const _streakPath = '/rest/v1/rpc/get_record_streak';

/// 本物の repository の書き込み・送信の時間切れ（確認を待たせない）
const _writeTimeout = Duration(milliseconds: 300);

/// 端末の今の時刻（記録の連続の先取りが、送ってからの時間を数える起点）。日本時間 12-06 10:00:05
final _deviceNow = DateTime.parse('2026-12-06T10:00:05+09:00');

/// 「記録する」を押した時刻（service の now。端末のローカルの時刻）
final _pressedAt = DateTime(2026, 12, 6, 7, 31);

/// 直す・消す記録の日時（日本時間 12-06 7:30）
final _recordedAt = DateTime.parse('2026-12-05T22:30:00Z');

/// 項目の id の形（UUID v4）
final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// 通信の失敗（つながらない）
const _offline = SocketException('Connection refused');

/// 5.14 のガードの拒否（日時の範囲の外）
const _outOfRange = PostgrestException(
  message: 'RECORDS_RECORDED_AT_OUT_OF_RANGE',
  code: '42501',
);

/// 5.14 のガードの拒否（直せない列）
const _columnLocked = PostgrestException(
  message: 'RECORDS_COLUMN_LOCKED',
  code: '42501',
);

/// RLS の拒否
const _rlsRejected = PostgrestException(
  message: 'new row violates row-level security policy',
  code: '42501',
);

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

/// キューに前からある項目（[_recordId] の記録への作成・編集）
OutboxItem _queuedItem({
  String id = 'item-1',
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  Map<String, Object?> values = const {'weight': 64.8, 'notes': null},
  List<OutboxPhoto>? photos,
  OutboxState state = OutboxState.pending,
  int attempts = 0,
  String? lastReason,
}) =>
    OutboxItem(
      id: id,
      uid: _userId,
      clientId: _clientId,
      kind: kind,
      operation: operation,
      recordId: _recordId,
      values: values,
      pressedAt: DateTime.utc(2026, 12, 5, 21),
      photos: photos,
      state: state,
      attempts: attempts,
      lastReason: lastReason,
      queuedAt: DateTime.utc(2026, 12, 5, 21),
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

/// 読み直していない
const _notReloaded = {'weight': 0, 'meal': 0, 'exercise': 0, 'streak': 0};

/// ログインしている（ユーザーの id は [userId]）
class _SignedIn extends AuthNotifier {
  _SignedIn(this.userId);

  final String userId;

  @override
  Future<User?> build() async => User(
        id: userId,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
}

/// ログインしていない
class _SignedOut extends AuthNotifier {
  @override
  Future<User?> build() async => null;
}

/// 写真のコピーを、写真のフォルダに本当に作る FakeOutboxStore（送る係がコピーを上げられるように）。
/// [failSaveWhen] が true を返す保存は、端末に書けない（OutboxStorageException）
class _CopyingOutboxStore extends FakeOutboxStore {
  _CopyingOutboxStore({required super.root});

  bool Function(List<OutboxItem> items)? failSaveWhen;

  @override
  Future<String> copyPhoto(String uid, File source) async {
    final photoId = await super.copyPhoto(uid, source);
    photoFileOf(uid, photoId)
      ..createSync(recursive: true)
      ..writeAsBytesSync(source.readAsBytesSync());
    return photoId;
  }

  @override
  Future<void> save(String uid, List<OutboxItem> items) async {
    if (failSaveWhen?.call(items) ?? false) {
      throw const OutboxStorageException('端末に書けませんでした');
    }
    return super.save(uid, items);
  }
}

/// リマインダーの予約し直しを [events] にも残す（キューに入れる・送るとの順番を確かめる）
class _EventReminderSync extends FakeRecordReminderSync {
  _EventReminderSync(this.events);

  final List<String> events;

  @override
  Future<void> refresh({required String reason}) {
    events.add('refresh:$reason');
    return super.refresh(reason: reason);
  }
}

/// RecordWriteService（記録のシートの保存・送信）のテスト。
///
/// 作成・編集・削除は送信キューに通る: キュー（OutboxQueue）と送る係（OutboxSender）は本物で、
/// 端末の保存（写真のコピーは一時フォルダに作る）・repository（体重・食事・運動）・写真の保存・リマインダー・
/// 間隔のタイマーは偽物。キューに入れた項目（端末の保存に書かれた中身）と、送る係が書いたものを確かめる。
///
/// 「偽のサーバー」の group は、repository に偽のサーバー（FakeSupabaseRestServer）へ向けた本物を使い、
/// 届いたあとの読み直し（GET の回数）と「トレーナーにも送る」（10.2 のまま）を確かめる
void main() {
  late Directory temp;
  late _CopyingOutboxStore store;
  late List<String> events;
  late EventRecordPhotoStorage photos;
  late FakeRecordWrites repos;
  late _EventReminderSync sync;
  late FakeTimers timers;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('record_write_service_test');
    store = _CopyingOutboxStore(root: '${temp.path}/outbox');
    events = <String>[];
    photos = EventRecordPhotoStorage(events, userId: _userId);
    repos = FakeRecordWrites(events);
    sync = _EventReminderSync(events);
    timers = FakeTimers();
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  /// 送信キュー・送る係・リマインダー・写真の保存の override（送る係の、ログイン中の uid は [sessionUid]）
  List<Override> outboxOverrides({required String? sessionUid}) => [
        outboxStoreProvider.overrideWithValue(store),
        recordPhotoStorageProvider.overrideWithValue(photos),
        recordReminderSyncProvider.overrideWithValue(sync),
        outboxSenderProvider.overrideWith(
          (ref) => OutboxSender(
            ref,
            createTimer: timers.create,
            currentUid: () => sessionUid,
          ),
        ),
      ];

  /// ログインとキューの読み込みを終え、[startSender] なら送る係を start しておく（その回の終わりまで待つ）
  Future<void> prepare(ProviderContainer container, bool startSender) async {
    container
      ..listen(authNotifierProvider, (_, __) {})
      ..listen(outboxQueueProvider, (_, __) {});
    await container.read(authNotifierProvider.future);
    await container.read(outboxQueueProvider.notifier).whenLoaded();
    if (!startSender) return;
    final sender = container.read(outboxSenderProvider);
    sender.start();
    await sender.idle;
  }

  /// 送信キューに通す作成・編集・削除のテストの container（repository は偽物の [repos]）。
  /// [queued] はキューに前からある項目
  Future<ProviderContainer> startQueue({
    bool signedIn = true,
    String? clientId = _clientId,
    Duration queueWait = recordQueueWait,
    bool startSender = true,
    List<OutboxItem> queued = const [],
  }) async {
    if (queued.isNotEmpty) store.files[_userId] = queued;
    final AuthNotifier Function() auth =
        signedIn ? () => _SignedIn(_userId) : _SignedOut.new;
    final container = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(auth),
      currentClientIdProvider.overrideWith((ref) => clientId),
      weightRepositoryProvider.overrideWithValue(repos.weight),
      mealRepositoryProvider.overrideWithValue(repos.meal),
      exerciseRepositoryProvider.overrideWithValue(repos.exercise),
      ...outboxOverrides(sessionUid: signedIn ? _userId : null),
      recordWriteServiceProvider.overrideWith(
        (ref) => RecordWriteService(
          ref,
          queueWait: queueWait,
          now: () => _pressedAt,
        ),
      ),
    ]);
    addTearDown(container.dispose);
    await prepare(container, startSender);
    return container;
  }

  RecordWriteService serviceOf(ProviderContainer container) =>
      container.read(recordWriteServiceProvider);

  OutboxSender senderOf(ProviderContainer container) =>
      container.read(outboxSenderProvider);

  List<OutboxItem> queuedItems(ProviderContainer container) =>
      container.read(outboxQueueProvider).items;

  /// キューに入れた項目（項目の id ごとに、端末の保存に最初に書かれたときの中身。書かれた順）
  List<OutboxItem> enqueuedItems() {
    final seen = <String, OutboxItem>{};
    for (final save in store.saves) {
      for (final item in save.items) {
        seen.putIfAbsent(item.id, () => item);
      }
    }
    return seen.values.toList();
  }

  /// キューに入れた、ただ 1 つの項目
  OutboxItem enqueuedItem() => enqueuedItems().single;

  /// 書き込み（`'<method>:<recordId>'`。呼ばれた順）
  List<String> writesOf() =>
      [for (final write in repos.writes) '${write.method}:${write.recordId}'];

  /// 選んだ写真（ピッカーの一時ファイルの代わり）
  File pickedPhoto(String name) =>
      File('${temp.path}/$name')..writeAsBytesSync(const [0xFF, 0xD8, 0xFF]);

  test('待つ長さの既定は 5 秒（recordQueueWait）、遅れた読み直しまでの既定は 3 秒', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final service = container.read(recordWriteServiceProvider);

    expect(recordQueueWait, const Duration(seconds: 5));
    expect(service.queueWait, recordQueueWait);
    expect(RecordWriteService.defaultRefreshDelay, const Duration(seconds: 3));
    expect(service.refreshDelay, const Duration(seconds: 3));
    expect(RecordWriteService.queuedReminderReason, 'record_queued');
    expect(RecordWriteService.rejectedReminderReason, 'record_rejected');
  });

  group('作成', () {
    test(
        '体重: まず端末のキューに書き（項目の id は新しい UUID v4・アカウントはキューの uid・顧客は今の顧客・'
        '押した時刻は今〈UTC〉）、リマインダーを record_queued で予約し直してから、送る係が送る。'
        '待つ長さのうちに届けば delivered', () async {
      final container = await startQueue();
      List<OutboxItem>? savedAtWrite;
      repos.onWrite = (_) => savedAtWrite = store.files[_userId];

      final outcome = await serviceOf(container).createWeight(
        id: _recordId,
        draft: WeightDraft(weightKg: 64.8, note: ' 朝イチ '),
      );

      expect(outcome, RecordSubmitOutcome.delivered);
      final item = enqueuedItem();
      expect(item.id, matches(_uuidV4));
      expect(item.uid, _userId);
      expect(item.clientId, _clientId);
      expect(item.kind, RecordKind.weight);
      expect(item.operation, OutboxOperation.create);
      expect(item.recordId, _recordId);
      expect(item.values, {'weight': 64.8, 'notes': '朝イチ'});
      expect(item.recordedAt, isNull);
      expect(item.pressedAt, _pressedAt.toUtc());
      expect(item.queuedAt, _pressedAt.toUtc());
      expect(item.photos, isNull);
      expect(item.deleteOnSuccess, isEmpty);
      expect(item.state, OutboxState.pending);
      expect(item.attempts, 0);
      // 送る前に、端末のファイルに書いてある（送信中）
      expect(savedAtWrite?.single.id, item.id);
      expect(savedAtWrite?.single.state, OutboxState.sending);
      // 1 回目は日時を送らない（サーバーの時刻）。顧客は項目の clientId
      expect(repos.writes.single.args, {
        'clientId': _clientId,
        'weight': 64.8,
        'notes': '朝イチ',
        'recordedAt': null,
      });
      // 届いたあとの読み直し・リマインダーは送る係（record_saved）
      expect(events, [
        'refresh:record_queued',
        'createWeight:$_recordId',
        'refresh:record_saved',
      ]);
      expect(queuedItems(container), isEmpty);
      expect(store.files[_userId], isEmpty);
    });

    test('日時を選んだら、項目の日時（UTC）にし、1 回目からその日時で書く', () async {
      final container = await startQueue();
      // 日本の端末では UTC で前日になる時刻
      final recordedAt = DateTime(2026, 12, 6, 7, 30);

      await serviceOf(container).createWeight(
        id: _recordId,
        draft: WeightDraft(weightKg: 64.8),
        recordedAt: recordedAt,
      );

      final item = enqueuedItem();
      expect(item.recordedAt, recordedAt.toUtc());
      expect(item.recordedAt!.isUtc, isTrue);
      expect(item.values, {'weight': 64.8, 'notes': null});
      expect(repos.writes.single.args['recordedAt'], recordedAt.toUtc());
    });

    test(
        '食事: 区分・内容を values に入れる（空の内容は null）。写真が無ければ項目の写真は null、'
        '推定しなければ推定の列は入れない。推定したら推定の列も values に入れる', () async {
      final container = await startQueue();
      final service = serviceOf(container);
      final columns = mealEstimationColumns(
        fakeMealEstimation,
        source: mealEstimationSource(hasImages: false),
      )!;

      await service.createMeal(
        id: _recordId,
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
      );
      await service.createMeal(
        id: _otherRecordId,
        draft: MealDraft(mealType: 'lunch', content: ' '),
        estimateColumns: columns,
      );

      final items = enqueuedItems();
      expect(items, hasLength(2));
      expect(items[0].values, {'meal_type': 'dinner', 'notes': '鮭の塩焼き'});
      expect(items[0].photos, isNull);
      expect(items[1].values, {
        ...columns,
        'meal_type': 'lunch',
        'notes': null,
      });
      expect(items[1].id, isNot(items[0].id));
      expect(writesOf(), [
        'createMeal:$_recordId',
        'createMeal:$_otherRecordId',
      ]);
      expect(repos.writes[0].args['images'], isNull);
      expect(repos.writes[0].args['estimateColumns'], isNull);
      expect(repos.writes[1].args['estimateColumns'], columns);
      expect(repos.writes[1].args['notes'], isNull);
    });

    test(
        '食事の写真: 選んだ写真は端末のキューへコピーし（local）、もうストレージにある写真（推定に使った写真）は'
        'そのまま（stored）。送る係が決めたパスへ上げてから書き、届いたらコピーを消す', () async {
      final container = await startQueue();
      final picked = pickedPhoto('picked.jpg');

      final outcome = await serviceOf(container).createMeal(
        id: _recordId,
        draft: MealDraft(mealType: 'dinner'),
        photos: [
          const OutboxPhotoInput.stored('$_userId/ai/estimate.jpg'),
          OutboxPhotoInput.file(picked),
        ],
      );

      expect(outcome, RecordSubmitOutcome.delivered);
      expect(store.copySources.map((file) => file.path), [picked.path]);
      expect(enqueuedItem().photos, const [
        OutboxPhoto.stored('$_userId/ai/estimate.jpg'),
        OutboxPhoto.local('copy-1'),
      ]);
      expect(events, [
        'refresh:record_queued',
        'upload:$_userId/copy-1.jpg',
        'createMeal:$_recordId',
        'refresh:record_saved',
      ]);
      expect(repos.writes.single.args['images'], [
        '$_userId/ai/estimate.jpg',
        '$_userId/copy-1.jpg',
      ]);
      expect(store.photos[_userId], isEmpty);
    });

    test('運動: values は種類・内容・時間（整数）・消費カロリー（小数）。空の内容・入れなかった値は null', () async {
      final container = await startQueue();
      final service = serviceOf(container);

      await service.createExercise(
        id: _recordId,
        draft: ExerciseDraft(
          exerciseType: 'strength_training',
          content: 'スクワット 3セット',
          minutes: 30,
          kcal: 200,
        ),
      );
      await service.createExercise(
        id: _otherRecordId,
        draft: ExerciseDraft(exerciseType: 'cardio', content: ' '),
      );

      final items = enqueuedItems();
      expect(items[0].values, {
        'exercise_type': 'strength_training',
        'memo': 'スクワット 3セット',
        'duration': 30,
        'calories': 200.0,
      });
      expect(items[0].values['duration'], isA<int>());
      expect(items[0].values['calories'], isA<double>());
      expect(items[1].values, {
        'exercise_type': 'cardio',
        'memo': null,
        'duration': null,
        'calories': null,
      });
      expect([
        for (final write in repos.writes) write.args
      ], [
        {
          'clientId': _clientId,
          'exerciseType': 'strength_training',
          'memo': 'スクワット 3セット',
          'duration': 30,
          'calories': 200.0,
          'recordedAt': null,
        },
        {
          'clientId': _clientId,
          'exerciseType': 'cardio',
          'memo': null,
          'duration': null,
          'calories': null,
          'recordedAt': null,
        },
      ]);
    });

    test('顧客が分からない・ログインしていないときは、キューに入れずに StateError（写真もコピーしない）', () async {
      for (final container in [
        await startQueue(clientId: null),
        await startQueue(signedIn: false),
      ]) {
        final service = serviceOf(container);
        final picked = pickedPhoto('picked.jpg');
        final calls = <Future<RecordSubmitOutcome> Function()>[
          () => service.createWeight(
                id: _recordId,
                draft: WeightDraft(weightKg: 64.8),
              ),
          () => service.createMeal(
                id: _recordId,
                draft: MealDraft(mealType: 'dinner'),
                photos: [OutboxPhotoInput.file(picked)],
              ),
          () => service.createExercise(
                id: _recordId,
                draft: ExerciseDraft(exerciseType: 'cardio'),
              ),
          () => service.updateWeight(
                original: _weightRecord(),
                draft: WeightDraft(weightKg: 65.0, note: '朝イチ'),
              ),
          () => service.updateMeal(
                original: _mealRecord(),
                draft: MealDraft(mealType: 'lunch', content: '鮭の塩焼き'),
                photos: const [],
              ),
          () => service.updateExercise(
                original: _exerciseRecord(),
                draft: ExerciseDraft(exerciseType: 'cardio'),
              ),
          () => service.deleteRecord(kind: RecordKind.weight, id: _recordId),
        ];
        for (final call in calls) {
          await expectLater(call(), throwsA(isA<StateError>()));
        }
      }

      expect(store.saves, isEmpty);
      expect(store.copySources, isEmpty);
      expect(repos.writes, isEmpty);
      expect(sync.refreshReasons, isEmpty);
    });
  });

  group('待つ長さ（5 秒）', () {
    test(
        '通信の失敗なら、待たずに queued。項目は待ちで残り（理由 network）、間隔のタイマーで送り直す'
        '（2 回目からは押した時刻で書く）', () async {
      final container = await startQueue();
      final sender = senderOf(container);
      repos.failNext('createWeight', _offline);

      final outcome = await serviceOf(container)
          .createWeight(id: _recordId, draft: WeightDraft(weightKg: 64.8))
          .timeout(const Duration(seconds: 2));

      expect(outcome, RecordSubmitOutcome.queued);
      await sender.idle;
      final item = queuedItems(container).single;
      expect(item.state, OutboxState.pending);
      expect(item.lastReason, OutboxFailureReason.network);
      expect(item.attempts, 1);
      expect(sync.refreshReasons, ['record_queued']);

      // つながったら（間隔のタイマー）送り直す
      timers.active.single.fire();
      await sender.idle;
      expect(writesOf(), [
        'createWeight:$_recordId',
        'createWeight:$_recordId',
        'updateWeight:$_recordId',
      ]);
      expect(repos.writes[1].args['recordedAt'], _pressedAt.toUtc());
      expect(queuedItems(container), isEmpty);
      expect(sync.refreshReasons, ['record_queued', 'record_saved']);
    });

    test('返事が無いまま待つ長さを過ぎたら queued。送信は打ち切らずに続け、届けば項目は消える', () async {
      final container =
          await startQueue(queueWait: const Duration(milliseconds: 50));
      repos.holds['createWeight'] = Completer<void>();

      final outcome = await serviceOf(container)
          .createWeight(id: _recordId, draft: WeightDraft(weightKg: 64.8));

      expect(outcome, RecordSubmitOutcome.queued);
      expect(queuedItems(container).single.state, OutboxState.sending);
      expect(writesOf(), ['createWeight:$_recordId']);
      expect(sync.refreshReasons, ['record_queued']);

      repos.holds.remove('createWeight')!.complete();
      await senderOf(container).idle;
      expect(queuedItems(container), isEmpty);
      expect(writesOf(), ['createWeight:$_recordId']);
      expect(sync.refreshReasons, ['record_queued', 'record_saved']);
    });

    test('送る係が動いていない（start 前）なら、すぐ queued。項目は待ちで残り、start で送る', () async {
      final container = await startQueue(startSender: false);

      final outcome = await serviceOf(container)
          .createWeight(id: _recordId, draft: WeightDraft(weightKg: 64.8))
          .timeout(const Duration(seconds: 2));

      expect(outcome, RecordSubmitOutcome.queued);
      expect(queuedItems(container).single.state, OutboxState.pending);
      expect(repos.writes, isEmpty);

      final sender = senderOf(container);
      sender.start();
      await sender.idle;
      expect(writesOf(), ['createWeight:$_recordId']);
      expect(queuedItems(container), isEmpty);
    });
  });

  group('送れなかった（拒否など）', () {
    test(
        '今回足した項目が拒まれたら、項目を捨ててから元の例外を投げる（シートの中に今までどおり出す。'
        '日時の範囲の外は日時を確かめる文言）。リマインダーをもう一度予約し直す', () async {
      final container = await startQueue();
      repos.failNext('createWeight', _outOfRange);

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

      expect(error, same(_outOfRange));
      expect(recordWriteRejectionOf(error!)?.isRecordedAtOutOfRange, isTrue);
      expect(
        recordWriteFailureText(error, action: RecordWriteAction.create),
        recordRecordedAtOutOfRangeText,
      );
      expect(queuedItems(container), isEmpty);
      expect(store.files[_userId], isEmpty);
      expect(events, [
        'refresh:record_queued',
        'createWeight:$_recordId',
        'refresh:record_rejected',
      ]);
    });

    test('食事: 今回足した項目が拒まれたら、上げた写真をストレージから消してみて、端末のコピーも消す', () async {
      final container = await startQueue();
      repos.failNext('createMeal', _rlsRejected);
      final picked = pickedPhoto('picked.jpg');

      await expectLater(
        serviceOf(container).createMeal(
          id: _recordId,
          draft: MealDraft(mealType: 'dinner'),
          photos: [OutboxPhotoInput.file(picked)],
        ),
        throwsA(same(_rlsRejected)),
      );

      expect(events, [
        'refresh:record_queued',
        'upload:$_userId/copy-1.jpg',
        'createMeal:$_recordId',
        'refresh:record_rejected',
      ]);
      expect(photos.deleted, ['$_userId/copy-1.jpg']);
      expect(store.photos[_userId], isEmpty);
      expect(queuedItems(container), isEmpty);
    });

    test('食事の編集が拒まれたら、外した写真は消さない（項目は捨てる）', () async {
      final container = await startQueue();
      repos.failNext('updateMeal', _columnLocked);

      await expectLater(
        serviceOf(container).updateMeal(
          original: _mealRecord(images: const ['$_userId/a.jpg']),
          draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
          photos: const [],
        ),
        throwsA(same(_columnLocked)),
      );

      expect(photos.deleted, isEmpty);
      expect(queuedItems(container), isEmpty);
    });

    test(
        '前からある項目（送れなかった作成）にまとめた編集が拒まれたら、項目は「送れませんでした」で残し'
        '（中身はまとめたもの）、元の例外を投げる', () async {
      final container = await startQueue(queued: [
        _queuedItem(
          state: OutboxState.failed,
          attempts: 1,
          lastReason: OutboxFailureReason.rejected,
        ),
      ]);
      // 送れなかった項目は、start では送らない
      expect(repos.writes, isEmpty);
      repos.failNext('createWeight', _rlsRejected);

      await expectLater(
        serviceOf(container).updateWeight(
          // 送れなかった作成の値を重ねた行
          original: _weightRecord(weight: 64.8, notes: null),
          draft: WeightDraft(weightKg: 65.2),
        ),
        throwsA(same(_rlsRejected)),
      );

      final item = queuedItems(container).single;
      expect(item.id, 'item-1');
      expect(item.operation, OutboxOperation.create);
      expect(item.values, {'weight': 65.2, 'notes': null});
      expect(item.state, OutboxState.failed);
      expect(item.lastReason, OutboxFailureReason.rejected);
      expect(item.attempts, 2);
      expect(writesOf(), ['createWeight:$_recordId']);
      expect(sync.refreshReasons, ['record_queued', 'record_rejected']);
    });

    test('拒まれた項目を捨てられなくても（端末の保存の失敗）、シートには元の例外を出す（項目は送れなかったで残る）', () async {
      final container = await startQueue();
      repos.failNext('createWeight', _rlsRejected);
      // 項目を消す保存（捨てる）だけが失敗する
      store.failSaveWhen = (items) => items.isEmpty;

      await expectLater(
        serviceOf(container)
            .createWeight(id: _recordId, draft: WeightDraft(weightKg: 64.8)),
        throwsA(same(_rlsRejected)),
      );

      final item = queuedItems(container).single;
      expect(item.state, OutboxState.failed);
      expect(item.lastReason, OutboxFailureReason.rejected);
    });
  });

  group('編集', () {
    test(
        '体重: 変えた列だけを values に入れ（ひとことは前後の空白を除いて比べ、空にしたら null）、'
        '選び直した日時は項目の recordedAt。送る係が UPDATE する', () async {
      final container = await startQueue();
      final moved = DateTime(2026, 12, 6, 6, 45);

      final outcome = await serviceOf(container).updateWeight(
        original: _weightRecord(weight: 64.8, notes: '朝イチ'),
        draft: WeightDraft(weightKg: 65.0, note: '   '),
        recordedAt: moved,
      );

      expect(outcome, RecordSubmitOutcome.delivered);
      final item = enqueuedItem();
      expect(item.operation, OutboxOperation.update);
      expect(item.kind, RecordKind.weight);
      expect(item.recordId, _recordId);
      expect(item.values, {'weight': 65.0, 'notes': null});
      expect(item.recordedAt, moved.toUtc());
      expect(item.photos, isNull);
      expect(item.deleteOnSuccess, isEmpty);
      expect(repos.writes.single.method, 'updateWeight');
      expect(repos.writes.single.args, {
        'weight': 65.0,
        'notes': null,
        'recorded_at': moved.toUtc(),
      });
      expect(sync.refreshReasons, ['record_queued', 'record_saved']);
    });

    test(
        '何も変えていなければ（空白だけの違い・日時を渡さない・同じ時刻・同じ写真の並び・写真なしの null と空・'
        '小数の消費カロリーと同じ整数）、キューに入れずに delivered（リマインダーも触らない）', () async {
      final container = await startQueue();
      final service = serviceOf(container);

      final outcomes = [
        await service.updateWeight(
          original: _weightRecord(),
          draft: WeightDraft(weightKg: 64.8, note: ' 朝イチ '),
        ),
        // 同じ時刻（端末のローカルの表し方でも同じ瞬間）
        await service.updateWeight(
          original: _weightRecord(),
          draft: WeightDraft(weightKg: 64.8, note: '朝イチ'),
          recordedAt: _recordedAt.toLocal(),
        ),
        await service.updateMeal(
          original: _mealRecord(images: const ['$_userId/a.jpg']),
          draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き '),
          photos: const [OutboxPhotoInput.stored('$_userId/a.jpg')],
        ),
        await service.updateMeal(
          original: _mealRecord(images: null),
          draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
          photos: const [],
        ),
        // メッセージから作られた行は、写真なしが空の配列
        await service.updateMeal(
          original: _mealRecord(images: const []),
          draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
          photos: const [],
        ),
        // 消費カロリーは小数の列。下書きの整数 200 と元の 200.0 は同じ
        await service.updateExercise(
          original: _exerciseRecord(),
          draft: ExerciseDraft(
            exerciseType: 'strength_training',
            content: 'スクワット',
            minutes: 30,
            kcal: 200,
          ),
        ),
      ];

      expect(outcomes, everyElement(RecordSubmitOutcome.delivered));
      expect(store.saves, isEmpty);
      expect(repos.writes, isEmpty);
      expect(sync.refreshReasons, isEmpty);
    });

    test(
        '食事: 区分・内容の変えた列を values に入れる。写真は上げる先の並びが元と違えば photos に入れ'
        '（選んだ写真はコピー）、元にあって今は無い写真を deleteOnSuccess に入れる（届いたあとに送る係が消す）',
        () async {
      final container = await startQueue();
      final picked = pickedPhoto('picked.jpg');

      final outcome = await serviceOf(container).updateMeal(
        original: _mealRecord(
          mealType: 'dinner',
          notes: '鮭の塩焼き',
          images: const ['$_userId/a.jpg', '$_userId/b.jpg'],
        ),
        draft: MealDraft(mealType: 'lunch', content: ''),
        photos: [
          const OutboxPhotoInput.stored('$_userId/b.jpg'),
          OutboxPhotoInput.file(picked),
        ],
      );

      expect(outcome, RecordSubmitOutcome.delivered);
      final item = enqueuedItem();
      expect(item.operation, OutboxOperation.update);
      expect(item.values, {'meal_type': 'lunch', 'notes': null});
      expect(item.photos, const [
        OutboxPhoto.stored('$_userId/b.jpg'),
        OutboxPhoto.local('copy-1'),
      ]);
      expect(item.deleteOnSuccess, ['$_userId/a.jpg']);
      expect(events, [
        'refresh:record_queued',
        'upload:$_userId/copy-1.jpg',
        'updateMeal:$_recordId',
        'refresh:record_saved',
      ]);
      expect(repos.writes.single.args, {
        'meal_type': 'lunch',
        'notes': null,
        'images': ['$_userId/b.jpg', '$_userId/copy-1.jpg'],
      });
      expect(photos.deleted, ['$_userId/a.jpg']);
    });

    test('食事: 写真の並びを変えただけでも photos に入れる（外した写真は無い）', () async {
      final container = await startQueue();

      await serviceOf(container).updateMeal(
        original:
            _mealRecord(images: const ['$_userId/a.jpg', '$_userId/b.jpg']),
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
        photos: const [
          OutboxPhotoInput.stored('$_userId/b.jpg'),
          OutboxPhotoInput.stored('$_userId/a.jpg'),
        ],
      );

      final item = enqueuedItem();
      expect(item.values, isEmpty);
      expect(item.photos, const [
        OutboxPhoto.stored('$_userId/b.jpg'),
        OutboxPhoto.stored('$_userId/a.jpg'),
      ]);
      expect(item.deleteOnSuccess, isEmpty);
      expect(repos.writes.single.args, {
        'images': ['$_userId/b.jpg', '$_userId/a.jpg'],
      });
      expect(photos.deleted, isEmpty);
    });

    test('食事: 写真をすべて外したら photos は空（送る係は images を null で送る）。外した写真は届いたあとに消す',
        () async {
      final container = await startQueue();

      await serviceOf(container).updateMeal(
        original: _mealRecord(images: const ['$_userId/a.jpg']),
        draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
        photos: const [],
      );

      final item = enqueuedItem();
      expect(item.photos, isNotNull);
      expect(item.photos, isEmpty);
      expect(item.deleteOnSuccess, ['$_userId/a.jpg']);
      expect(repos.writes.single.args, {'images': null});
      expect(photos.deleted, ['$_userId/a.jpg']);
    });

    test(
        '食事: 送信待ちの写真のコピー（file）をそのまま並べたなら、上げる先が同じなので写真は変えない'
        '（コピーし直さない）。内容を変えたら送信待ちの作成にまとめる', () async {
      final container = await startQueue(
        startSender: false,
        queued: [
          _queuedItem(
            kind: RecordKind.meal,
            values: const {'meal_type': 'dinner', 'notes': '鮭'},
            photos: const [OutboxPhoto.local('p1')],
          ),
        ],
      );
      final service = serviceOf(container);
      // 送信待ちの作成を重ねた行（写真は上げる先）と、シートに出した端末のコピー
      final row = _mealRecord(notes: '鮭', images: const ['$_userId/p1.jpg']);
      final copy = OutboxPhotoInput.file(store.photoFileOf(_userId, 'p1'));

      expect(
        await service.updateMeal(
          original: row,
          draft: MealDraft(mealType: 'dinner', content: '鮭'),
          photos: [copy],
        ),
        RecordSubmitOutcome.delivered,
      );
      expect(store.saves, isEmpty);

      expect(
        await service.updateMeal(
          original: row,
          draft: MealDraft(mealType: 'dinner', content: '鮭とごはん'),
          photos: [copy],
        ),
        RecordSubmitOutcome.queued,
      );
      final item = queuedItems(container).single;
      expect(item.id, 'item-1');
      expect(item.operation, OutboxOperation.create);
      expect(item.values, {'meal_type': 'dinner', 'notes': '鮭とごはん'});
      expect(item.photos, const [OutboxPhoto.local('p1')]);
      expect(item.deleteOnSuccess, isEmpty);
      expect(store.copySources, isEmpty);
    });

    test('運動: 種類・内容・時間・消費カロリーの変えた列だけ（下書きに無い距離・写真は入れない）。空にしたら null', () async {
      final container = await startQueue();
      final service = serviceOf(container);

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

      final items = enqueuedItems();
      expect([
        for (final item in items) item.values
      ], [
        {'exercise_type': 'cardio', 'duration': 45},
        {'memo': null, 'duration': null, 'calories': 250.0},
      ]);
      expect(items[1].values['calories'], isA<double>());
      expect(writesOf(), [
        'updateExercise:$_recordId',
        'updateExercise:$_recordId',
      ]);
      expect([
        for (final write in repos.writes) write.args
      ], [
        {'exercise_type': 'cardio', 'duration': 45},
        {'memo': null, 'duration': null, 'calories': 250.0},
      ]);
    });
  });

  group('削除', () {
    for (final (kind, method) in [
      (RecordKind.weight, 'deleteWeight'),
      (RecordKind.meal, 'deleteMeal'),
      (RecordKind.exercise, 'deleteExercise'),
    ]) {
      test('${kind.name}: 削除の項目（values は空）を入れ、送る係が行を消す', () async {
        final container = await startQueue();

        final outcome =
            await serviceOf(container).deleteRecord(kind: kind, id: _recordId);

        expect(outcome, RecordSubmitOutcome.delivered);
        final item = enqueuedItem();
        expect(item.kind, kind);
        expect(item.operation, OutboxOperation.delete);
        expect(item.recordId, _recordId);
        expect(item.values, isEmpty);
        expect(item.deleteOnSuccess, isEmpty);
        expect(writesOf(), ['$method:$_recordId']);
        expect(photos.deleted, isEmpty);
        expect(sync.refreshReasons, ['record_queued', 'record_saved']);
      });
    }

    test('食事: 記録の写真を deleteOnSuccess に入れ（重ねて渡しても 1 つ）、届いたあとにストレージから消す',
        () async {
      final container = await startQueue();

      await serviceOf(container).deleteRecord(
        kind: RecordKind.meal,
        id: _recordId,
        imagePaths: const [
          '$_userId/a.jpg',
          '$_userId/ai/b.jpg',
          '$_userId/a.jpg',
        ],
      );

      expect(enqueuedItem().deleteOnSuccess, [
        '$_userId/a.jpg',
        '$_userId/ai/b.jpg',
      ]);
      expect(photos.deleted, ['$_userId/a.jpg', '$_userId/ai/b.jpg']);
    });

    test(
        'まだ一度も送っていない送信待ちの作成を消すと、キューの中で消し合い、何も送らずに delivered'
        '（端末のコピーと、上げたかもしれない写真も消す）', () async {
      final container = await startQueue(startSender: false);
      final service = serviceOf(container);
      final picked = pickedPhoto('picked.jpg');
      expect(
        await service.createMeal(
          id: _recordId,
          draft: MealDraft(mealType: 'dinner'),
          photos: [OutboxPhotoInput.file(picked)],
        ),
        RecordSubmitOutcome.queued,
      );
      expect(queuedItems(container).single.attempts, 0);

      final outcome = await service.deleteRecord(
        kind: RecordKind.meal,
        id: _recordId,
        imagePaths: const ['$_userId/copy-1.jpg'],
      );

      expect(outcome, RecordSubmitOutcome.delivered);
      expect(queuedItems(container), isEmpty);
      expect(repos.writes, isEmpty);
      expect(store.photos[_userId], isEmpty);
      expect(photos.deleted, ['$_userId/copy-1.jpg']);
      expect(sync.refreshReasons, ['record_queued', 'record_queued']);
    });

    test('一度送った（届いていたかもしれない）送信待ちの作成を消すと、削除に置き換えて送る', () async {
      final container = await startQueue();
      final service = serviceOf(container);
      repos.failNext('createWeight', _offline);
      expect(
        await service.createWeight(
          id: _recordId,
          draft: WeightDraft(weightKg: 64.8),
        ),
        RecordSubmitOutcome.queued,
      );
      await senderOf(container).idle;

      final outcome =
          await service.deleteRecord(kind: RecordKind.weight, id: _recordId);

      expect(outcome, RecordSubmitOutcome.delivered);
      expect(writesOf(), [
        'createWeight:$_recordId',
        'deleteWeight:$_recordId',
      ]);
      expect(queuedItems(container), isEmpty);
    });
  });

  group('端末に書けない', () {
    test(
        'キューのファイルに書けなければ、送らずに OutboxStorageException'
        '（シートは「端末に保存できませんでした。もう一度お試しください。」）', () async {
      final container = await startQueue();
      final service = serviceOf(container);
      store.errors['save'] = const OutboxStorageException('ディスクがいっぱいです');

      for (final (action, call) in [
        (
          RecordWriteAction.create,
          () => service.createWeight(
                id: _recordId,
                draft: WeightDraft(weightKg: 64.8),
              ),
        ),
        (
          RecordWriteAction.update,
          () => service.updateWeight(
                original: _weightRecord(),
                draft: WeightDraft(weightKg: 65.0, note: '朝イチ'),
              ),
        ),
        (
          RecordWriteAction.delete,
          () => service.deleteRecord(kind: RecordKind.weight, id: _recordId),
        ),
      ]) {
        Object? error;
        try {
          await call();
        } catch (e) {
          error = e;
        }
        expect(error, isA<OutboxStorageException>(), reason: action.name);
        expect(
          recordWriteFailureText(error!, action: action),
          '端末に保存できませんでした。もう一度お試しください。',
        );
      }

      expect(repos.writes, isEmpty);
      expect(queuedItems(container), isEmpty);
      expect(sync.refreshReasons, isEmpty);
    });

    test('写真をコピーできなければ、キューに入れずに OutboxStorageException', () async {
      final container = await startQueue();
      store.errors['copyPhoto'] = const OutboxStorageException('コピーできません');

      await expectLater(
        serviceOf(container).createMeal(
          id: _recordId,
          draft: MealDraft(mealType: 'dinner'),
          photos: [OutboxPhotoInput.file(pickedPhoto('picked.jpg'))],
        ),
        throwsA(isA<OutboxStorageException>()),
      );

      expect(store.saves, isEmpty);
      expect(repos.writes, isEmpty);
      expect(sync.refreshReasons, isEmpty);
    });
  });

  group('偽のサーバー（本物の repository）', () {
    late FakeSupabaseRestServer server;
    late SupabaseClient client;

    setUp(() async {
      server = await FakeSupabaseRestServer.start();
      client = server.client();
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

    int count(String method, String path) => server.requests
        .where((r) => r.method == method && r.path == path)
        .length;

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

    /// 偽のサーバーへ向けた本物の repository で ProviderContainer を作り、ログインの状態と、
    /// 画面の代わりに購読する provider の最初の読み込みを終え、送る係を start しておく
    /// （ユーザーの id は顧客の id と同じ。clients.client_id は auth のユーザーの id）
    Future<ProviderContainer> start({
      Duration refreshDelay = Duration.zero,
      bool signedIn = true,
      String? clientId = _clientId,
      String? trainerId = _trainerId,
    }) async {
      final AuthNotifier Function() auth =
          signedIn ? () => _SignedIn(_clientId) : _SignedOut.new;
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
        ...outboxOverrides(sessionUid: signedIn ? _clientId : null),
        recordWriteServiceProvider.overrideWith(
          (ref) => RecordWriteService(
            ref,
            refreshDelay: refreshDelay,
            now: () => _pressedAt,
          ),
        ),
      ]);
      addTearDown(container.dispose);

      container.listen(authNotifierProvider, (_, __) {});
      await container.read(authNotifierProvider.future);
      for (final screen in _screens) {
        container.listen(screen, (_, __) {});
      }
      await settle(container);
      await prepare(container, true);
      return container;
    }

    group('作成・編集（送信キューを通して届いたあと）', () {
      test(
          '体重: 今までどおり、端末で決めた id で POST する（1 回目は recorded_at を送らない）。'
          '届いたら、送る係が体重を読む provider（family はまるごと）と記録の連続を読み直す', () async {
        server.respond(_weightPath, _weightRecord().toJson(),
            status: 201, method: 'POST');
        final container = await start();
        final before = reads();

        final outcome = await serviceOf(container).createWeight(
          id: _recordId,
          draft: WeightDraft(weightKg: 64.8, note: ' 朝イチ '),
        );

        expect(outcome, RecordSubmitOutcome.delivered);
        final post = server.requests
            .singleWhere((r) => r.method == 'POST' && r.path == _weightPath);
        expect(post.body, {
          'id': _recordId,
          'client_id': _clientId,
          'weight': 64.8,
          'notes': '朝イチ',
          'source': 'manual',
        });
        expect(sync.refreshReasons, ['record_queued', 'record_saved']);
        await settle(container);
        // 食事・運動の provider は読み直さない
        expect(readsSince(before), _weightReloaded);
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
        final saved =
            _mealRecord(calories: 520, recordedAt: recordedAt.toUtc());
        server
          ..respond(_mealPath, saved.toJson(), status: 201, method: 'POST')
          ..respond(_mealPath, [saved.toJson()], method: 'GET');

        final outcome = await serviceOf(container).createMeal(
          id: _recordId,
          draft: MealDraft(mealType: 'dinner', content: '鮭の塩焼き'),
          estimateColumns: mealEstimationColumns(
            fakeMealEstimation,
            source: mealEstimationSource(hasImages: false),
          ),
          recordedAt: recordedAt,
        );

        expect(outcome, RecordSubmitOutcome.delivered);
        final post = server.requests
            .singleWhere((r) => r.method == 'POST' && r.path == _mealPath);
        expect((post.body! as Map<String, dynamic>)['recorded_at'],
            recordedAt.toUtc().toIso8601String());
        expect(totalCalories(await container.read(trend.future)), 520);
        await settle(container);
      });

      test(
          'DB の書き込みのガードの拒否（42501）は、本物の repository の例外がそのまま届き（拒否として見分けられる）、'
          '読み直さない', () async {
        server.respond(
          _mealPath,
          _rejection('RECORDS_COLUMN_LOCKED'),
          status: 403,
          method: 'PATCH',
        );
        final container = await start();
        final before = reads();

        Object? error;
        try {
          await serviceOf(container).updateMeal(
            original: _mealRecord(),
            draft: MealDraft(mealType: 'lunch', content: '鮭の塩焼き'),
            photos: const [],
          );
        } catch (e) {
          error = e;
        }

        expect(
          error,
          isA<PostgrestException>()
              .having((e) => e.code, 'code', '42501')
              .having((e) => e.message, 'message', 'RECORDS_COLUMN_LOCKED'),
        );
        expect(recordWriteRejectionOf(error!), isNotNull);
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.update),
          '保存できませんでした。',
        );
        expect(sync.refreshReasons, ['record_queued', 'record_rejected']);
        expect(container.read(outboxQueueProvider).items, isEmpty);
        await settle(container);
        expect(readsSince(before), _notReloaded);
      });

      test('返事が無い（本物の repository の時間切れ）ときは、例外にせず queued（項目は待ちで残る）', () async {
        server.hang(_exercisePath, method: 'PATCH');
        final container = await start();
        final before = reads();

        final outcome = await serviceOf(container).updateExercise(
          original: _exerciseRecord(),
          draft: ExerciseDraft(exerciseType: 'cardio'),
        );

        expect(outcome, RecordSubmitOutcome.queued);
        final item = container.read(outboxQueueProvider).items.single;
        expect(item.state, OutboxState.pending);
        expect(item.lastReason, OutboxFailureReason.timeout);
        expect(sync.refreshReasons, ['record_queued']);
        await settle(container);
        expect(readsSince(before), _notReloaded);
      });
    });

    group('トレーナーにも送る（10.2 のまま。送信キューに通さない）', () {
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
        // 送信キューには入れない
        expect(store.saves, isEmpty);
        // 記録はサーバーがあとで作るので、送った直後には読み直さない
        expect(readsSince(before), _notReloaded);

        // refreshDelay（0）を過ぎると読み直す
        await Future<void>.delayed(Duration.zero);
        await settle(container);
        expect(readsSince(before), _mealReloaded);
      });

      test('写真が無ければ image_urls は null、metadata が無ければ送らない', () async {
        server.respond(_messagesPath, _messageRow(),
            status: 201, method: 'POST');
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
        server.respond(_messagesPath, _messageRow(),
            status: 201, method: 'POST');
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
        server.respond(_messagesPath, _messageRow(),
            status: 201, method: 'POST');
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
          ..respond(_messagesPath, _duplicateMessage,
              status: 409, method: 'POST')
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
          ..respond(_messagesPath, _duplicateMessage,
              status: 409, method: 'POST')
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
        server.respond(_messagesPath, _messageRow(),
            status: 201, method: 'POST');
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
  });
}
