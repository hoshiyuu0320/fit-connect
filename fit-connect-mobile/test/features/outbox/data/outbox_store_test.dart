import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

/// FileOutboxStore のテスト。outbox のフォルダは一時フォルダの下にする（path_provider は使わない）
const _userA = '11111111-1111-4111-8111-111111111111';
const _userB = '22222222-2222-4222-8222-222222222222';
const _clientId = '33333333-3333-4333-8333-333333333333';

final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

OutboxItem _item(
  String id, {
  String uid = _userA,
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  Map<String, Object?> values = const {'weight': 61.1},
  List<OutboxPhoto>? photos,
  DateTime? queuedAt,
}) =>
    OutboxItem(
      id: id,
      uid: uid,
      clientId: _clientId,
      kind: kind,
      operation: operation,
      recordId: 'record-$id',
      values: values,
      pressedAt: DateTime.utc(2026, 12, 5, 22),
      photos: photos,
      queuedAt: queuedAt ?? DateTime.utc(2026, 12, 5, 22),
    );

void main() {
  late Directory root;
  late Directory base;
  late FileOutboxStore store;

  setUp(() {
    root = Directory.systemTemp.createTempSync('outbox_store_test');
    // まだ無いフォルダ（保存・写真のコピーが作る）
    base = Directory('${root.path}/outbox');
    store = FileOutboxStore(baseDirectory: () async => base);
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  File queueFile(String uid) => File('${base.path}/$uid.json');

  /// フォルダの中の名前（無ければ空）
  List<String> namesIn(String directory) => Directory(directory).existsSync()
      ? [
          for (final entity in Directory(directory).listSync())
            entity.path.split('/').last,
        ]
      : [];

  File source([List<int> bytes = const [1, 2, 3]]) =>
      File('${root.path}/picked.jpg')..writeAsBytesSync(bytes);

  group('load・save', () {
    test('ファイルが無ければ空（何も作らない）', () async {
      expect(await store.load(_userA), isEmpty);
      expect(base.existsSync(), isFalse);
    });

    test('保存して読むと、同じ項目が同じ並びで戻る（version 1 の JSON。一時ファイルは残らない）', () async {
      final items = [
        _item('i1'),
        _item(
          'i2',
          kind: RecordKind.meal,
          operation: OutboxOperation.update,
          values: {
            'meal_type': 'dinner',
            'notes': null,
            'ai_foods': [
              {'name': '鮭', 'calories': 200.0},
            ],
          },
          photos: const [
            OutboxPhoto.stored('$_userA/old.jpg'),
            OutboxPhoto.local('aaaaaaaa-0000-4000-8000-000000000001'),
          ],
        ),
        _item(
          'i3',
          kind: RecordKind.exercise,
          operation: OutboxOperation.delete,
          values: const {},
        ),
      ];

      await store.save(_userA, items);

      expect(await store.load(_userA), items);
      final json = jsonDecode(queueFile(_userA).readAsStringSync()) as Map;
      expect(json['version'], 1);
      expect(json['items'], [for (final item in items) item.toJson()]);
      expect(namesIn(base.path), ['$_userA.json']);
    });

    test('並びは保存したときのまま（queuedAt で並べ替えない。時計が戻っても作成が先）', () async {
      final create = _item('create', queuedAt: DateTime.utc(2026, 12, 5, 10));
      final update = _item(
        'update',
        operation: OutboxOperation.update,
        queuedAt: DateTime.utc(2026, 12, 5, 9),
      );

      await store.save(_userA, [create, update]);

      expect((await store.load(_userA)).map((item) => item.id),
          ['create', 'update']);
    });

    test('保存し直すと置き換わる（空でも保存できる）', () async {
      await store.save(_userA, [_item('i1'), _item('i2')]);
      await store.save(_userA, [_item('i2')]);
      expect(await store.load(_userA), [_item('i2')]);

      await store.save(_userA, const []);
      expect(await store.load(_userA), isEmpty);
      expect(queueFile(_userA).existsSync(), isTrue);
    });

    test('アカウントごとに分かれる（別のアカウントの項目を読まない）', () async {
      await store.save(_userA, [_item('a1')]);
      await store
          .save(_userB, [_item('b1', uid: _userB), _item('b2', uid: _userB)]);

      expect(await store.load(_userA), [_item('a1')]);
      expect(await store.load(_userB),
          [_item('b1', uid: _userB), _item('b2', uid: _userB)]);
      expect(await store.load('44444444-4444-4444-8444-444444444444'), isEmpty);
      expect(namesIn(base.path),
          unorderedEquals(['$_userA.json', '$_userB.json']));
    });

    test('ほかのアカウントの項目は保存しない（ArgumentError。ファイルは変わらない）', () async {
      await store.save(_userA, [_item('a1')]);

      await expectLater(
        store.save(_userA, [_item('a2'), _item('b1', uid: _userB)]),
        throwsArgumentError,
      );
      expect(await store.load(_userA), [_item('a1')]);
    });

    test('保存の途中で失敗すると OutboxStorageException（前のファイルが残る）', () async {
      await store.save(_userA, [_item('i1')]);
      // 一時ファイルの場所にフォルダがあって書けない
      Directory('${queueFile(_userA).path}.tmp').createSync();

      await expectLater(
        store.save(_userA, [_item('i2')]),
        throwsA(isA<OutboxStorageException>()
            .having((e) => e.cause, 'cause', isA<FileSystemException>())),
      );
      expect(await store.load(_userA), [_item('i1')]);
    });
  });

  group('読めないファイル', () {
    final brokenFiles = <String, List<int>>{
      'JSON でない': utf8.encode('{"version": 1, "items": ['),
      '空のファイル': const [],
      'UTF-8 でない': const [0xff, 0xfe, 0x00],
      'オブジェクトでない': utf8.encode('[]'),
      'version が 2': utf8.encode(jsonEncode({'version': 2, 'items': []})),
      'version が無い': utf8.encode(jsonEncode({'items': []})),
      'items が配列でない': utf8.encode(jsonEncode({'version': 1, 'items': {}})),
      '読めない項目が1つある': utf8.encode(jsonEncode({
        'version': 1,
        'items': [
          _item('i1').toJson(),
          _item('i2').toJson()..['kind'] = 'sleep',
        ],
      })),
      '必須の欄が無い項目': utf8.encode(jsonEncode({
        'version': 1,
        'items': [_item('i1').toJson()..remove('record_id')],
      })),
      'ほかのアカウントの項目': utf8.encode(jsonEncode({
        'version': 1,
        'items': [_item('b1', uid: _userB).toJson()],
      })),
    };

    for (final MapEntry(key: label, value: bytes) in brokenFiles.entries) {
      test('$label: 脇に退けて（<uid>.json.broken-<ミリ秒>）空から始める', () async {
        base.createSync(recursive: true);
        queueFile(_userA).writeAsBytesSync(bytes);

        expect(await store.load(_userA), isEmpty);

        expect(queueFile(_userA).existsSync(), isFalse);
        final asidePattern =
            RegExp('^${RegExp.escape(_userA)}\\.json\\.broken-\\d+\$');
        final aside = [
          for (final name in namesIn(base.path))
            if (asidePattern.hasMatch(name)) File('${base.path}/$name'),
        ];
        expect(aside, hasLength(1));
        expect(aside.single.readAsBytesSync(), bytes);

        // 空から保存・読み込みができ、脇に退けたファイルは残る
        await store.save(_userA, [_item('new')]);
        expect(await store.load(_userA), [_item('new')]);
        expect(aside.single.existsSync(), isTrue);
      });
    }
  });

  group('outbox のフォルダが使えないとき', () {
    test('フォルダの場所にファイルがある: 保存・写真は OutboxStorageException、読む・消すは投げない', () async {
      final blocked = File('${root.path}/blocked')..writeAsStringSync('');
      final failing =
          FileOutboxStore(baseDirectory: () async => Directory(blocked.path));

      await expectLater(failing.save(_userA, [_item('i1')]),
          throwsA(isA<OutboxStorageException>()));
      await expectLater(failing.photoDirectory(_userA),
          throwsA(isA<OutboxStorageException>()));
      await expectLater(failing.copyPhoto(_userA, source()),
          throwsA(isA<OutboxStorageException>()));
      expect(await failing.load(_userA), isEmpty);
      await failing.deletePhotos(_userA, ['p1']);
      await failing.deleteUnreferencedPhotos(_userA, const {});
      await failing.clear(_userA);
      expect(blocked.existsSync(), isTrue);
    });

    test('フォルダが分からない（path_provider の失敗）: 同じく、読む・消すは投げない', () async {
      final failing = FileOutboxStore(
        baseDirectory: () async =>
            throw const FileSystemException('application support が無い'),
      );

      await expectLater(failing.save(_userA, [_item('i1')]),
          throwsA(isA<OutboxStorageException>()));
      await expectLater(failing.photoDirectory(_userA),
          throwsA(isA<OutboxStorageException>()));
      expect(await failing.load(_userA), isEmpty);
      await failing.deletePhotos(_userA, ['p1']);
      await failing.deleteUnreferencedPhotos(_userA, const {});
      await failing.clear(_userA);
    });
  });

  group('写真のコピー', () {
    test('photoDirectory は outbox/<uid>/photos の絶対パス（無ければ作る）', () async {
      final directory = await store.photoDirectory(_userA);

      expect(directory, '${base.path}/$_userA/photos');
      expect(Directory(directory).isAbsolute, isTrue);
      expect(Directory(directory).existsSync(), isTrue);
      expect(await store.photoDirectory(_userA), directory);
    });

    test('copyPhoto は <photoId>.jpg にコピーし、新しい photoId（UUID v4）を返す', () async {
      final picked = source([7, 8, 9]);

      final first = await store.copyPhoto(_userA, picked);
      final second = await store.copyPhoto(_userA, picked);

      expect(first, matches(_uuidV4));
      expect(second, matches(_uuidV4));
      expect(second, isNot(first));
      final directory = await store.photoDirectory(_userA);
      expect(File('$directory/$first.jpg').readAsBytesSync(), [7, 8, 9]);
      expect(
          namesIn(directory), unorderedEquals(['$first.jpg', '$second.jpg']));
      expect(picked.readAsBytesSync(), [7, 8, 9]);

      // 状態の photoFile・上げる先と同じ名前
      final snapshot =
          OutboxSnapshot(uid: _userA, photoDirectory: directory, loaded: true);
      expect(snapshot.photoFile(first)!.readAsBytesSync(), [7, 8, 9]);
      expect(
          OutboxPhoto.local(first).uploadPathFor(_userA), '$_userA/$first.jpg');
    });

    test('コピーできなければ OutboxStorageException（書きかけを残さない）', () async {
      await expectLater(
        store.copyPhoto(_userA, File('${root.path}/missing.jpg')),
        throwsA(isA<OutboxStorageException>()),
      );
      expect(namesIn(await store.photoDirectory(_userA)), isEmpty);
    });

    test('deletePhotos は指定したコピーだけ消す（無いもの・使えない名前は飛ばす）', () async {
      final picked = source();
      final ids = [
        await store.copyPhoto(_userA, picked),
        await store.copyPhoto(_userA, picked),
        await store.copyPhoto(_userA, picked),
      ];
      // パスの区切りを含む名前で、フォルダの外を消さない
      base.createSync(recursive: true);
      final outside = File('${base.path}/outside.jpg')..writeAsStringSync('x');

      await store.deletePhotos(
          _userA, [ids[0], ids[2], 'missing-id', '../../outside']);

      expect(namesIn(await store.photoDirectory(_userA)), ['${ids[1]}.jpg']);
      expect(outside.existsSync(), isTrue);
    });

    test('deletePhotos はフォルダが無くても投げない', () async {
      await store.deletePhotos(_userB, ['p1']);
      expect(Directory('${base.path}/$_userB').existsSync(), isFalse);
    });

    test('deleteUnreferencedPhotos は keep に無いファイルをすべて消す（ほかのアカウントは残す）',
        () async {
      final picked = source();
      final kept = await store.copyPhoto(_userA, picked);
      final dropped = await store.copyPhoto(_userA, picked);
      final directory = await store.photoDirectory(_userA);
      File('$directory/partial.tmp').writeAsBytesSync([0]);
      File('$directory/$dropped.jpg.part').writeAsBytesSync([0]);
      final other = await store.copyPhoto(_userB, picked);

      await store.deleteUnreferencedPhotos(_userA, {kept, 'not-there'});

      expect(namesIn(directory), ['$kept.jpg']);
      expect(namesIn(await store.photoDirectory(_userB)), ['$other.jpg']);
    });

    test('deleteUnreferencedPhotos はフォルダが無くても投げない', () async {
      await store.deleteUnreferencedPhotos(_userA, const {});
      expect(base.existsSync(), isFalse);
    });
  });

  group('clear', () {
    test('そのアカウントのキュー（一時ファイル・脇に退けたファイルも）と写真を消し、ほかは残す', () async {
      final picked = source();
      await store.save(_userA, [_item('a1')]);
      await store.copyPhoto(_userA, picked);
      File('${queueFile(_userA).path}.tmp').writeAsStringSync('{');
      File('${queueFile(_userA).path}.broken-1733369400000')
          .writeAsStringSync('{');
      await store.save(_userB, [_item('b1', uid: _userB)]);
      final otherPhoto = await store.copyPhoto(_userB, picked);

      await store.clear(_userA);

      expect(namesIn(base.path), unorderedEquals([_userB, '$_userB.json']));
      expect(await store.load(_userA), isEmpty);
      expect(await store.load(_userB), [_item('b1', uid: _userB)]);
      expect(namesIn(await store.photoDirectory(_userB)), ['$otherPhoto.jpg']);
    });

    test('何も無くても投げない', () async {
      await store.clear(_userA);
      expect(base.existsSync(), isFalse);
    });

    test('ファイル名に使えない uid では何も消さない（読むと空、保存・写真のフォルダは ArgumentError）', () async {
      await store.save(_userA, [_item('a1')]);
      final photo = await store.copyPhoto(_userA, source());

      for (final uid in ['', '.', '..', 'a/b', r'a\b']) {
        await store.clear(uid);
        expect(await store.load(uid), isEmpty, reason: uid);
        await expectLater(store.save(uid, const []), throwsArgumentError,
            reason: uid);
        await expectLater(store.photoDirectory(uid), throwsArgumentError,
            reason: uid);
      }

      expect(await store.load(_userA), [_item('a1')]);
      expect(namesIn(await store.photoDirectory(_userA)), ['$photo.jpg']);
    });
  });

  test('outboxStoreProvider はアプリで1つの FileOutboxStore', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final store = container.read(outboxStoreProvider);
    expect(store, isA<FileOutboxStore>());
    expect(container.read(outboxStoreProvider), same(store));
  });
}
