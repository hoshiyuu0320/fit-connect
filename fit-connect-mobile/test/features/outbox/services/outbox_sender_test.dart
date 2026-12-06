import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthException,
        PostgrestException,
        StorageException,
        SupabaseClient,
        User;

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/record_reminders/services/record_reminder_sync.dart';
import 'package:fit_connect_mobile/features/record_streak/providers/record_streak_provider.dart';
import 'package:fit_connect_mobile/features/weight_records/data/weight_repository.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';

import '../../../shared/fake_supabase_rest_server.dart';
import '../../record_reminders/fake_record_reminder_sync.dart';
import '../fakes.dart';
import 'sender_fakes.dart';

/// 送る係（outboxSenderProvider）のテスト。
///
/// キューは本物（OutboxQueue）に偽の端末の保存（FakeOutboxStore。写真のフォルダは一時フォルダ）を入れて使う。
/// repository（体重・食事・運動）・写真の保存・リマインダー・間隔のタイマー・ログイン中の uid は偽物。
/// 記録の読み直しは、読み直す provider のうち種類ごとに 1 つと記録の連続を、作り直した回数で数える
const _userA = '11111111-1111-4111-8111-111111111111';
const _userB = '22222222-2222-4222-8222-222222222222';
const _clientId = '33333333-3333-4333-8333-333333333333';

/// 「記録する」を押した時刻（UTC）
final _pressedAt = DateTime.utc(2026, 12, 5, 22, 30);

/// キューに入れた時刻（UTC）
final _queuedAt = DateTime.utc(2026, 12, 5, 22, 30, 1);

/// シートで選んだ日時（UTC）
final _chosenAt = DateTime.utc(2026, 12, 5, 12);

const _seconds15 = Duration(seconds: 15);
const _seconds30 = Duration(seconds: 30);
const _minute1 = Duration(minutes: 1);
const _minutes2 = Duration(minutes: 2);
const _minutes5 = Duration(minutes: 5);

/// キューのアカウント（AuthNotifier の値。null なら未ログイン）
String? _authUser;

/// ログイン中の uid（Supabase のセッション。送る係の currentUid。キューより先に変わる）
String? _sessionUser;

class _FakeAuth extends AuthNotifier {
  @override
  Future<User?> build() async {
    final id = _authUser;
    if (id == null) return null;
    return User(
      id: id,
      appMetadata: const {},
      userMetadata: const {},
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    );
  }
}

/// 予約し直しが呼ばれたときに [onRefresh] を呼ぶ（届いたあとの順番・回の途中の出来事を作る）
class _HookedReminderSync extends FakeRecordReminderSync {
  void Function()? onRefresh;

  @override
  Future<void> refresh({required String reason}) {
    onRefresh?.call();
    return super.refresh(reason: reason);
  }
}

/// 種類と操作ごとの、ふつうの values
Map<String, Object?> _valuesOf(RecordKind kind, OutboxOperation operation) =>
    switch ((kind, operation)) {
      (_, OutboxOperation.delete) => const {},
      (RecordKind.weight, OutboxOperation.create) => const {
          'weight': 61.1,
          'notes': '朝',
        },
      (RecordKind.meal, OutboxOperation.create) => const {
          'meal_type': 'dinner',
          'notes': '鮭',
        },
      (RecordKind.exercise, OutboxOperation.create) => const {
          'exercise_type': 'running',
          'memo': '朝ラン',
          'duration': 30,
          'calories': 200.0,
        },
      (RecordKind.exercise, OutboxOperation.update) => const {'memo': '直した'},
      (_, OutboxOperation.update) => const {'notes': '直した'},
    };

OutboxItem _item(
  String id, {
  String uid = _userA,
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  String? recordId,
  Map<String, Object?>? values,
  DateTime? recordedAt,
  List<OutboxPhoto>? photos,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
  String? lastReason,
}) =>
    OutboxItem(
      id: id,
      uid: uid,
      clientId: _clientId,
      kind: kind,
      operation: operation,
      recordId: recordId ?? 'record-$id',
      values: values ?? _valuesOf(kind, operation),
      recordedAt: recordedAt,
      pressedAt: _pressedAt,
      photos: photos,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
      lastReason: lastReason,
      queuedAt: _queuedAt,
    );

const _delivered = OutboxAttemptOutcome.delivered();
const _retryAuth = OutboxAttemptOutcome.retry(OutboxFailureReason.auth);
const _retryUnknown = OutboxAttemptOutcome.retry(OutboxFailureReason.unknown);

/// 通信の失敗（つながらない）
const _offline = SocketException('Connection refused');

/// サーバーの一時的な失敗（本文が JSON でない 503。postgrest は code に HTTP の状態を入れる）
const _unavailable =
    PostgrestException(message: 'Service Unavailable', code: '503');

/// 5.14 のガードの拒否（日時の範囲の外）
const _outOfRange = PostgrestException(
  message: 'RECORDS_RECORDED_AT_OUT_OF_RANGE',
  code: '42501',
);

