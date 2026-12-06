import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/outbox/domain/outbox_merge.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

/// 同じ記録の項目のまとめ方（設計 §4.3）のテスト
const _uid = '11111111-1111-4111-8111-111111111111';
const _clientId = '22222222-2222-4222-8222-222222222222';

final _t0 = DateTime.utc(2026, 12, 5, 22);
final _t1 = DateTime.utc(2026, 12, 5, 22, 5);
final _t2 = DateTime.utc(2026, 12, 5, 22, 10);

/// 端末のコピー [photoId] の上げる先
String _path(String photoId) => '$_uid/$photoId.jpg';

OutboxItem _item(
  String id, {
  required OutboxOperation operation,
  String recordId = 'record-1',
  RecordKind kind = RecordKind.meal,
  Map<String, Object?> values = const {},
  DateTime? recordedAt,
  DateTime? pressedAt,
  List<OutboxPhoto>? photos,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
  String? lastReason,
  DateTime? queuedAt,
}) =>
    OutboxItem(
      id: id,
      uid: _uid,
      clientId: _clientId,
      kind: kind,
      operation: operation,
      recordId: recordId,
      values: values,
      recordedAt: recordedAt,
      pressedAt: pressedAt ?? _t0,
      photos: photos,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
      lastReason: lastReason,
      queuedAt: queuedAt ?? _t0,
    );

OutboxItem _create(
  String id, {
  String recordId = 'record-1',
  RecordKind kind = RecordKind.meal,
  Map<String, Object?> values = const {'meal_type': 'lunch', 'notes': '鮭'},
  DateTime? recordedAt,
  List<OutboxPhoto>? photos,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
  String? lastReason,
}) =>
    _item(
      id,
      operation: OutboxOperation.create,
      recordId: recordId,
      kind: kind,
      values: values,
      recordedAt: recordedAt,
      photos: photos,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
      lastReason: lastReason,
    );

OutboxItem _update(
  String id, {
  String recordId = 'record-1',
  RecordKind kind = RecordKind.meal,
  Map<String, Object?> values = const {'notes': '鮭とごはん'},
  DateTime? recordedAt,
  List<OutboxPhoto>? photos,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
  String? lastReason,
}) =>
    _item(
      id,
      operation: OutboxOperation.update,
      recordId: recordId,
      kind: kind,
      values: values,
      recordedAt: recordedAt,
      photos: photos,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
      lastReason: lastReason,
      pressedAt: _t1,
      queuedAt: _t1,
    );

OutboxItem _delete(
  String id, {
  String recordId = 'record-1',
  RecordKind kind = RecordKind.meal,
  List<String> deleteOnSuccess = const [],
  OutboxState state = OutboxState.pending,
  int attempts = 0,
}) =>
    _item(
      id,
      operation: OutboxOperation.delete,
      recordId: recordId,
      kind: kind,
      deleteOnSuccess: deleteOnSuccess,
      state: state,
      attempts: attempts,
      pressedAt: _t2,
      queuedAt: _t2,
    );

/// 別の記録の項目（まとめの対象にならない）
OutboxItem _other(String id) => _create(id, recordId: 'record-$id');

