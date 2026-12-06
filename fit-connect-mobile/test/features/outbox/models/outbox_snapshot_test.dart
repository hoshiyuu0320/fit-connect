import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

const _uid = '11111111-1111-4111-8111-111111111111';

OutboxItem _item(
  String id, {
  required RecordKind kind,
  OutboxState state = OutboxState.pending,
}) =>
    OutboxItem(
      id: id,
      uid: _uid,
      clientId: 'client-1',
      kind: kind,
      operation: OutboxOperation.create,
      recordId: 'record-$id',
      pressedAt: DateTime.utc(2026, 12, 5),
      state: state,
      queuedAt: DateTime.utc(2026, 12, 5),
    );

void main() {
  test('empty: ログインしていない（項目なし・読み込んでいない・写真のフォルダなし）', () {
    const empty = OutboxSnapshot.empty;

    expect(empty.uid, isNull);
    expect(empty.items, isEmpty);
    expect(empty.photoDirectory, isNull);
    expect(empty.loaded, isFalse);
    expect(empty.unsentCount, 0);
    for (final kind in RecordKind.values) {
      expect(empty.itemsOf(kind), isEmpty);
      expect(empty.pendingCountOf(kind), 0);
      expect(empty.failedCountOf(kind), 0);
    }
    expect(empty.photoFile('p1'), isNull);
  });

  test('items は並びのまま、変更できない複製を持つ', () {
    final items = [
      _item('b', kind: RecordKind.weight),
      _item('a', kind: RecordKind.meal),
    ];
    final snapshot = OutboxSnapshot(uid: _uid, items: items, loaded: true);

    items.clear();

    expect(snapshot.items.map((item) => item.id), ['b', 'a']);
    expect(() => snapshot.items.add(_item('c', kind: RecordKind.exercise)),
        throwsUnsupportedError);
  });

  test('copyWith は項目・写真のフォルダ・読み込みを替え、アカウントはそのまま', () {
    final loading = OutboxSnapshot(uid: _uid);
    final loaded = loading.copyWith(
      items: [_item('a', kind: RecordKind.weight)],
      photoDirectory: '/data/outbox/$_uid/photos',
      loaded: true,
    );

    expect(loaded.uid, _uid);
    expect(loaded.items.single.id, 'a');
    expect(loaded.photoDirectory, '/data/outbox/$_uid/photos');
    expect(loaded.loaded, isTrue);

    final emptied = loaded.copyWith(items: const []);
    expect(emptied.items, isEmpty);
    expect(emptied.photoDirectory, '/data/outbox/$_uid/photos');
    expect(emptied.loaded, isTrue);
    expect(loaded.items, hasLength(1));
  });

  group('photoFile', () {
    test('写真のフォルダの <photoId>.jpg', () {
      final snapshot = OutboxSnapshot(
        uid: _uid,
        photoDirectory: '/data/outbox/$_uid/photos',
        loaded: true,
      );

      expect(
        snapshot.photoFile('aaaaaaaa-0000-4000-8000-000000000001')!.path,
        '/data/outbox/$_uid/photos/aaaaaaaa-0000-4000-8000-000000000001.jpg',
      );
    });

    test('写真のフォルダが分からなければ null（読み込み前）', () {
      expect(OutboxSnapshot(uid: _uid).photoFile('p1'), isNull);
    });

    test('ファイル名に使えない photoId なら null', () {
      final snapshot = OutboxSnapshot(
        uid: _uid,
        photoDirectory: '/data/outbox/$_uid/photos',
        loaded: true,
      );

      for (final photoId in ['', '..', '../other', 'a/b', 'a.jpg']) {
        expect(snapshot.photoFile(photoId), isNull, reason: photoId);
      }
    });
  });

  group('件数', () {
    final snapshot = OutboxSnapshot(
      uid: _uid,
      items: [
        _item('w1', kind: RecordKind.weight),
        _item('m1', kind: RecordKind.meal, state: OutboxState.sending),
        _item('w2', kind: RecordKind.weight, state: OutboxState.failed),
        _item('w3', kind: RecordKind.weight, state: OutboxState.sending),
        _item('m2', kind: RecordKind.meal, state: OutboxState.failed),
        _item('m3', kind: RecordKind.meal, state: OutboxState.failed),
      ],
      loaded: true,
    );

    test('itemsOf はその種類の項目だけ（並びのまま）', () {
      expect(snapshot.itemsOf(RecordKind.weight).map((item) => item.id),
          ['w1', 'w2', 'w3']);
      expect(snapshot.itemsOf(RecordKind.meal).map((item) => item.id),
          ['m1', 'm2', 'm3']);
      expect(snapshot.itemsOf(RecordKind.exercise), isEmpty);
    });

    test('送信待ちは待ち＋送信中、送れなかったは別に数える（種類ごと）', () {
      expect(snapshot.pendingCountOf(RecordKind.weight), 2);
      expect(snapshot.failedCountOf(RecordKind.weight), 1);
      expect(snapshot.pendingCountOf(RecordKind.meal), 1);
      expect(snapshot.failedCountOf(RecordKind.meal), 2);
      expect(snapshot.pendingCountOf(RecordKind.exercise), 0);
      expect(snapshot.failedCountOf(RecordKind.exercise), 0);
    });

    test('未送信はすべての種類の待ち・送信中・送れなかった', () {
      expect(snapshot.unsentCount, 6);
    });
  });
}
