import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

import '../../quick_record/fakes.dart';
import '../fakes.dart';

/// 送信キューの provider（outboxQueueProvider）のテスト。
///
/// ログイン（authNotifierProvider）・端末の保存（outboxStoreProvider）・写真の保存（recordPhotoStorageProvider）を
/// 偽物に差し替える。端末のファイルにもストレージにも触れない
const _userA = '11111111-1111-4111-8111-111111111111';
const _userB = '22222222-2222-4222-8222-222222222222';
const _clientId = '33333333-3333-4333-8333-333333333333';

final _t0 = DateTime.utc(2026, 12, 5, 22);

/// 今ログインしているユーザー（null なら未ログイン）
String? _signedInUser;

class _FakeAuth extends AuthNotifier {
  @override
  Future<User?> build() async {
    final id = _signedInUser;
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

OutboxItem _item(
  String id, {
  String uid = _userA,
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  String? recordId,
  Map<String, Object?> values = const {'weight': 61.1},
  List<OutboxPhoto>? photos,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
  String? lastReason,
  DateTime? queuedAt,
}) =>
    OutboxItem(
      id: id,
      uid: uid,
      clientId: _clientId,
      kind: kind,
      operation: operation,
      recordId: recordId ?? 'record-$id',
      values: values,
      pressedAt: _t0,
      photos: photos,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
      lastReason: lastReason,
      queuedAt: queuedAt ?? _t0,
    );

/// 食事の項目（写真つき）
OutboxItem _meal(
  String id, {
  OutboxOperation operation = OutboxOperation.create,
  String recordId = 'record-1',
  List<OutboxPhoto>? photos,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
}) =>
    _item(
      id,
      kind: RecordKind.meal,
      operation: operation,
      recordId: recordId,
      values: operation == OutboxOperation.delete
          ? const {}
          : const {'meal_type': 'lunch', 'notes': '鮭'},
      photos: photos,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
    );

/// [_userA] の端末のコピー [photoId] の上げる先
String _uploadPath(String photoId) => '$_userA/$photoId.jpg';

List<String> _ids(Iterable<OutboxItem> items) => [for (final i in items) i.id];

void main() {
  late FakeOutboxStore store;
  late FakeRecordPhotoStorage storage;

  setUp(() {
    _signedInUser = _userA;
    store = FakeOutboxStore();
    storage = FakeRecordPhotoStorage(userId: _userA);
  });

  /// 偽物で差し替えた container（画面の代わりにキューを購読する）
  ProviderContainer makeContainer() {
    final container = ProviderContainer(overrides: [
      authNotifierProvider.overrideWith(_FakeAuth.new),
      outboxStoreProvider.overrideWithValue(store),
      recordPhotoStorageProvider.overrideWithValue(storage),
    ]);
    addTearDown(container.dispose);
    container.listen(outboxQueueProvider, (_, __) {});
    return container;
  }

  OutboxQueue queueOf(ProviderContainer container) =>
      container.read(outboxQueueProvider.notifier);

  OutboxSnapshot stateOf(ProviderContainer container) =>
      container.read(outboxQueueProvider);

  /// ログインを終え、キューを作った container（読み込みは待たない）
  Future<ProviderContainer> signedIn() async {
    final container = makeContainer();
    await container.read(authNotifierProvider.future);
    stateOf(container);
    return container;
  }

  /// ログインを終え、キューの読み込みが終わった container
  Future<ProviderContainer> start() async {
    final container = await signedIn();
    await queueOf(container).whenLoaded();
    return container;
  }

  /// ログインしているユーザーを [uid] にする（null はログアウト。キューの作り直しは次に読んだとき）
  Future<void> signInAs(ProviderContainer container, String? uid) async {
    _signedInUser = uid;
    container.invalidate(authNotifierProvider);
    await container.read(authNotifierProvider.future);
  }

  /// [operation] の hold を外して終わらせる
  void release(String operation) => store.holds.remove(operation)!.complete();

  int countOf(String entry) => store.log.where((e) => e == entry).length;

  group('読み込み', () {
    test('ログインしていなければ空で、ファイルを読まない', () async {
      _signedInUser = null;
      final container = makeContainer();
      await container.read(authNotifierProvider.future);

      expect(stateOf(container), same(OutboxSnapshot.empty));
      expect(await queueOf(container).whenLoaded(), same(OutboxSnapshot.empty));
      expect(store.log, isEmpty);
    });

    test('まず uid だけの読み込み前の状態にし、続けて読む（whenLoaded は読み終えるまで待つ）', () async {
      store.files[_userA] = [_item('a')];
      store.holds['load'] = Completer<void>();
      final container = await signedIn();

      final before = stateOf(container);
      expect(before.uid, _userA);
      expect(before.loaded, isFalse);
      expect(before.items, isEmpty);
      expect(before.photoDirectory, isNull);

      var done = false;
      final loading =
          queueOf(container).whenLoaded().whenComplete(() => done = true);
      await pumpEventQueue();
      expect(done, isFalse);

      release('load');
      final loaded = await loading;
      expect(loaded.uid, _userA);
      expect(loaded.loaded, isTrue);
      expect(_ids(loaded.items), ['a']);
      expect(loaded.photoDirectory, store.photoDirectoryOf(_userA));
      expect(stateOf(container), same(loaded));
    });

    test('送信中は待ちに戻して保存する（attempts・理由はそのまま。ほかの状態は変えない）', () async {
      store.files[_userA] = [
        _item('a',
            state: OutboxState.sending, attempts: 2, lastReason: 'network'),
        _item('b'),
        _item('c',
            state: OutboxState.failed, attempts: 1, lastReason: 'rejected'),
      ];
      final container = await start();

      final items = stateOf(container).items;
      expect([
        for (final i in items) i.state
      ], [
        OutboxState.pending,
        OutboxState.pending,
        OutboxState.failed,
      ]);
      expect(items[0].attempts, 2);
      expect(items[0].lastReason, 'network');
      expect(items[2].lastReason, 'rejected');
      expect(store.saves, hasLength(1));
      expect(store.files[_userA], items);
    });

    test('送信中が無ければ保存しない', () async {
      store.files[_userA] = [
        _item('a'),
        _item('b', state: OutboxState.failed, attempts: 1),
      ];
      await start();

      expect(store.saves, isEmpty);
    });

    test('並びはファイルの並び（足した順）のまま。queuedAt で並べ替えない', () async {
      store.files[_userA] = [
        _item('later', queuedAt: _t0.add(const Duration(minutes: 5))),
        _item('earlier', queuedAt: _t0),
      ];
      final container = await start();
      expect(_ids(stateOf(container).items), ['later', 'earlier']);

      // 足した項目は、queuedAt が古くても最後
      await queueOf(container).enqueue(
        _item('oldest', queuedAt: _t0.subtract(const Duration(hours: 1))),
      );
      expect(_ids(stateOf(container).items), ['later', 'earlier', 'oldest']);
      expect(_ids(store.files[_userA]!), ['later', 'earlier', 'oldest']);
    });

    test('写真のフォルダの中で、どの項目も使っていないコピーを消す', () async {
      store.files[_userA] = [
        _meal('a', photos: [
          const OutboxPhoto.local('p1'),
          OutboxPhoto.stored(_uploadPath('old')),
        ]),
        _meal('b',
            operation: OutboxOperation.update,
            recordId: 'record-2',
            photos: [const OutboxPhoto.local('p2')]),
      ];
      store.photos[_userA] = {'p1', 'p2', 'orphan'};
      await start();

      expect(store.cleanups.single.uid, _userA);
      expect(store.cleanups.single.keep, {'p1', 'p2'});
      expect(store.photos[_userA], {'p1', 'p2'});
    });

    test('送信中を戻す保存に失敗しても読み込む（メモリの上では待ち）', () async {
      store.files[_userA] = [
        _item('a', state: OutboxState.sending, attempts: 1),
      ];
      store.errors['save'] = const OutboxStorageException('書けない');
      final container = await start();

      final snapshot = stateOf(container);
      expect(snapshot.loaded, isTrue);
      expect(snapshot.items.single.state, OutboxState.pending);
      // ファイルは送信中のまま（次の読み込みで戻る）
      expect(store.files[_userA]!.single.state, OutboxState.sending);
    });

    test('写真のフォルダを作れなければ読み込めず、次に要るときに読み直す', () async {
      store.files[_userA] = [_item('a')];
      store.errors['photoDirectory'] = const OutboxStorageException('作れない');
      final container = await signedIn();
      final queue = queueOf(container);

      await expectLater(
          queue.whenLoaded(), throwsA(isA<OutboxStorageException>()));
      expect(stateOf(container).loaded, isFalse);
      await expectLater(
        queue.enqueue(_item('b')),
        throwsA(isA<OutboxStorageException>()),
      );
      expect(store.saves, isEmpty);

      store.errors.remove('photoDirectory');
      final loaded = await queue.whenLoaded();
      expect(loaded.loaded, isTrue);
      expect(_ids(loaded.items), ['a']);
    });

    test('ファイルの読み出しが例外を投げたら OutboxStorageException', () async {
      store.errors['load'] = StateError('読めない');
      final container = await signedIn();

      await expectLater(
        queueOf(container).whenLoaded(),
        throwsA(isA<OutboxStorageException>()
            .having((e) => e.cause, 'cause', isA<StateError>())),
      );
      expect(stateOf(container).loaded, isFalse);
    });
  });

  group('ログインしているアカウントが変わったとき', () {
    test('読み直す。ログアウトでは空にし、どのアカウントのファイルも消さない', () async {
      store.files[_userA] = [_item('a')];
      store.files[_userB] = [_item('b', uid: _userB)];
      final container = await start();
      final queue = queueOf(container);
      expect(_ids(stateOf(container).items), ['a']);

      await signInAs(container, _userB);
      final b = await queue.whenLoaded();
      expect(b.uid, _userB);
      expect(_ids(b.items), ['b']);

      await signInAs(container, null);
      expect(await queue.whenLoaded(), same(OutboxSnapshot.empty));
      expect(stateOf(container), same(OutboxSnapshot.empty));
      expect(_ids(store.files[_userA]!), ['a']);
      expect(_ids(store.files[_userB]!), ['b']);
      expect(store.log.where((e) => e.startsWith('clear:')), isEmpty);

      // 同じアカウントで入り直したら、そのアカウントの項目を読む
      await signInAs(container, _userA);
      expect(_ids((await queue.whenLoaded()).items), ['a']);
    });

    test('同じユーザーのまま（トークンの更新・AuthNotifier の作り直し）なら読み直さない', () async {
      final container = await start();
      final before = stateOf(container);

      container.invalidate(authNotifierProvider);
      await container.read(authNotifierProvider.future);
      await pumpEventQueue();

      expect(stateOf(container), same(before));
      expect(countOf('load:$_userA'), 1);
    });

    test('読み込みの途中で変わったら、前のアカウントの結果を捨てる', () async {
      store.files[_userA] = [_item('a')];
      store.files[_userB] = [_item('b', uid: _userB)];
      store.holds['load'] = Completer<void>();
      final container = await signedIn();
      await pumpEventQueue();
      expect(store.log, ['load:$_userA']);

      await signInAs(container, _userB);
      stateOf(container);
      release('load');

      final loaded = await queueOf(container).whenLoaded();
      expect(loaded.uid, _userB);
      expect(_ids(loaded.items), ['b']);
      expect(store.cleanups.map((c) => c.uid), [_userB]);
    });

    test('書き換えの途中で変わったら、前のアカウントのファイルにだけ書き、新しいアカウントには混ぜない', () async {
      store.files[_userB] = [_item('b', uid: _userB)];
      final container = await start();
      final queue = queueOf(container);
      store.holds['save'] = Completer<void>();

      final enqueuing = queue.enqueue(_item('a'));
      await pumpEventQueue();
      expect(store.saves.single.uid, _userA);

      await signInAs(container, _userB);
      stateOf(container);
      release('save');

      // 項目は前のアカウントのファイルに入っている
      expect(
        await enqueuing,
        const OutboxEnqueueResult(itemId: 'a', mergedIntoExisting: false),
      );
      final loaded = await queue.whenLoaded();
      expect(loaded.uid, _userB);
      expect(_ids(loaded.items), ['b']);
      expect(_ids(store.files[_userA]!), ['a']);
      expect(_ids(store.files[_userB]!), ['b']);
      expect(store.saves.map((s) => s.uid), [_userA]);
    });

    test('足す前に変わっていたら StateError で、どのファイルにも書かない', () async {
      store.files[_userB] = [_item('b', uid: _userB)];
      store.holds['load'] = Completer<void>();
      final container = await signedIn();
      await pumpEventQueue();
      final enqueuing = queueOf(container).enqueue(_item('a'));

      await signInAs(container, _userB);
      stateOf(container);
      release('load');

      await expectLater(enqueuing, throwsStateError);
      expect(store.saves, isEmpty);
      expect(stateOf(container).uid, _userB);
      expect(_ids(stateOf(container).items), ['b']);
    });
  });

  group('addPhoto', () {
    test('もうストレージにある写真はそのまま（コピーしない）', () async {
      final container = await start();

      expect(
        await queueOf(container)
            .addPhoto(OutboxPhotoInput.stored(_uploadPath('old'))),
        OutboxPhoto.stored(_uploadPath('old')),
      );
      expect(store.copySources, isEmpty);
    });

    test('ほかの場所のファイルは写真のフォルダへコピーする', () async {
      final container = await start();
      final picked = File('/picker/IMG_0001.jpg');

      expect(
        await queueOf(container).addPhoto(OutboxPhotoInput.file(picked)),
        const OutboxPhoto.local('copy-1'),
      );
      expect(store.copySources, [picked]);
      expect(store.photos[_userA], {'copy-1'});
    });

    test('送信待ちの写真（フォルダの中のコピー）はコピーせず、その photoId のまま', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();
      final file = stateOf(container).photoFile('p1')!;

      expect(
        await queueOf(container).addPhoto(OutboxPhotoInput.file(file)),
        const OutboxPhoto.local('p1'),
      );
      expect(store.copySources, isEmpty);
    });

    test('フォルダの中のコピーでも、どの項目も使っていなければ（届いたあと）上げる先の写真にする', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();
      final queue = queueOf(container);
      final file = stateOf(container).photoFile('p1')!;
      // シートを開いている間に届いた（コピーは消える）
      await queue.complete('a');

      expect(
        await queue.addPhoto(OutboxPhotoInput.file(file)),
        OutboxPhoto.stored(_uploadPath('p1')),
      );
      expect(store.copySources, isEmpty);
    });

    test('ログインしていなければ StateError（コピーしない）', () async {
      _signedInUser = null;
      final container = await signedIn();

      await expectLater(
        queueOf(container)
            .addPhoto(OutboxPhotoInput.file(File('/picker/IMG_0001.jpg'))),
        throwsStateError,
      );
      expect(store.copySources, isEmpty);
    });

    test('コピーできなければ OutboxStorageException', () async {
      final container = await start();
      store.errors['copyPhoto'] = const OutboxStorageException('書けない');

      await expectLater(
        queueOf(container)
            .addPhoto(OutboxPhotoInput.file(File('/picker/IMG_0001.jpg'))),
        throwsA(isA<OutboxStorageException>()),
      );
    });

    test('読み込み（使っていないコピーの掃除）が終わってからコピーする（掃除でコピーが消えない）', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1', 'orphan'};
      store.holds['deleteUnreferencedPhotos'] = Completer<void>();
      final container = await signedIn();
      await pumpEventQueue();
      expect(store.log.last, 'deleteUnreferencedPhotos:$_userA');

      final adding = queueOf(container)
          .addPhoto(OutboxPhotoInput.file(File('/picker/IMG_0001.jpg')));
      await pumpEventQueue();
      expect(store.copySources, isEmpty);

      release('deleteUnreferencedPhotos');
      expect(await adding, const OutboxPhoto.local('copy-1'));
      expect(store.photos[_userA], {'p1', 'copy-1'});
    });
  });

  group('enqueue', () {
    test('ファイルに保存してから状態に入れ、足した項目の id を返す', () async {
      final container = await start();
      store.holds['save'] = Completer<void>();

      final enqueuing = queueOf(container).enqueue(_item('a'));
      await pumpEventQueue();
      expect(_ids(store.saves.single.items), ['a']);
      expect(stateOf(container).items, isEmpty);

      release('save');
      expect(
        await enqueuing,
        const OutboxEnqueueResult(itemId: 'a', mergedIntoExisting: false),
      );
      expect(_ids(stateOf(container).items), ['a']);
      expect(store.files[_userA], stateOf(container).items);
    });

    test('同じ記録の前の項目にまとめる（位置はそのまま）', () async {
      store.files[_userA] = [
        _item('a', recordId: 'r1'),
        _item('b', recordId: 'r2'),
      ];
      final container = await start();

      final result = await queueOf(container).enqueue(_item(
        'c',
        operation: OutboxOperation.update,
        recordId: 'r1',
        values: const {'weight': 60.0},
      ));

      expect(
        result,
        const OutboxEnqueueResult(itemId: 'a', mergedIntoExisting: true),
      );
      final items = stateOf(container).items;
      expect(_ids(items), ['a', 'b']);
      expect(items[0].operation, OutboxOperation.create);
      expect(items[0].values, {'weight': 60.0});
      expect(store.files[_userA], items);
    });

    test('作成の取り消しで消し合うと itemId は null。作成の写真のコピーを消し、上げる先もストレージから消してみる',
        () async {
      store.files[_userA] = [
        _meal('a', photos: [
          const OutboxPhoto.local('p1'),
          OutboxPhoto.stored(_uploadPath('old')),
        ]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();

      final result = await queueOf(container)
          .enqueue(_meal('d', operation: OutboxOperation.delete));

      expect(
        result,
        const OutboxEnqueueResult(itemId: null, mergedIntoExisting: true),
      );
      expect(stateOf(container).items, isEmpty);
      expect(store.files[_userA], isEmpty);
      expect(store.photos[_userA], isEmpty);
      // もうストレージにある写真（stored）は消さない
      expect(storage.deleted, [_uploadPath('p1')]);
    });

    test('編集で外した写真のコピーを消し、上げる先をストレージから消してみる', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();
      // 読み込みのあとに addPhoto でコピーした写真
      store.photos[_userA]!.add('p2');

      await queueOf(container).enqueue(_meal(
        'e',
        operation: OutboxOperation.update,
        photos: [const OutboxPhoto.local('p2')],
      ));

      expect(stateOf(container).items.single.photos,
          [const OutboxPhoto.local('p2')]);
      expect(store.photos[_userA], {'p2'});
      expect(storage.deleted, [_uploadPath('p1')]);
    });

    test('ログインしていなければ StateError で、保存しない', () async {
      _signedInUser = null;
      final container = await signedIn();

      await expectLater(
          queueOf(container).enqueue(_item('a')), throwsStateError);
      expect(store.saves, isEmpty);
    });

    test('ログインしているアカウントの項目でなければ StateError で、保存しない', () async {
      final container = await start();

      await expectLater(
        queueOf(container).enqueue(_item('b', uid: _userB)),
        throwsStateError,
      );
      expect(store.saves, isEmpty);
      expect(stateOf(container).items, isEmpty);
    });

    test('保存に失敗したら、状態を変えずに OutboxStorageException（外れた写真も消さない）', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();
      final queue = queueOf(container);
      final before = stateOf(container);
      store.errors['save'] = const OutboxStorageException('書けない');

      await expectLater(
        queue.enqueue(_meal('d', operation: OutboxOperation.delete)),
        throwsA(isA<OutboxStorageException>()),
      );
      expect(stateOf(container), same(before));
      expect(_ids(store.files[_userA]!), ['a']);
      expect(store.photos[_userA], {'p1'});
      expect(storage.deleted, isEmpty);

      // 次の書き換えは、前の失敗を引き継がない
      store.errors.remove('save');
      await queue.enqueue(_item('b'));
      expect(_ids(stateOf(container).items), ['a', 'b']);
    });

    test('読み込みが終わるまで待ってから、読み込んだ項目の後ろに足す', () async {
      store.files[_userA] = [_item('a')];
      store.holds['load'] = Completer<void>();
      final container = await signedIn();

      final enqueuing = queueOf(container).enqueue(_item('b'));
      await pumpEventQueue();
      expect(store.saves, isEmpty);

      release('load');
      await enqueuing;
      expect(_ids(stateOf(container).items), ['a', 'b']);
      expect(_ids(store.files[_userA]!), ['a', 'b']);
    });

    test('同時に足しても、前の書き換えが終わってから次を行い、両方残る', () async {
      final container = await start();
      final queue = queueOf(container);
      store.holds['save'] = Completer<void>();

      final first = queue.enqueue(_item('a'));
      final second = queue.enqueue(_item('b'));
      await pumpEventQueue();
      expect(store.saves, hasLength(1));

      release('save');
      await Future.wait([first, second]);
      expect(
        [for (final save in store.saves) _ids(save.items)],
        [
          ['a'],
          ['a', 'b'],
        ],
      );
      expect(_ids(stateOf(container).items), ['a', 'b']);
    });
  });

  group('状態の変化', () {
    test('markSending: 待ちを送信中にして attempts を 1 増やし、保存して、その項目を返す', () async {
      store.files[_userA] = [_item('a', lastReason: 'network')];
      final container = await start();

      final sending = await queueOf(container).markSending('a');

      expect(sending, isNotNull);
      expect(sending!.state, OutboxState.sending);
      expect(sending.attempts, 1);
      expect(sending.lastReason, 'network');
      expect(stateOf(container).items.single, sending);
      expect(store.files[_userA]!.single, sending);
    });

    test('markSending: 待ちでない・無い項目は何もしないで null', () async {
      store.files[_userA] = [
        _item('a'),
        _item('f', state: OutboxState.failed, attempts: 1),
      ];
      final container = await start();
      final queue = queueOf(container);
      await queue.markSending('a');
      final saves = store.saves.length;

      expect(await queue.markSending('a'), isNull);
      expect(await queue.markSending('f'), isNull);
      expect(await queue.markSending('missing'), isNull);
      expect(store.saves, hasLength(saves));
      expect(stateOf(container).items[0].attempts, 1);
    });

    test('markPending: 送信中を待ちに戻し、理由を残す（理由を渡さなければ消す）', () async {
      store.files[_userA] = [_item('a'), _item('b')];
      final container = await start();
      final queue = queueOf(container);
      await queue.markSending('a');
      await queue.markSending('b');

      await queue.markPending('a', reason: 'timeout');
      await queue.markPending('b');

      final items = stateOf(container).items;
      expect(items[0].state, OutboxState.pending);
      expect(items[0].lastReason, 'timeout');
      expect(items[0].attempts, 1);
      expect(items[1].state, OutboxState.pending);
      expect(items[1].lastReason, isNull);
      expect(store.files[_userA], items);
    });

    test('markFailed: 送信中を送れなかったにして、理由を残す', () async {
      store.files[_userA] = [_item('a')];
      final container = await start();
      final queue = queueOf(container);
      await queue.markSending('a');

      await queue.markFailed('a', 'rejected');

      final item = stateOf(container).items.single;
      expect(item.state, OutboxState.failed);
      expect(item.lastReason, 'rejected');
      expect(item.attempts, 1);
      expect(store.files[_userA]!.single, item);
    });

    test('markPending・markFailed: 送信中でない項目は変えない', () async {
      store.files[_userA] = [
        _item('a'),
        _item('f', state: OutboxState.failed, attempts: 1, lastReason: 'x'),
      ];
      final container = await start();
      final queue = queueOf(container);
      final before = stateOf(container);

      await queue.markPending('f', reason: 'network');
      await queue.markFailed('a', 'rejected');
      await queue.markFailed('missing', 'rejected');

      expect(stateOf(container), same(before));
      expect(store.saves, isEmpty);
    });

    test('resetToPending: 送れなかったを待ちに戻し、理由を消す（attempts はそのまま）', () async {
      store.files[_userA] = [
        _item('d',
            operation: OutboxOperation.delete,
            values: const {},
            state: OutboxState.failed,
            attempts: 1,
            lastReason: 'server'),
        _item('a'),
      ];
      final container = await start();
      final queue = queueOf(container);

      await queue.resetToPending('d');
      await queue.resetToPending('a');

      final items = stateOf(container).items;
      expect(items[0].state, OutboxState.pending);
      expect(items[0].lastReason, isNull);
      expect(items[0].attempts, 1);
      expect(items[1], _item('a'));
      expect(store.saves, hasLength(1));
    });

    test('保存に失敗したら、状態を変えずに OutboxStorageException', () async {
      store.files[_userA] = [_item('a')];
      final container = await start();
      final before = stateOf(container);
      store.errors['save'] = const OutboxStorageException('書けない');

      await expectLater(
        queueOf(container).markSending('a'),
        throwsA(isA<OutboxStorageException>()),
      );
      expect(stateOf(container), same(before));
    });
  });

  group('complete', () {
    test('項目を消し、ほかの項目が使っていないコピーだけ消す（ストレージには触れない）', () async {
      store.files[_userA] = [
        _meal('a', photos: [
          const OutboxPhoto.local('p1'),
          const OutboxPhoto.local('p2'),
        ], deleteOnSuccess: [
          _uploadPath('old')
        ]),
      ];
      store.photos[_userA] = {'p1', 'p2'};
      final container = await start();
      final queue = queueOf(container);
      // 読み込みのあとに addPhoto でコピーした写真
      store.photos[_userA]!.add('p3');
      await queue.markSending('a');
      // 送っている間の編集は後ろに足す（p2 は使い続ける）
      await queue.enqueue(_meal(
        'b',
        operation: OutboxOperation.update,
        photos: [const OutboxPhoto.local('p2'), const OutboxPhoto.local('p3')],
      ));

      await queue.complete('a');

      expect(_ids(stateOf(container).items), ['b']);
      expect(_ids(store.files[_userA]!), ['b']);
      expect(store.photos[_userA], {'p2', 'p3'});
      expect(storage.deleted, isEmpty);
    });

    test('無い項目は何もしない', () async {
      store.files[_userA] = [_item('a')];
      final container = await start();
      final before = stateOf(container);

      await queueOf(container).complete('missing');

      expect(stateOf(container), same(before));
      expect(store.saves, isEmpty);
    });
  });

  group('discard', () {
    test('待ちで送ったことが無い項目: コピーを消し、上げる先をストレージから消してみる', () async {
      store.files[_userA] = [
        _meal('a', photos: [
          const OutboxPhoto.local('p1'),
          OutboxPhoto.stored(_uploadPath('old')),
        ], deleteOnSuccess: [
          _uploadPath('removed')
        ]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();

      await queueOf(container).discard('a');

      expect(stateOf(container).items, isEmpty);
      expect(store.files[_userA], isEmpty);
      expect(store.photos[_userA], isEmpty);
      // もうストレージにある写真と、届いたあとに消すはずだった写真は消さない
      expect(storage.deleted, [_uploadPath('p1')]);
    });

    test('送れなかったで 1 回だけ送った項目も、ストレージから消してみる', () async {
      store.files[_userA] = [
        _meal('a',
            photos: [const OutboxPhoto.local('p1')],
            state: OutboxState.failed,
            attempts: 1),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();

      await queueOf(container).discard('a');

      expect(store.photos[_userA], isEmpty);
      expect(storage.deleted, [_uploadPath('p1')]);
    });

    test('届いていたかもしれない項目（待ちで 1 回以上・送れなかったで 2 回以上・送信中）は、コピーだけ消す', () async {
      store.files[_userA] = [
        _meal('pending',
            recordId: 'r1',
            photos: [const OutboxPhoto.local('p1')],
            attempts: 1),
        _meal('failed',
            recordId: 'r2',
            photos: [const OutboxPhoto.local('p2')],
            state: OutboxState.failed,
            attempts: 2),
        _meal('sending',
            recordId: 'r3', photos: [const OutboxPhoto.local('p3')]),
      ];
      store.photos[_userA] = {'p1', 'p2', 'p3'};
      final container = await start();
      final queue = queueOf(container);
      await queue.markSending('sending');

      await queue.discard('pending');
      await queue.discard('failed');
      await queue.discard('sending');

      expect(stateOf(container).items, isEmpty);
      expect(store.photos[_userA], isEmpty);
      expect(storage.deleted, isEmpty);
    });

    test('ほかの項目が使っている写真は、コピーもストレージも消さない', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();
      final queue = queueOf(container);
      // 読み込みのあとに addPhoto でコピーした写真
      store.photos[_userA]!.add('p2');
      await queue.markSending('a');
      await queue.enqueue(_meal(
        'b',
        operation: OutboxOperation.update,
        photos: [const OutboxPhoto.local('p1'), const OutboxPhoto.local('p2')],
      ));

      await queue.discard('b');

      expect(_ids(stateOf(container).items), ['a']);
      expect(store.photos[_userA], {'p1'});
      expect(storage.deleted, [_uploadPath('p2')]);
    });

    test('無い項目は何もしない', () async {
      store.files[_userA] = [_item('a')];
      final container = await start();
      final before = stateOf(container);

      await queueOf(container).discard('missing');

      expect(stateOf(container), same(before));
      expect(store.saves, isEmpty);
      expect(storage.deleted, isEmpty);
    });
  });

  group('clearAccount', () {
    test('今のアカウントなら、ファイルと写真を消して状態を空（読み込み済み）にする', () async {
      store.files[_userA] = [
        _meal('a', photos: [const OutboxPhoto.local('p1')]),
      ];
      store.photos[_userA] = {'p1'};
      final container = await start();

      await queueOf(container).clearAccount(_userA);

      expect(store.files.containsKey(_userA), isFalse);
      expect(store.photos.containsKey(_userA), isFalse);
      final snapshot = stateOf(container);
      expect(snapshot.uid, _userA);
      expect(snapshot.items, isEmpty);
      expect(snapshot.loaded, isTrue);
      expect(snapshot.photoDirectory, store.photoDirectoryOf(_userA));
    });

    test('ほかのアカウントなら、そのファイルと写真だけ消す（今の状態は変えない）', () async {
      store.files[_userA] = [_item('a')];
      store.files[_userB] = [_item('b', uid: _userB)];
      store.photos[_userB] = {'p1'};
      final container = await start();
      final before = stateOf(container);

      await queueOf(container).clearAccount(_userB);

      expect(store.files.containsKey(_userB), isFalse);
      expect(store.photos.containsKey(_userB), isFalse);
      expect(_ids(store.files[_userA]!), ['a']);
      expect(stateOf(container), same(before));
    });

    test('順番待ちの中で、走っている書き換えが終わってから消す', () async {
      final container = await start();
      final queue = queueOf(container);
      store.holds['save'] = Completer<void>();

      final enqueuing = queue.enqueue(_item('a'));
      await pumpEventQueue();
      final clearing = queue.clearAccount(_userA);
      await pumpEventQueue();
      expect(countOf('clear:$_userA'), 0);

      release('save');
      await enqueuing;
      await clearing;
      expect(store.log.sublist(store.log.length - 2),
          ['save:$_userA', 'clear:$_userA']);
      expect(store.files.containsKey(_userA), isFalse);
      expect(stateOf(container).items, isEmpty);
    });

    test('ログアウトのあとに呼んでも、そのアカウントのファイルと写真を消す', () async {
      store.files[_userA] = [_item('a')];
      store.photos[_userA] = {'p1'};
      final container = await start();

      await signInAs(container, null);
      await queueOf(container).clearAccount(_userA);

      expect(store.files.containsKey(_userA), isFalse);
      expect(store.photos.containsKey(_userA), isFalse);
      expect(stateOf(container), same(OutboxSnapshot.empty));
    });
  });

  test('itemById: 項目を返す（無ければ null）', () async {
    store.files[_userA] = [_item('a'), _item('b')];
    final container = await start();
    final queue = queueOf(container);

    expect(queue.itemById('b'), _item('b'));
    expect(queue.itemById('missing'), isNull);
  });
}