void main() {
  late Directory temp;
  late FakeOutboxStore store;
  late List<String> events;
  late EventRecordPhotoStorage photoStorage;
  late FakeRecordWrites repos;
  late _HookedReminderSync reminders;
  late FakeTimers timers;
  late Map<String, int> builds;
  late ProviderContainer container;

  setUp(() {
    _authUser = _userA;
    _sessionUser = _userA;
    temp = Directory.systemTemp.createTempSync('outbox_sender_test');
    store = FakeOutboxStore(root: temp.path);
    events = <String>[];
    photoStorage = EventRecordPhotoStorage(events, userId: _userA);
    repos = FakeRecordWrites(events);
    reminders = _HookedReminderSync();
    timers = FakeTimers();
    builds = {'weight': 0, 'meal': 0, 'exercise': 0, 'streak': 0};
  });

  tearDown(() {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  void built(String key) => builds[key] = builds[key]! + 1;

  /// 偽物で差し替えた container を作り、[container] にする。
  /// [listenQueue] が true なら、画面の代わりにキューを購読する
  ProviderContainer makeContainer({
    WeightRepository? weightRepository,
    bool listenQueue = true,
  }) {
    final created = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(_FakeAuth.new),
      outboxStoreProvider.overrideWithValue(store),
      recordPhotoStorageProvider.overrideWithValue(photoStorage),
      weightRepositoryProvider
          .overrideWithValue(weightRepository ?? repos.weight),
      mealRepositoryProvider.overrideWithValue(repos.meal),
      exerciseRepositoryProvider.overrideWithValue(repos.exercise),
      recordReminderSyncProvider.overrideWithValue(reminders),
      // 読み直しを数える（種類ごとに 1 つと、記録の連続）
      latestWeightRecordProvider.overrideWith((ref) async {
        built('weight');
        return null;
      }),
      todayMealCountProvider.overrideWith((ref) async {
        built('meal');
        return 0;
      }),
      weeklyExerciseCountProvider.overrideWith((ref) async {
        built('exercise');
        return 0;
      }),
      recordStreakProvider.overrideWith((ref) async {
        built('streak');
        return null;
      }),
      outboxSenderProvider.overrideWith(
        (ref) => OutboxSender(
          ref,
          createTimer: timers.create,
          currentUid: () => _sessionUser,
        ),
      ),
    ]);
    addTearDown(created.dispose);
    if (listenQueue) created.listen(outboxQueueProvider, (_, __) {});
    created
      ..listen(latestWeightRecordProvider, (_, __) {})
      ..listen(todayMealCountProvider, (_, __) {})
      ..listen(weeklyExerciseCountProvider, (_, __) {})
      ..listen(recordStreakProvider, (_, __) {});
    return container = created;
  }

  /// [_userA] のキューに [items] がある状態で、ログインとキューの読み込みを終えた送る係（start はしない）
  Future<OutboxSender> ready({
    List<OutboxItem> items = const [],
    WeightRepository? weightRepository,
  }) async {
    store.files[_userA] = items;
    makeContainer(weightRepository: weightRepository);
    await container.read(authNotifierProvider.future);
    await container.read(outboxQueueProvider.notifier).whenLoaded();
    builds.updateAll((_, __) => 0);
    return container.read(outboxSenderProvider);
  }

  /// start して、その回が終わるまで待つ
  Future<void> startAndWait(OutboxSender sender) async {
    sender.start();
    await sender.idle;
  }

  OutboxQueue queue() => container.read(outboxQueueProvider.notifier);

  List<OutboxItem> queuedItems() => container.read(outboxQueueProvider).items;

  OutboxItem? itemOf(String id) => queue().itemById(id);

  /// 書き込み（`'<method>:<recordId>'`。呼ばれた順）
  List<String> writesOf() =>
      [for (final write in repos.writes) '${write.method}:${write.recordId}'];

  /// [_userA] の端末のコピー [photoId] を、キューの写真のフォルダに作る
  File copyOf(String photoId) =>
      File('${store.photoDirectoryOf(_userA)}/$photoId.jpg')
        ..createSync(recursive: true)
        ..writeAsBytesSync(const [0xFF, 0xD8, 0xFF]);

  /// [condition] が true になるまでイベントキューを回す（回しきっても false なら失敗）
  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 500 && !condition(); i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(condition(), isTrue, reason: '待っていた状態になりませんでした');
  }

  /// [method] の hold を外して返させる
  void releaseWrite(String method) => repos.holds.remove(method)!.complete();

  group('回の進め方', () {
    test(
        'start で、待ちの項目をキューの並び（足した順）に送る。顧客の id は項目の clientId。'
        '届いた項目はキューから消え、未送信が残らなければタイマーは掛けない', () async {
      final sender = await ready(items: [
        _item('a'),
        _item('b', kind: RecordKind.exercise),
        _item('c', kind: RecordKind.meal),
      ]);

      await startAndWait(sender);

      expect(writesOf(), [
        'createWeight:record-a',
        'createExercise:record-b',
        'createMeal:record-c',
      ]);
      expect(
        [for (final write in repos.writes) write.args['clientId']],
        everyElement(_clientId),
      );
      expect(queuedItems(), isEmpty);
      expect(timers.timers, isEmpty);
    });

    test('start はキューを読み込ませてから送る（誰もキューを読まずにログインが変わったあとでも）', () async {
      store.files[_userB] = [_item('x', uid: _userB)];
      makeContainer(listenQueue: false);
      await container.read(authNotifierProvider.future);
      // A のキューを作ったあと、誰も読まないまま B に替わる（キューはまだ作り直されていない）
      expect(container.read(outboxQueueProvider).uid, _userA);
      _authUser = _userB;
      _sessionUser = _userB;
      container.invalidate(authNotifierProvider);
      await container.read(authNotifierProvider.future);
      final sender = container.read(outboxSenderProvider);

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-x']);
      expect(container.read(outboxQueueProvider).uid, _userB);
      expect(queuedItems(), isEmpty);
    });

    test('start 前は送らない（attemptSoon はすぐ retry・auth、sendNow・onResumed は何もしない）',
        () async {
      final sender = await ready(items: [_item('a')]);

      expect(await sender.attemptSoon('a'), _retryAuth);
      await sender.sendNow();
      sender.onResumed();
      await sender.idle;

      expect(repos.writes, isEmpty);
      expect(itemOf('a')!.attempts, 0);
      expect(timers.timers, isEmpty);
    });

    test('送れなかった項目は飛ばす。同じ記録の後ろの項目は、前の項目の状態によらず送らない（順番を守る）', () async {
      final sender = await ready(items: [
        _item(
          'a',
          state: OutboxState.failed,
          attempts: 1,
          lastReason: OutboxFailureReason.invalid,
        ),
        _item('b', operation: OutboxOperation.update, recordId: 'record-a'),
        _item('c'),
      ]);

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-c']);
      expect(itemOf('a')!.state, OutboxState.failed);
      expect(itemOf('a')!.attempts, 1);
      expect(itemOf('b')!.state, OutboxState.pending);
      expect(itemOf('b')!.attempts, 0);
      // 待ちの項目が残るので、間隔のタイマーは掛ける
      expect(timers.durations, [_seconds15]);
    });

    test('同じ記録の前の項目が届けば、後ろの項目もその回のうちに送る', () async {
      final sender = await ready(items: [
        _item('a'),
        _item('b', operation: OutboxOperation.update, recordId: 'record-a'),
      ]);

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-a', 'updateWeight:record-a']);
      expect(repos.writes[1].args, {'notes': '直した'});
      expect(queuedItems(), isEmpty);
    });

    test('送信中にした時点の中身を送る（項目を選んだあと、送信中にする前にまとめた編集も入る）', () async {
      final sender = await ready(items: [_item('a')]);
      // 編集をまとめる保存の途中で回が始まる（回は古い中身で項目を選び、送信中にするのは保存のあと）
      final save = store.holds['save'] = Completer<void>();
      final merging = queue().enqueue(_item(
        'edit',
        operation: OutboxOperation.update,
        recordId: 'record-a',
        values: const {'notes': '直した'},
      ));
      sender.start();
      await pumpEventQueue();
      expect(repos.writes, isEmpty);

      store.holds.remove('save');
      save.complete();
      await merging;
      await sender.idle;

      expect(writesOf(), ['createWeight:record-a']);
      expect(repos.writes.single.args['weight'], 61.1);
      expect(repos.writes.single.args['notes'], '直した');
      expect(queuedItems(), isEmpty);
    });

    test('同時に 1 回だけ: 走っている間の要求（何件でも）は、終わったあとの 1 回にまとめる', () async {
      final sender = await ready(items: [_item('a')]);
      repos.holds['createWeight'] = Completer<void>();
      repos.failNext('createWeight', _unavailable);

      sender.start();
      await until(() => repos.writes.isNotEmpty);
      var finished = 0;
      final requests = [
        sender.sendNow().then((_) => finished++),
        sender.sendNow().then((_) => finished++),
      ];
      sender.onResumed();
      sender.start();
      await pumpEventQueue();
      expect(repos.writes, hasLength(1));
      expect(finished, 0);

      releaseWrite('createWeight');
      await Future.wait(requests);

      // 1 回目（server でもう一度）のあとに、まとめた 1 回だけ走る（2 回目は押した時刻と UPDATE で届く）
      expect(writesOf(), [
        'createWeight:record-a',
        'createWeight:record-a',
        'updateWeight:record-a',
      ]);
      expect(finished, 2);
      expect(queuedItems(), isEmpty);
      // まとめた回が続いたので、1 回目の終わりにはタイマーを掛けない
      expect(timers.timers, isEmpty);
    });

    for (final (name, error, reason) in <(String, Object, String)>[
      ('通信の失敗', _offline, OutboxFailureReason.network),
      ('時間切れ', TimeoutException('20 秒'), OutboxFailureReason.timeout),
      (
        '認証の失敗',
        const AuthException('JWT expired', statusCode: '401'),
        OutboxFailureReason.auth,
      ),
    ]) {
      test('$name（もう一度）なら、待ちに戻して理由を残し、その回をやめる（ほかの項目も通らないため）', () async {
        final sender = await ready(items: [_item('a'), _item('b')]);
        repos.failNext('createWeight', error);

        await startAndWait(sender);

        expect(writesOf(), ['createWeight:record-a']);
        final a = itemOf('a')!;
        expect(a.state, OutboxState.pending);
        expect(a.lastReason, reason);
        expect(a.attempts, 1);
        expect(itemOf('b')!.attempts, 0);
        expect(timers.durations, [_seconds15]);
      });
    }

    for (final (name, error, reason) in <(String, Object, String)>[
      ('サーバーの一時的な失敗', _unavailable, OutboxFailureReason.server),
      ('分からない失敗', StateError('思わぬ失敗'), OutboxFailureReason.unknown),
    ]) {
      test('$name（もう一度）なら、待ちに戻して次の項目へ進む（計画上の判断 21）', () async {
        final sender = await ready(items: [_item('a'), _item('b')]);
        repos.failNext('createWeight', error);

        await startAndWait(sender);

        expect(writesOf(), ['createWeight:record-a', 'createWeight:record-b']);
        final a = itemOf('a')!;
        expect(a.state, OutboxState.pending);
        expect(a.lastReason, reason);
        expect(itemOf('b'), isNull);
        expect(timers.durations, [_seconds15]);
      });
    }

    test('送れなかった（拒否）なら、理由を残して送れなかったにし、次の項目へ進む', () async {
      final sender = await ready(items: [
        _item('a', recordedAt: _chosenAt),
        _item('b'),
      ]);
      repos.failNext('createWeight', _outOfRange);

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-a', 'createWeight:record-b']);
      final a = itemOf('a')!;
      expect(a.state, OutboxState.failed);
      expect(a.lastReason, OutboxFailureReason.recordedAtOutOfRange);
      expect(itemOf('b'), isNull);
      // 送れなかった項目は自動では送り直さないので、タイマーは掛けない
      expect(timers.timers, isEmpty);
    });

    test(
        '送る前に分かる誤り（values が読めない・作成で送れない列がある）は、送らずに送れなかった・invalid'
        '（計画上の判断 22）', () async {
      final sender = await ready(items: [
        _item('a', values: const {'notes': '体重が無い'}),
        _item('b', kind: RecordKind.exercise, values: const {
          'exercise_type': 'running',
          'duration': 30.5,
        }),
        _item('c', values: const {'weight': 61.1, 'source': 'manual'}),
        _item('d', kind: RecordKind.exercise, values: const {
          'exercise_type': 'running',
          'distance': 5,
        }),
      ]);

      await startAndWait(sender);

      expect(repos.writes, isEmpty);
      for (final id in ['a', 'b', 'c', 'd']) {
        expect(itemOf(id)!.state, OutboxState.failed);
        expect(itemOf(id)!.lastReason, OutboxFailureReason.invalid);
      }
    });

    test('回の初めに、送信中のまま残った項目（送ったあとの保存の失敗）を待ちに戻して送る', () async {
      final sender = await ready(items: [_item('a')]);
      repos.holds['createWeight'] = Completer<void>();
      sender.start();
      await until(() => repos.writes.isNotEmpty);
      // 届いたが、キューから消す保存も待ちに戻す保存も失敗する
      store.errors['save'] = const OutboxStorageException('書けません');
      releaseWrite('createWeight');
      await sender.idle;
      expect(itemOf('a')!.state, OutboxState.sending);

      store.errors.remove('save');
      await sender.sendNow();

      expect(writesOf(), [
        'createWeight:record-a',
        'createWeight:record-a',
        'updateWeight:record-a',
      ]);
      expect(queuedItems(), isEmpty);
    });
  });

  group('作成の日時（D3）と、2 回目からの UPDATE（計画上の判断 20）', () {
    test('「今」の 1 回目は日時を送らない（サーバーの時刻）。UPDATE はしない', () async {
      final sender = await ready(items: [_item('a')]);

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-a']);
      expect(repos.writes.single.args, {
        'clientId': _clientId,
        'weight': 61.1,
        'notes': '朝',
        'recordedAt': null,
      });
    });

    test('「今」の 2 回目からは押した時刻を送り、INSERT のあとに同じ列を UPDATE してから届いたとする', () async {
      final sender = await ready(items: [
        _item('a', attempts: 1, lastReason: OutboxFailureReason.timeout),
      ]);

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-a', 'updateWeight:record-a']);
      expect(repos.writes[0].args['recordedAt'], _pressedAt);
      // 日時は選んでいないので UPDATE に入れない（前の試行が届いていれば、その時刻のまま）
      expect(repos.writes[1].args, {'weight': 61.1, 'notes': '朝'});
      expect(queuedItems(), isEmpty);
    });

    test('日時を選んだ作成は、1 回目から選んだ日時。2 回目は UPDATE にも recorded_at を入れる', () async {
      final sender = await ready(items: [
        _item('a', recordedAt: _chosenAt),
        _item('b', recordedAt: _chosenAt, attempts: 2),
      ]);

      await startAndWait(sender);

      expect(writesOf(), [
        'createWeight:record-a',
        'createWeight:record-b',
        'updateWeight:record-b',
      ]);
      expect(repos.writes[0].args['recordedAt'], _chosenAt);
      expect(repos.writes[1].args['recordedAt'], _chosenAt);
      expect(repos.writes[2].args, {
        'weight': 61.1,
        'notes': '朝',
        'recorded_at': _chosenAt,
      });
    });

    test('食事: 推定の列を作成に渡し、2 回目の UPDATE には推定の列と写真の列（上げる先）も入れる', () async {
      copyOf('p1');
      const aiFoods = [
        {'name': '鮭の塩焼き', 'calories': 200},
      ];
      final sender = await ready(items: [
        _item(
          'a',
          kind: RecordKind.meal,
          values: const {
            'meal_type': 'dinner',
            'notes': '鮭',
            'calories': 520,
            'estimated_by_ai': true,
            'ai_foods': aiFoods,
          },
          photos: const [
            OutboxPhoto.stored('$_userA/ai/estimate.jpg'),
            OutboxPhoto.local('p1'),
          ],
          attempts: 1,
        ),
      ]);

      await startAndWait(sender);

      const images = ['$_userA/ai/estimate.jpg', '$_userA/p1.jpg'];
      expect(events, [
        'upload:$_userA/p1.jpg',
        'createMeal:record-a',
        'updateMeal:record-a',
      ]);
      expect(repos.writes[0].args, {
        'clientId': _clientId,
        'mealType': 'dinner',
        'notes': '鮭',
        'images': images,
        'estimateColumns': {
          'calories': 520,
          'estimated_by_ai': true,
          'ai_foods': aiFoods,
        },
        'recordedAt': _pressedAt,
      });
      expect(repos.writes[1].args, {
        'meal_type': 'dinner',
        'notes': '鮭',
        'calories': 520,
        'estimated_by_ai': true,
        'ai_foods': aiFoods,
        'images': images,
      });
    });

    test('食事: 推定も写真も無ければ、推定の列と写真の列は null で渡す', () async {
      final sender = await ready(items: [_item('a', kind: RecordKind.meal)]);

      await startAndWait(sender);

      expect(repos.writes.single.args['images'], isNull);
      expect(repos.writes.single.args['estimateColumns'], isNull);
    });

    test('運動: 列を作成に渡し、2 回目からは同じ列を UPDATE する', () async {
      final sender = await ready(items: [
        _item('a', kind: RecordKind.exercise, attempts: 3),
      ]);

      await startAndWait(sender);

      expect(
          writesOf(), ['createExercise:record-a', 'updateExercise:record-a']);
      expect(repos.writes[0].args, {
        'clientId': _clientId,
        'exerciseType': 'running',
        'memo': '朝ラン',
        'duration': 30,
        'calories': 200.0,
        'recordedAt': _pressedAt,
      });
      expect(repos.writes[1].args, {
        'exercise_type': 'running',
        'memo': '朝ラン',
        'duration': 30,
        'calories': 200.0,
      });
    });

    test('INSERT のあとの UPDATE が通信の失敗なら、もう一度（次は INSERT からやり直す）', () async {
      final sender = await ready(items: [_item('a', attempts: 1)]);
      repos.failNext('updateWeight', _offline);

      await startAndWait(sender);
      expect(itemOf('a')!.lastReason, OutboxFailureReason.network);

      await sender.sendNow();
      expect(writesOf(), [
        'createWeight:record-a',
        'updateWeight:record-a',
        'createWeight:record-a',
        'updateWeight:record-a',
      ]);
      expect(queuedItems(), isEmpty);
    });
  });

  group('写真（食事）', () {
    test(
        '端末のコピーを決めたパスへ順に上げてから記録を書く。もうストレージにある写真は上げない。'
        'images は写真の並びの上げる先', () async {
      final p1 = copyOf('p1');
      final p2 = copyOf('p2');
      final sender = await ready(items: [
        _item('a', kind: RecordKind.meal, photos: const [
          OutboxPhoto.local('p1'),
          OutboxPhoto.stored('$_userA/ai/estimate.jpg'),
          OutboxPhoto.local('p2'),
        ]),
      ]);

      await startAndWait(sender);

      expect(events, [
        'upload:$_userA/p1.jpg',
        'upload:$_userA/p2.jpg',
        'createMeal:record-a',
      ]);
      expect(
        [
          for (final upload in photoStorage.uploadToPathAttempts)
            upload.file.path,
        ],
        [p1.path, p2.path],
      );
      expect(repos.writes.single.args['images'], [
        '$_userA/p1.jpg',
        '$_userA/ai/estimate.jpg',
        '$_userA/p2.jpg',
      ]);
      expect(queuedItems(), isEmpty);
    });

    test('写真のコピーが無ければ、1 枚も上げずに送れなかった（photoMissing）', () async {
      copyOf('p1');
      final sender = await ready(items: [
        _item('a', kind: RecordKind.meal, photos: const [
          OutboxPhoto.local('p1'),
          OutboxPhoto.local('p2'),
        ]),
      ]);

      await startAndWait(sender);

      expect(photoStorage.uploadToPathAttempts, isEmpty);
      expect(repos.writes, isEmpty);
      expect(itemOf('a')!.state, OutboxState.failed);
      expect(itemOf('a')!.lastReason, OutboxFailureReason.photoMissing);
    });

    test('写真の途中の失敗はもう一度（記録は書かない）。次の回は同じパスへ上げ直してから書く', () async {
      copyOf('p1');
      copyOf('p2');
      final sender = await ready(items: [
        _item('a', kind: RecordKind.meal, photos: const [
          OutboxPhoto.local('p1'),
          OutboxPhoto.local('p2'),
        ]),
      ]);
      photoStorage.uploadToPathErrors['$_userA/p2.jpg'] = _offline;

      await startAndWait(sender);

      expect(events, ['upload:$_userA/p1.jpg', 'upload:$_userA/p2.jpg']);
      expect(itemOf('a')!.state, OutboxState.pending);
      expect(itemOf('a')!.lastReason, OutboxFailureReason.network);

      photoStorage.uploadToPathErrors.clear();
      events.clear();
      await sender.sendNow();

      expect(events, [
        'upload:$_userA/p1.jpg',
        'upload:$_userA/p2.jpg',
        'createMeal:record-a',
        'updateMeal:record-a',
      ]);
      expect(queuedItems(), isEmpty);
    });

    test('ストレージが写真を拒んだら送れなかった（photoRejected）', () async {
      copyOf('p1');
      final sender = await ready(items: [
        _item('a', kind: RecordKind.meal, photos: const [
          OutboxPhoto.local('p1'),
        ]),
      ]);
      photoStorage.uploadToPathErrors['$_userA/p1.jpg'] =
          const StorageException('Payload too large', statusCode: '413');

      await startAndWait(sender);

      expect(repos.writes, isEmpty);
      expect(itemOf('a')!.state, OutboxState.failed);
      expect(itemOf('a')!.lastReason, OutboxFailureReason.photoRejected);
    });
  });

  group('編集・削除', () {
    test('編集: values に日時（選んだとき）と写真の列（photos があれば上げる先。空なら null）を足して UPDATE する',
        () async {
      copyOf('p1');
      final sender = await ready(items: [
        _item(
          'a',
          kind: RecordKind.meal,
          operation: OutboxOperation.update,
          recordId: 'meal-1',
          recordedAt: _chosenAt,
          photos: const [
            OutboxPhoto.stored('$_userA/old.jpg'),
            OutboxPhoto.local('p1'),
          ],
        ),
        _item(
          'b',
          kind: RecordKind.meal,
          operation: OutboxOperation.update,
          recordId: 'meal-2',
          values: const {'meal_type': 'lunch'},
          photos: const [],
        ),
        _item(
          'c',
          operation: OutboxOperation.update,
          recordId: 'weight-1',
          values: const {'weight': 60.5, 'notes': null},
        ),
      ]);

      await startAndWait(sender);

      expect(events, [
        'upload:$_userA/p1.jpg',
        'updateMeal:meal-1',
        'updateMeal:meal-2',
        'updateWeight:weight-1',
      ]);
      expect(repos.writes[0].args, {
        'notes': '直した',
        'recorded_at': _chosenAt,
        'images': ['$_userA/old.jpg', '$_userA/p1.jpg'],
      });
      expect(repos.writes[1].args, {'meal_type': 'lunch', 'images': null});
      // 写真を変えない（photos が null）なら images は送らない。null の列はそのまま送る（空にする）
      expect(repos.writes[2].args, {'weight': 60.5, 'notes': null});
      expect(queuedItems(), isEmpty);
    });

    test('編集で変える列が無ければ、送らずに届いたとする', () async {
      final sender = await ready(items: [
        _item(
          'a',
          operation: OutboxOperation.update,
          recordId: 'weight-1',
          values: const {},
        ),
      ]);

      await startAndWait(sender);

      expect(repos.writes, isEmpty);
      expect(queuedItems(), isEmpty);
    });

    test('編集の行が無い（PGRST116）なら送れなかった（notFound）', () async {
      final sender = await ready(items: [
        _item('a', operation: OutboxOperation.update, recordId: 'weight-1'),
      ]);
      repos.failNext(
        'updateWeight',
        const PostgrestException(
          message: 'JSON object requested, multiple (or no) rows returned',
          code: 'PGRST116',
        ),
      );

      await startAndWait(sender);

      expect(itemOf('a')!.state, OutboxState.failed);
      expect(itemOf('a')!.lastReason, OutboxFailureReason.notFound);
    });

    test('削除: 種類ごとの repository で行を消す', () async {
      final sender = await ready(items: [
        _item('a', operation: OutboxOperation.delete, recordId: 'w-1'),
        _item(
          'b',
          kind: RecordKind.meal,
          operation: OutboxOperation.delete,
          recordId: 'm-1',
        ),
        _item(
          'c',
          kind: RecordKind.exercise,
          operation: OutboxOperation.delete,
          recordId: 'e-1',
        ),
      ]);

      await startAndWait(sender);

      expect(writesOf(), [
        'deleteWeight:w-1',
        'deleteMeal:m-1',
        'deleteExercise:e-1',
      ]);
      expect(queuedItems(), isEmpty);
    });
  });

  group('届いたあと', () {
    for (final kind in RecordKind.values) {
      test(
          '${kind.name}: complete のあと、その種類の記録と記録の連続を読み直し、'
          'リマインダーを record_saved で予約し直す', () async {
        final sender = await ready(items: [_item('a', kind: kind)]);
        List<OutboxItem>? queuedAtRefresh;
        reminders.onRefresh = () => queuedAtRefresh = queuedItems();

        await startAndWait(sender);
        await pumpEventQueue();

        expect(builds, {
          for (final k in RecordKind.values) k.name: k == kind ? 1 : 0,
          'streak': 1,
        });
        expect(reminders.refreshReasons, [OutboxSender.reminderRefreshReason]);
        expect(OutboxSender.reminderRefreshReason, 'record_saved');
        // 予約し直すときには、もうキューから消えている
        expect(queuedAtRefresh, isEmpty);
      });
    }

    test(
        'deleteOnSuccess は届いたあとにストレージから消す（待たない）。'
        'その項目とまだキューにある項目の写真が使うパスは消さない', () async {
      final sender = await ready(items: [
        _item(
          'a',
          kind: RecordKind.meal,
          operation: OutboxOperation.update,
          recordId: 'meal-1',
          photos: const [OutboxPhoto.stored('$_userA/own.jpg')],
          deleteOnSuccess: const [
            '$_userA/old.jpg',
            '$_userA/own.jpg',
            '$_userA/other.jpg',
          ],
        ),
        _item(
          'b',
          kind: RecordKind.meal,
          operation: OutboxOperation.update,
          recordId: 'meal-2',
          photos: const [OutboxPhoto.stored('$_userA/other.jpg')],
          state: OutboxState.failed,
          attempts: 1,
          lastReason: OutboxFailureReason.notFound,
        ),
      ]);

      await startAndWait(sender);
      await pumpEventQueue();

      expect(photoStorage.deleted, ['$_userA/old.jpg']);
    });

    test('送れなかった・もう一度のときは、読み直さず、リマインダーも deleteOnSuccess も触らない', () async {
      final sender = await ready(items: [
        _item('a', deleteOnSuccess: const ['$_userA/old.jpg']),
        _item(
          'b',
          kind: RecordKind.meal,
          deleteOnSuccess: const ['$_userA/old2.jpg'],
        ),
      ]);
      repos
        ..failNext('createWeight', _outOfRange)
        ..failNext('createMeal', _offline);

      await startAndWait(sender);
      await pumpEventQueue();

      expect(builds.values, everyElement(0));
      expect(reminders.refreshReasons, isEmpty);
      expect(photoStorage.deleted, isEmpty);
    });
  });

  group('attemptSoon', () {
    /// start を終えた空のキューに [items] を足した送る係
    Future<OutboxSender> withQueued(List<OutboxItem> items) async {
      final sender = await ready();
      await startAndWait(sender);
      for (final item in items) {
        await queue().enqueue(item);
      }
      return sender;
    }

    test('その項目を先に試し（そのあとキューの並びで送る）、届いたら delivered', () async {
      final sender = await withQueued([_item('a'), _item('b'), _item('c')]);

      final outcome = await sender.attemptSoon('c');
      await sender.idle;

      expect(outcome, _delivered);
      expect(writesOf(), [
        'createWeight:record-c',
        'createWeight:record-a',
        'createWeight:record-b',
      ]);
    });

    test('送れなかったら failed（理由と元の例外）、もう一度なら retry（理由と元の例外）', () async {
      final sender = await withQueued([
        _item('a'),
        _item('b', kind: RecordKind.exercise),
      ]);
      repos
        ..failNext('createWeight', _outOfRange)
        ..failAlways['createExercise'] = _offline;

      final a = sender.attemptSoon('a');
      final b = sender.attemptSoon('b');

      expect(
        await a,
        const OutboxAttemptOutcome.failed(
          OutboxFailureReason.recordedAtOutOfRange,
          error: _outOfRange,
        ),
      );
      expect(
        await b,
        const OutboxAttemptOutcome.retry(
          OutboxFailureReason.network,
          error: _offline,
        ),
      );
      await sender.idle;
      expect(itemOf('a')!.state, OutboxState.failed);
      expect(itemOf('b')!.state, OutboxState.pending);
    });

    test(
        '試さなかった項目は、回の終わりにキューの状態で返す（無い → delivered、送れなかった → failed〈その理由〉。'
        '回をほかの項目の通信の失敗でやめても同じ）', () async {
      final sender = await withQueued([_item('a')]);
      repos.failNext('createWeight', _outOfRange);
      await sender.attemptSoon('a');
      const failedOutOfRange = OutboxAttemptOutcome.failed(
        OutboxFailureReason.recordedAtOutOfRange,
      );

      expect(await sender.attemptSoon('gone'), _delivered);
      expect(await sender.attemptSoon('a'), failedOutOfRange);
      expect(writesOf(), ['createWeight:record-a']);

      // 待ちの b が通信の失敗で、回をやめる
      await queue().enqueue(_item('b'));
      repos.failNext('createWeight', _offline);
      expect(await sender.attemptSoon('gone'), _delivered);
      repos.failNext('createWeight', _offline);
      expect(await sender.attemptSoon('a'), failedOutOfRange);

      expect(writesOf(), [
        'createWeight:record-a',
        'createWeight:record-b',
        'createWeight:record-b',
      ]);
      expect(itemOf('b')!.lastReason, OutboxFailureReason.network);
    });

    test('走っている回があれば、その回のあとで試す（走っている回が先にその項目に届けば、その結果）', () async {
      final sender = await withQueued([_item('a')]);
      repos.holds['createWeight'] = Completer<void>();
      final first = sender.attemptSoon('a');
      await until(() => repos.writes.isNotEmpty);
      // a を送っている間に足した項目
      await queue().enqueue(_item('b'));
      var done = false;
      final second = sender.attemptSoon('b').whenComplete(() => done = true);
      await pumpEventQueue();
      expect(done, isFalse);
      expect(writesOf(), ['createWeight:record-a']);

      releaseWrite('createWeight');

      expect(await first, _delivered);
      expect(await second, _delivered);
      expect(writesOf(), ['createWeight:record-a', 'createWeight:record-b']);
    });

    test(
        '前に同じ記録の項目があれば、前の項目から送る。前の項目が通信の失敗なら、'
        '試さずに retry（その理由）を返す', () async {
      // 送信中の作成に編集をまとめず、後ろに足したあとの形（start の回はログインが合わず送らない）
      _sessionUser = null;
      final sender = await ready(items: [
        _item('a'),
        _item('b', operation: OutboxOperation.update, recordId: 'record-a'),
      ]);
      await startAndWait(sender);
      expect(repos.writes, isEmpty);
      _sessionUser = _userA;

      repos.failNext('createWeight', _offline);
      expect(
        await sender.attemptSoon('b'),
        const OutboxAttemptOutcome.retry(OutboxFailureReason.network),
      );
      expect(writesOf(), ['createWeight:record-a']);
      expect(itemOf('b')!.attempts, 0);

      // 前の項目が届けば、同じ回のうちに後ろの項目を試してその結果を返す
      expect(await sender.attemptSoon('b'), _delivered);
      expect(writesOf(), [
        'createWeight:record-a',
        'createWeight:record-a',
        'updateWeight:record-a',
        'updateWeight:record-a',
      ]);
      expect(queuedItems(), isEmpty);
    });

    test(
        'stop（ログアウト。セッションが消えたあと）: 待っている人には retry・auth で返し、タイマーを止める。'
        '送っていた項目は結果を使わずに待ちに戻し、このあとは start まで送らない', () async {
      final sender = await ready(items: [
        _item('a'),
        _item('b', kind: RecordKind.exercise),
      ]);
      repos.holds['createWeight'] = Completer<void>();
      sender.start();
      await until(() => repos.writes.isNotEmpty);
      final waiting = sender.attemptSoon('b');

      _sessionUser = null;
      sender.stop();
      expect(await waiting, _retryAuth);

      releaseWrite('createWeight');
      await sender.idle;
      expect(writesOf(), ['createWeight:record-a']);
      expect(itemOf('a')!.state, OutboxState.pending);
      expect(itemOf('a')!.lastReason, OutboxFailureReason.auth);
      expect(timers.active, isEmpty);

      // start までは、どのきっかけでも送らない
      _sessionUser = _userA;
      await sender.sendNow();
      sender.onResumed();
      await sender.idle;
      expect(await sender.attemptSoon('a'), _retryAuth);
      expect(timers.active, isEmpty);
      expect(writesOf(), ['createWeight:record-a']);

      await startAndWait(sender);
      expect(writesOf(), [
        'createWeight:record-a',
        'createWeight:record-a',
        'updateWeight:record-a',
        'createExercise:record-b',
      ]);
      expect(queuedItems(), isEmpty);
    });

    test('container を破棄したら、待っている人には retry・auth（走っていた回も例外を投げずに終わる）', () async {
      final sender = await ready(items: [_item('a'), _item('b')]);
      repos.holds['createWeight'] = Completer<void>();
      sender.start();
      await until(() => repos.writes.isNotEmpty);
      final waiting = sender.attemptSoon('b');

      container.dispose();
      expect(await waiting, _retryAuth);

      releaseWrite('createWeight');
      await sender.idle;
      expect(writesOf(), ['createWeight:record-a']);
      expect(timers.active, isEmpty);
    });
  });

  group('アカウント（計画上の判断 19）', () {
    test('ログイン中の uid がキューの uid と違えば送らない（attemptSoon は retry・auth）', () async {
      _sessionUser = _userB;
      final sender = await ready(items: [_item('a')]);

      await startAndWait(sender);

      expect(await sender.attemptSoon('a'), _retryAuth);
      expect(repos.writes, isEmpty);
      expect(itemOf('a')!.attempts, 0);
    });

    test('送る前（送信中にしたあと）に uid が変わったら、送らずに待ちに戻して（auth）その回をやめる', () async {
      final sender = await ready(items: [_item('a'), _item('b')]);
      final save = store.holds['save'] = Completer<void>();
      sender.start();
      // 送信中にする保存の途中でセッションが替わる
      await until(() => store.saves.isNotEmpty);
      _sessionUser = _userB;
      store.holds.remove('save');
      save.complete();
      await sender.idle;

      expect(repos.writes, isEmpty);
      final a = itemOf('a')!;
      expect(a.state, OutboxState.pending);
      expect(a.lastReason, OutboxFailureReason.auth);
      expect(itemOf('b')!.attempts, 0);
    });

    for (final (name, error) in <(String, Object?)>[
      ('届いた', null),
      ('拒否。anon のキーで送られたかもしれない', _outOfRange),
    ]) {
      test(
          '送ったあとに uid が変わったら、結果（$name）を使わずに待ちに戻し（auth）、その回をやめる'
          '（complete・markFailed・読み直しをしない）', () async {
        final sender = await ready(items: [_item('a'), _item('b')]);
        repos.holds['createWeight'] = Completer<void>();
        if (error != null) repos.failNext('createWeight', error);
        sender.start();
        await until(() => repos.writes.isNotEmpty);
        // トークンの更新が拒まれてセッションが消えた
        _sessionUser = null;
        releaseWrite('createWeight');
        await sender.idle;
        await pumpEventQueue();

        expect(writesOf(), ['createWeight:record-a']);
        final a = itemOf('a')!;
        expect(a.state, OutboxState.pending);
        expect(a.lastReason, OutboxFailureReason.auth);
        expect(reminders.refreshReasons, isEmpty);
        expect(builds.values, everyElement(0));
      });
    }

    test('回の途中でログインが変わったら、その回をやめる', () async {
      final sender = await ready(items: [_item('a'), _item('b')]);
      // a が届いたあと、b を選ぶ前に替わる
      reminders.onRefresh = () => _sessionUser = _userB;

      await startAndWait(sender);

      expect(writesOf(), ['createWeight:record-a']);
      expect(itemOf('a'), isNull);
      expect(itemOf('b')!.attempts, 0);
    });
  });

  group('端末の保存の失敗（OutboxStorageException）', () {
    test('キューを読み込めなければ、その回をやめて待っている人には retry・unknown。間隔のタイマーで読み直して送る',
        () async {
      store.files[_userA] = [_item('a')];
      store.errors['photoDirectory'] = const OutboxStorageException('作れません');
      makeContainer();
      await container.read(authNotifierProvider.future);
      final sender = container.read(outboxSenderProvider);

      sender.start();
      final outcome = await sender.attemptSoon('a');
      await sender.idle;

      expect(outcome, _retryUnknown);
      expect(repos.writes, isEmpty);
      expect(timers.active.single.duration, _seconds15);

      store.errors.remove('photoDirectory');
      timers.active.single.fire();
      await sender.idle;
      expect(writesOf(), ['createWeight:record-a']);
      expect(queuedItems(), isEmpty);
    });

    test('送信中にする保存に失敗したら、送らずにその回をやめる（項目は待ちのまま）', () async {
      final sender = await ready(items: [_item('a')]);
      store.errors['save'] = const OutboxStorageException('書けません');

      sender.start();
      final outcome = await sender.attemptSoon('a');
      await sender.idle;

      expect(outcome, _retryUnknown);
      expect(repos.writes, isEmpty);
      expect(itemOf('a')!.state, OutboxState.pending);
      expect(itemOf('a')!.attempts, 0);

      store.errors.remove('save');
      await sender.sendNow();
      expect(writesOf(), ['createWeight:record-a']);
      expect(queuedItems(), isEmpty);
    });

    for (final (name, error) in <(String, Object?)>[
      ('届いた（complete）', null),
      ('送れなかった（markFailed）', _outOfRange),
      ('もう一度（markPending）', _offline),
    ]) {
      test(
          '$name の結果を保存できなければ、待っている人には retry・unknown でその回をやめる。'
          '送信中のまま残った項目は次の回の初めに待ちに戻して送る（二重にならない）', () async {
        final sender = await ready(items: [
          _item('a'),
          _item('b', kind: RecordKind.meal),
        ]);
        repos.holds['createWeight'] = Completer<void>();
        if (error != null) repos.failNext('createWeight', error);
        sender.start();
        await until(() => repos.writes.isNotEmpty);
        final waiting = sender.attemptSoon('a');
        store.errors['save'] = const OutboxStorageException('書けません');

        releaseWrite('createWeight');

        expect(await waiting, _retryUnknown);
        await sender.idle;
        expect(itemOf('a')!.state, OutboxState.sending);
        expect(writesOf(), ['createWeight:record-a']);
        // 未送信が残るので、間隔のタイマーで送り直す
        expect(timers.active.single.duration, _seconds15);

        store.errors.remove('save');
        timers.active.single.fire();
        await sender.idle;

        expect(writesOf(), [
          'createWeight:record-a',
          'createWeight:record-a',
          'updateWeight:record-a',
          'createMeal:record-b',
        ]);
        expect(queuedItems(), isEmpty);
      });
    }
  });

  group('間隔のタイマー', () {
    test('未送信が残れば 15 秒 → 30 秒 → 1 分 → 2 分 → 5 分 → 5 分（鳴ったら送ってみる）', () async {
      final sender = await ready(items: [_item('a')]);
      repos.failAlways['createWeight'] = _offline;

      await startAndWait(sender);
      for (var i = 0; i < 5; i++) {
        timers.active.single.fire();
        await sender.idle;
      }

      expect(timers.durations, [
        _seconds15,
        _seconds30,
        _minute1,
        _minutes2,
        _minutes5,
        _minutes5,
      ]);
      expect(repos.writes, hasLength(6));
      expect(timers.active, hasLength(1));
    });

    test('届いたら最初の段に戻す', () async {
      // a はいつもサーバーの一時的な失敗（次へ進む）、b は 2 回通信の失敗のあとに届く
      final sender = await ready(items: [
        _item('a', kind: RecordKind.exercise),
        _item('b'),
      ]);
      repos
        ..failAlways['createExercise'] = _unavailable
        ..failNext('createWeight', _offline)
        ..failNext('createWeight', _offline);

      await startAndWait(sender);
      timers.active.single.fire();
      await sender.idle;
      timers.active.single.fire();
      await sender.idle;

      expect(timers.durations, [_seconds15, _seconds30, _seconds15]);
      expect(itemOf('b'), isNull);
    });

    test('未送信が残らなければタイマーを掛けず、段を最初に戻す', () async {
      final sender = await ready(items: [_item('a')]);
      repos
        ..failNext('createWeight', _offline)
        ..failNext('createWeight', _offline);

      await startAndWait(sender);
      timers.active.single.fire();
      await sender.idle;
      expect(timers.durations, [_seconds15, _seconds30]);
      // 記録のタブの「消す」で消された
      await queue().discard('a');
      timers.active.single.fire();
      await sender.idle;
      expect(timers.active, isEmpty);

      // 次に未送信が残ったときは最初の段から
      await queue().enqueue(_item('b'));
      repos.failNext('createWeight', _offline);
      await sender.attemptSoon('b');
      await sender.idle;
      expect(timers.durations.last, _seconds15);
    });

    test('背面ではタイマーを掛けず（走っている送信は続ける）、前面に戻ったら最初の段から送ってみる', () async {
      final sender = await ready(items: [_item('a')]);
      repos.failAlways['createWeight'] = _offline;
      await startAndWait(sender);
      timers.active.single.fire();
      await sender.idle;
      expect(timers.active.single.duration, _seconds30);

      sender.onPaused();
      expect(timers.active, isEmpty);
      expect(timers.timers.last.cancelled, isTrue);

      // 背面になる前に始まった送信は続け、終わってもタイマーは掛けない
      repos.holds['createWeight'] = Completer<void>();
      sender.onResumed();
      await until(() => repos.writes.length == 3);
      sender.onPaused();
      releaseWrite('createWeight');
      await sender.idle;
      expect(repos.writes, hasLength(3));
      expect(timers.active, isEmpty);

      sender.onResumed();
      await sender.idle;
      expect(repos.writes, hasLength(4));
      expect(timers.active.single.duration, _seconds15);
    });

    test('sendNow は最初の段に戻して送り、その回が終わるまで待つ', () async {
      final sender = await ready(items: [_item('a')]);
      repos.failAlways['createWeight'] = _offline;
      await startAndWait(sender);
      timers.active.single.fire();
      await sender.idle;
      timers.active.single.fire();
      await sender.idle;
      expect(timers.active.single.duration, _minute1);

      await sender.sendNow();

      expect(repos.writes, hasLength(4));
      expect(timers.timers[2].cancelled, isTrue);
      expect(timers.active.single.duration, _seconds15);
    });
  });

  group('本物の repository（偽のサーバー）', () {
    late FakeSupabaseRestServer server;
    late SupabaseClient client;

    setUp(() async {
      server = await FakeSupabaseRestServer.start();
      client = server.client();
    });

    tearDown(() async {
      await client.dispose();
      await server.close();
    });

    test(
        '2 回目の作成: 前の試行が届いていれば 23505 の読み直しで前の行が返り、この回の中身を UPDATE してから届いたとする'
        '（押した時刻は末尾 Z の UTC で送る）', () async {
      const path = '/rest/v1/weight_records';
      final previous = {
        'id': 'record-a',
        'client_id': _clientId,
        'weight': 60.0,
        'notes': '前の中身',
        'recorded_at': '2026-12-05T22:30:03Z',
        'source': 'manual',
        'message_id': null,
        'created_at': '2026-12-05T22:30:03Z',
        'updated_at': '2026-12-05T22:30:03Z',
      };
      server
        ..respond(
          path,
          {
            'code': '23505',
            'details': 'Key (id)=(record-a) already exists.',
            'hint': null,
            'message': 'duplicate key value violates unique constraint '
                '"weight_records_pkey"',
          },
          status: 409,
          method: 'POST',
        )
        ..respond(path, [previous], method: 'GET')
        ..respond(
          path,
          {...previous, 'weight': 61.1, 'notes': '朝'},
          method: 'PATCH',
        );
      final sender = await ready(
        items: [
          _item('a', attempts: 1, lastReason: OutboxFailureReason.timeout),
        ],
        weightRepository: WeightRepository(
          client: client,
          writeTimeout: const Duration(seconds: 5),
        ),
      );

      await startAndWait(sender);

      expect(
        [for (final request in server.requests) request.method],
        ['POST', 'GET', 'PATCH'],
      );
      expect(server.requests[0].body, {
        'id': 'record-a',
        'client_id': _clientId,
        'weight': 61.1,
        'notes': '朝',
        'source': 'manual',
        'recorded_at': '2026-12-05T22:30:00.000Z',
      });
      expect(server.requests[2].query['id'], 'eq.record-a');
      expect(server.requests[2].body, {'weight': 61.1, 'notes': '朝'});
      expect(queuedItems(), isEmpty);
    });
  });
}