void main() {
  group('前の項目が無い・送信中', () {
    test('前の項目が無ければ、後ろに足す（足した項目が送る対象）', () {
      final queue = [_other('a'), _other('b')];
      final incoming = _create('c');

      final result = mergeOutboxItem(queue, incoming);

      expect(result.items, [...queue, incoming]);
      expect(result.itemId, 'c');
      expect(result.mergedIntoExisting, isFalse);
      expect(result.releasedPhotoIds, isEmpty);
      expect(result.releasedUploadPaths, isEmpty);
    });

    test('同じ recordId でも種類が違えば別の記録（まとめない）', () {
      final queue = [_create('a', kind: RecordKind.weight)];
      final incoming = _update('b');

      final result = mergeOutboxItem(queue, incoming);

      expect(result.items, [...queue, incoming]);
      expect(result.itemId, 'b');
      expect(result.mergedIntoExisting, isFalse);
    });

    for (final previous in [
      _create('a', state: OutboxState.sending, attempts: 1),
      _update('a', state: OutboxState.sending, attempts: 1),
      _delete('a', state: OutboxState.sending, attempts: 1),
    ]) {
      test('前の項目（${previous.operation.name}）が送信中なら、まとめずに後ろに足す', () {
        for (final incoming in [_update('b'), _delete('b')]) {
          final result = mergeOutboxItem([previous], incoming);

          expect(result.items, [previous, incoming]);
          expect(result.itemId, 'b');
          expect(result.mergedIntoExisting, isFalse);
        }
      });
    }

    test('「前の項目」は同じ記録の最後の項目（送信中の作成のあとの、待ちの編集にまとめる）', () {
      final sending = _create('a', state: OutboxState.sending, attempts: 1);
      final pendingUpdate = _update('b', values: {'notes': '1回目'});
      final incoming = _update('c', values: {'notes': '2回目'});

      final result = mergeOutboxItem([sending, pendingUpdate], incoming);

      expect(result.items, [
        sending,
        pendingUpdate.copyWith(values: {'notes': '2回目'}),
      ]);
      expect(result.itemId, 'b');
      expect(result.mergedIntoExisting, isTrue);
    });
  });

  group('前が作成', () {
    test(
        '編集を重ねる: values は後が勝ち、日時・写真は編集に値があれば編集、deleteOnSuccess は合わせる。'
        'id・位置・attempts・queuedAt・pressedAt はそのまま', () {
      final create = _create(
        'c',
        values: {'meal_type': 'lunch', 'notes': '鮭', 'calories': 500},
        photos: const [OutboxPhoto.stored('$_uid/ai/estimate.jpg')],
        deleteOnSuccess: const ['$_uid/old-1.jpg'],
      );
      final update = _update(
        'u',
        values: {'notes': '鮭とごはん', 'calories': null},
        recordedAt: _t1,
        deleteOnSuccess: const ['$_uid/old-2.jpg', '$_uid/old-1.jpg'],
      );
      final queue = [_other('x'), create, _other('y')];

      final result = mergeOutboxItem(queue, update);

      expect(result.items, [
        queue[0],
        create.copyWith(
          values: {'meal_type': 'lunch', 'notes': '鮭とごはん', 'calories': null},
          recordedAt: _t1,
          deleteOnSuccess: ['$_uid/old-1.jpg', '$_uid/old-2.jpg'],
        ),
        queue[2],
      ]);
      final merged = result.items[1];
      expect(merged.id, 'c');
      expect(merged.operation, OutboxOperation.create);
      expect(
          merged.photos, const [OutboxPhoto.stored('$_uid/ai/estimate.jpg')]);
      expect(merged.pressedAt, _t0);
      expect(merged.queuedAt, _t0);
      expect(result.itemId, 'c');
      expect(result.mergedIntoExisting, isTrue);
      expect(result.releasedPhotoIds, isEmpty);
      expect(result.releasedUploadPaths, isEmpty);
    });

    test('編集の日時が null（変えない）なら、作成の日時のまま', () {
      final create = _create('c', recordedAt: _t0);

      final result = mergeOutboxItem([create], _update('u'));

      expect(result.items.single.recordedAt, _t0);
    });

    test('送れなかった作成に編集を重ねると、待ちに戻して理由を消す（attempts はそのまま）', () {
      final create = _create(
        'c',
        state: OutboxState.failed,
        attempts: 1,
        lastReason: 'recorded_at_out_of_range',
      );

      final result = mergeOutboxItem([create], _update('u', recordedAt: _t1));

      final merged = result.items.single;
      expect(merged.state, OutboxState.pending);
      expect(merged.lastReason, isNull);
      expect(merged.attempts, 1);
      expect(merged.recordedAt, _t1);
      expect(result.itemId, 'c');
    });

    test('写真を替えると、外れた local の写真のコピーと上げる先を released にする（stored・残した写真は消さない）', () {
      final create = _create('c', photos: const [
        OutboxPhoto.stored('$_uid/ai/estimate.jpg'),
        OutboxPhoto.local('p1'),
        OutboxPhoto.local('p2'),
      ]);
      final update = _update('u', photos: const [
        OutboxPhoto.local('p2'),
        OutboxPhoto.local('p3'),
      ]);

      final result = mergeOutboxItem([create], update);

      expect(result.items.single.photos, const [
        OutboxPhoto.local('p2'),
        OutboxPhoto.local('p3'),
      ]);
      expect(result.releasedPhotoIds, {'p1'});
      expect(result.releasedUploadPaths, {_path('p1')});
      expect(result.items.single.deleteOnSuccess, isEmpty);
    });

    test('編集の写真が null（変えない）なら、作成の写真のまま（何も released にしない）', () {
      final create = _create('c', photos: const [OutboxPhoto.local('p1')]);

      final result = mergeOutboxItem([create], _update('u'));

      expect(result.items.single.photos, const [OutboxPhoto.local('p1')]);
      expect(result.releasedPhotoIds, isEmpty);
      expect(result.releasedUploadPaths, isEmpty);
    });

    test('編集の写真が空なら、作成の写真をすべて外す', () {
      final create = _create('c', photos: const [OutboxPhoto.local('p1')]);

      final result = mergeOutboxItem([create], _update('u', photos: const []));

      expect(result.items.single.photos, isEmpty);
      expect(result.releasedPhotoIds, {'p1'});
      expect(result.releasedUploadPaths, {_path('p1')});
    });

    // 前の回が届いていた（応答の前に時間切れになった）かもしれない作成は、サーバーの行が外した写真のパスを
    // まだ持っているかもしれないので、上げる先は今は消さず、まとめた項目が届いたあとに消す
    for (final (state, attempts, deferred) in [
      (OutboxState.pending, 0, false),
      (OutboxState.pending, 1, true),
      (OutboxState.failed, 1, false),
      (OutboxState.failed, 2, true),
    ]) {
      test(
          '${state.name}・attempts $attempts の作成の写真を外すと、上げる先は'
          '${deferred ? '届いたあとに消す（deleteOnSuccess）' : '今消す（released）'}', () {
        final create = _create(
          'c',
          photos: const [OutboxPhoto.local('p1')],
          state: state,
          attempts: attempts,
        );
        final update = _update('u', photos: const [OutboxPhoto.local('p2')]);

        final result = mergeOutboxItem([create], update);

        final merged = result.items.single;
        expect(merged.photos, const [OutboxPhoto.local('p2')]);
        expect(merged.state, OutboxState.pending);
        expect(result.releasedPhotoIds, {'p1'});
        if (deferred) {
          expect(merged.deleteOnSuccess, [_path('p1')]);
          expect(result.releasedUploadPaths, isEmpty);
        } else {
          expect(merged.deleteOnSuccess, isEmpty);
          expect(result.releasedUploadPaths, {_path('p1')});
        }
      });
    }

    for (final (state, attempts) in [
      (OutboxState.pending, 0),
      (OutboxState.failed, 1),
    ]) {
      test(
          '${state.name}・attempts $attempts の作成（サーバーに届いていない）に削除が来たら、'
          '作成を消して削除も足さない（local の写真はすべて released）', () {
        final create = _create(
          'c',
          photos: const [
            OutboxPhoto.stored('$_uid/ai/estimate.jpg'),
            OutboxPhoto.local('p1'),
            OutboxPhoto.local('p2'),
          ],
          state: state,
          attempts: attempts,
        );
        final queue = [_other('x'), create, _other('y')];
        final delete =
            _delete('d', deleteOnSuccess: [_path('p1'), _path('p2')]);

        final result = mergeOutboxItem(queue, delete);

        expect(result.items, [queue[0], queue[2]]);
        expect(result.itemId, isNull);
        expect(result.mergedIntoExisting, isTrue);
        expect(result.releasedPhotoIds, {'p1', 'p2'});
        expect(result.releasedUploadPaths, {_path('p1'), _path('p2')});
      });
    }

    for (final (state, attempts) in [
      (OutboxState.pending, 1),
      (OutboxState.failed, 2),
    ]) {
      test(
          '${state.name}・attempts $attempts の作成（前の回が届いていたかもしれない）に削除が来たら、'
          '消し合わずに削除に置き換える', () {
        final create = _create(
          'c',
          photos: const [
            OutboxPhoto.stored('$_uid/ai/estimate.jpg'),
            OutboxPhoto.local('p1'),
          ],
          deleteOnSuccess: const ['$_uid/old.jpg'],
          state: state,
          attempts: attempts,
          lastReason: state == OutboxState.failed ? 'rejected' : 'timeout',
        );
        final queue = [_other('x'), create, _other('y')];
        final delete = _delete('d', deleteOnSuccess: const ['$_uid/s9.jpg']);

        final result = mergeOutboxItem(queue, delete);

        // 位置・id・queuedAt・attempts は作成のまま。deleteOnSuccess は 削除の分・作成の分・作成の local の上げる先
        expect(result.items, [
          queue[0],
          _item(
            'c',
            operation: OutboxOperation.delete,
            pressedAt: _t2,
            deleteOnSuccess: [
              '$_uid/s9.jpg',
              '$_uid/old.jpg',
              _path('p1'),
            ],
            attempts: attempts,
          ),
          queue[2],
        ]);
        expect(result.itemId, 'c');
        expect(result.mergedIntoExisting, isTrue);
        expect(result.releasedPhotoIds, {'p1'});
        expect(result.releasedUploadPaths, isEmpty);
      });
    }

    test('同じ記録の作成が来たら、作成の中身を置き換える（ふつうは起きない。id・位置・attempts・queuedAt はそのまま）', () {
      final create = _create(
        'c',
        values: {'meal_type': 'lunch'},
        photos: const [OutboxPhoto.local('p1')],
      );
      final again = _item(
        'c2',
        operation: OutboxOperation.create,
        values: {'meal_type': 'dinner'},
        recordedAt: _t1,
        pressedAt: _t2,
        photos: const [OutboxPhoto.local('p2')],
        queuedAt: _t2,
      );

      final result = mergeOutboxItem([create], again);

      expect(result.items, [
        create.copyWith(
          values: {'meal_type': 'dinner'},
          recordedAt: _t1,
          pressedAt: _t2,
          photos: const [OutboxPhoto.local('p2')],
        ),
      ]);
      expect(result.itemId, 'c');
      expect(result.mergedIntoExisting, isTrue);
      expect(result.releasedPhotoIds, {'p1'});
      expect(result.releasedUploadPaths, {_path('p1')});
    });
  });

  group('前が編集', () {
    test('編集を 1 つにまとめる（values は後が勝つ。日時は後に値があれば後）', () {
      final first = _update(
        'u1',
        kind: RecordKind.weight,
        values: {'weight': 61.0},
        recordedAt: _t0,
        deleteOnSuccess: const ['$_uid/a.jpg'],
      );
      final second = _update(
        'u2',
        kind: RecordKind.weight,
        values: {'weight': 61.5, 'notes': '夜'},
        deleteOnSuccess: const ['$_uid/b.jpg'],
      );
      final queue = [_other('x'), first, _other('y')];

      final result = mergeOutboxItem(queue, second);

      expect(result.items, [
        queue[0],
        first.copyWith(
          values: {'weight': 61.5, 'notes': '夜'},
          deleteOnSuccess: ['$_uid/a.jpg', '$_uid/b.jpg'],
        ),
        queue[2],
      ]);
      expect(result.items[1].recordedAt, _t0);
      expect(result.itemId, 'u1');
      expect(result.mergedIntoExisting, isTrue);
    });

    test('送れなかった編集に編集を重ねると、待ちに戻して理由を消す', () {
      final first = _update(
        'u1',
        state: OutboxState.failed,
        attempts: 1,
        lastReason: 'invalid',
      );

      final result = mergeOutboxItem([first], _update('u2'));

      expect(result.items.single.state, OutboxState.pending);
      expect(result.items.single.lastReason, isNull);
      expect(result.items.single.attempts, 1);
    });

    test('送り直しになった編集の写真を外すと、上げる先は届いたあとに消す', () {
      final first = _update(
        'u1',
        photos: const [OutboxPhoto.local('p1')],
        attempts: 1,
        lastReason: 'timeout',
      );
      final second = _update('u2', photos: const [OutboxPhoto.local('p2')]);

      final result = mergeOutboxItem([first], second);

      expect(result.items.single.photos, const [OutboxPhoto.local('p2')]);
      expect(result.items.single.deleteOnSuccess, [_path('p1')]);
      expect(result.releasedPhotoIds, {'p1'});
      expect(result.releasedUploadPaths, isEmpty);
    });

    test(
        '削除が来たら、削除に置き換える（deleteOnSuccess は 削除の分・編集の分・編集の local の写真の上げる先。'
        'コピーだけ released）', () {
      final update = _update(
        'u',
        values: {'notes': '直した'},
        recordedAt: _t1,
        photos: const [
          OutboxPhoto.stored('$_uid/s1.jpg'),
          OutboxPhoto.local('p1'),
          OutboxPhoto.local('p2'),
        ],
        deleteOnSuccess: const ['$_uid/s0.jpg'],
        state: OutboxState.failed,
        attempts: 1,
        lastReason: 'invalid',
      );
      final delete = _delete('d', deleteOnSuccess: [
        '$_uid/s1.jpg',
        _path('p1'),
      ]);
      final queue = [_other('x'), update, _other('y')];

      final result = mergeOutboxItem(queue, delete);

      expect(result.items, [
        queue[0],
        _item(
          'u',
          operation: OutboxOperation.delete,
          pressedAt: _t2,
          deleteOnSuccess: [
            '$_uid/s1.jpg',
            _path('p1'),
            '$_uid/s0.jpg',
            _path('p2'),
          ],
          attempts: 1,
          queuedAt: _t1,
        ),
        queue[2],
      ]);
      expect(result.itemId, 'u');
      expect(result.mergedIntoExisting, isTrue);
      expect(result.releasedPhotoIds, {'p1', 'p2'});
      expect(result.releasedUploadPaths, isEmpty);
    });

    test('編集のあとに同じ記録の作成が来たら、後ろに足す（ふつうは起きない）', () {
      final update = _update('u');
      final create = _create('c');

      final result = mergeOutboxItem([update], create);

      expect(result.items, [update, create]);
      expect(result.itemId, 'c');
      expect(result.mergedIntoExisting, isFalse);
    });
  });

  group('前が削除', () {
    for (final state in [OutboxState.pending, OutboxState.failed]) {
      test('${state.name} の削除のあとは何もしない（送る対象は前の削除。来た項目の写真のコピーは released）', () {
        final delete = _delete(
          'd',
          deleteOnSuccess: const ['$_uid/s1.jpg'],
          state: state,
          attempts: state == OutboxState.failed ? 1 : 0,
        );
        final queue = [_other('x'), delete];

        for (final incoming in [
          _update('u', photos: const [OutboxPhoto.local('p9')]),
          _delete('d2'),
        ]) {
          final result = mergeOutboxItem(queue, incoming);

          expect(result.items, queue);
          expect(result.itemId, 'd');
          expect(result.mergedIntoExisting, isTrue);
          if (incoming.operation == OutboxOperation.update) {
            expect(result.releasedPhotoIds, {'p9'});
            expect(result.releasedUploadPaths, {_path('p9')});
          } else {
            expect(result.releasedPhotoIds, isEmpty);
            expect(result.releasedUploadPaths, isEmpty);
          }
        }
      });
    }
  });

  group('写真の守り', () {
    test('外れた写真でも、ほかの項目がまだ使うものは released にしない', () {
      final otherRecord = _update(
        'o',
        recordId: 'record-2',
        photos: const [OutboxPhoto.local('p1')],
        state: OutboxState.sending,
        attempts: 1,
      );
      final create = _create('c', photos: const [OutboxPhoto.local('p1')]);

      final result = mergeOutboxItem(
        [otherRecord, create],
        _update('u', photos: const []),
      );

      expect(result.items[1].photos, isEmpty);
      expect(result.releasedPhotoIds, isEmpty);
      expect(result.releasedUploadPaths, isEmpty);
    });

    test('まとめた項目が使う写真の上げる先は、その項目の deleteOnSuccess に入れない', () {
      final create = _create(
        'c',
        photos: const [OutboxPhoto.local('p1')],
        deleteOnSuccess: [_path('p2')],
      );
      final update = _update(
        'u',
        photos: const [OutboxPhoto.local('p1'), OutboxPhoto.local('p2')],
        deleteOnSuccess: [_path('p1'), '$_uid/s0.jpg'],
      );

      final result = mergeOutboxItem([create], update);

      expect(result.items.single.deleteOnSuccess, ['$_uid/s0.jpg']);
      expect(result.releasedPhotoIds, isEmpty);
    });

    test('入力のキューは変えず、結果は変更できない', () {
      final create = _create('c', photos: const [OutboxPhoto.local('p1')]);
      final queue = [create];

      final result = mergeOutboxItem(queue, _delete('d'));

      expect(queue, [create]);
      expect(result.items, isEmpty);
      expect(() => result.items.add(create), throwsUnsupportedError);
      expect(() => result.releasedPhotoIds.add('x'), throwsUnsupportedError);
      expect(() => result.releasedUploadPaths.add('x'), throwsUnsupportedError);
    });
  });
}
