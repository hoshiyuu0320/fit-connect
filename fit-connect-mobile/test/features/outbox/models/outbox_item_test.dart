import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

const _uid = '11111111-1111-4111-8111-111111111111';
const _clientId = '22222222-2222-4222-8222-222222222222';

/// 食事の作成（すべての欄に値。写真は stored と local、推定の列は入れ子の List・Map）
OutboxItem _mealCreate() => OutboxItem(
      id: 'item-1',
      uid: _uid,
      clientId: _clientId,
      kind: RecordKind.meal,
      operation: OutboxOperation.create,
      recordId: 'record-1',
      values: {
        'meal_type': 'lunch',
        'notes': '鮭とごはん',
        'calories': 520.0,
        'protein_g': 30.5,
        'fat_g': 12.0,
        'carbs_g': 70.0,
        'ai_foods': [
          {
            'name': '鮭',
            'calories': 200.0,
            'protein_g': 22.0,
            'fat_g': 10.0,
            'carbs_g': 0.0,
          },
          {
            'name': 'ごはん',
            'calories': 320.0,
            'protein_g': 8.5,
            'fat_g': 2.0,
            'carbs_g': 70.0,
          },
        ],
        'estimated_by_ai': true,
        'ai_source': 'photo',
      },
      recordedAt: DateTime.utc(2026, 12, 5, 3, 30),
      pressedAt: DateTime.utc(2026, 12, 5, 3, 31, 12, 345, 678),
      photos: const [
        OutboxPhoto.stored('$_uid/ai/estimate.jpg'),
        OutboxPhoto.local('aaaaaaaa-0000-4000-8000-000000000001'),
      ],
      deleteOnSuccess: const ['$_uid/old.jpg'],
      state: OutboxState.failed,
      attempts: 3,
      lastReason: 'rejected',
      queuedAt: DateTime.utc(2026, 12, 5, 3, 31, 13),
    );

/// 体重の編集（日時・写真は変えない）
OutboxItem _weightUpdate() => OutboxItem(
      id: 'item-2',
      uid: _uid,
      clientId: _clientId,
      kind: RecordKind.weight,
      operation: OutboxOperation.update,
      recordId: 'record-2',
      values: {'weight': 61.1, 'notes': null},
      pressedAt: DateTime.utc(2026, 12, 5, 22),
      queuedAt: DateTime.utc(2026, 12, 5, 22),
    );

/// JSON の文字列にしてから読み戻す（ファイルに書いて読むのと同じ）
OutboxItem _roundTrip(OutboxItem item) =>
    OutboxItem.fromJson(jsonDecode(jsonEncode(item.toJson())));

void main() {
  group('OutboxPhoto', () {
    test('上げる先: stored はそのパス、local は <uid>/<photoId>.jpg', () {
      expect(
        const OutboxPhoto.stored('$_uid/ai/estimate.jpg').uploadPathFor(_uid),
        '$_uid/ai/estimate.jpg',
      );
      expect(
        const OutboxPhoto.local('photo-1').uploadPathFor(_uid),
        '$_uid/photo-1.jpg',
      );
      expect(const OutboxLocalPhoto('photo-1').fileName, 'photo-1.jpg');
    });

    test('== と hashCode は種類と値で決まる', () {
      expect(const OutboxPhoto.stored('a/b.jpg'),
          OutboxPhoto.stored(['a', 'b.jpg'].join('/')));
      expect(
        const OutboxPhoto.stored('a/b.jpg').hashCode,
        OutboxPhoto.stored(['a', 'b.jpg'].join('/')).hashCode,
      );
      expect(
          const OutboxPhoto.local('p1'), OutboxPhoto.local(['p', '1'].join()));
      expect(const OutboxPhoto.local('p1').hashCode,
          OutboxPhoto.local(['p', '1'].join()).hashCode);
      expect(
          const OutboxPhoto.local('p1'), isNot(const OutboxPhoto.stored('p1')));
      expect(
          const OutboxPhoto.local('p1'), isNot(const OutboxPhoto.local('p2')));
    });

    test('JSON の往復（stored・local）', () {
      const stored = OutboxPhoto.stored('$_uid/x.jpg');
      const local = OutboxPhoto.local('aaaaaaaa-0000-4000-8000-000000000001');

      expect(stored.toJson(), {'type': 'stored', 'path': '$_uid/x.jpg'});
      expect(local.toJson(), {
        'type': 'local',
        'photo_id': 'aaaaaaaa-0000-4000-8000-000000000001',
      });
      expect(OutboxPhoto.fromJson(jsonDecode(jsonEncode(stored.toJson()))),
          stored);
      expect(
          OutboxPhoto.fromJson(jsonDecode(jsonEncode(local.toJson()))), local);
    });

    for (final (label, json) in <(String, Object?)>[
      ('オブジェクトでない', 'local'),
      ('知らない種類', {'type': 'cloud', 'path': 'a.jpg'}),
      ('種類が無い', {'path': 'a.jpg'}),
      ('stored のパスが無い', {'type': 'stored'}),
      ('stored のパスが空', {'type': 'stored', 'path': ''}),
      ('local の photoId が無い', {'type': 'local'}),
      ('local の photoId にパスの区切り', {'type': 'local', 'photo_id': '../x'}),
      ('local の photoId に .', {'type': 'local', 'photo_id': 'a.b'}),
      ('local の photoId が空', {'type': 'local', 'photo_id': ''}),
    ]) {
      test('読めない写真（$label）は FormatException', () {
        expect(() => OutboxPhoto.fromJson(json), throwsFormatException);
      });
    }

    test('photoId の形（英数字・-・_ だけ）とファイル名からの読み取り', () {
      expect(
        OutboxLocalPhoto.isValidPhotoId('aaaaaaaa-0000-4000-8000-000000000001'),
        isTrue,
      );
      expect(OutboxLocalPhoto.isValidPhotoId('a_b-C9'), isTrue);
      for (final invalid in ['', '.', '..', 'a/b', r'a\b', 'a.jpg', 'ａ']) {
        expect(OutboxLocalPhoto.isValidPhotoId(invalid), isFalse,
            reason: invalid);
      }

      expect(OutboxLocalPhoto.photoIdOfFileName('p-1.jpg'), 'p-1');
      expect(OutboxLocalPhoto.photoIdOfFileName('p-1.png'), isNull);
      expect(OutboxLocalPhoto.photoIdOfFileName('p-1.jpg.tmp'), isNull);
      expect(OutboxLocalPhoto.photoIdOfFileName('.jpg'), isNull);
      expect(OutboxLocalPhoto.photoIdOfFileName('a.b.jpg'), isNull);
    });
  });

  group('OutboxPhotoInput', () {
    test('stored はパス、file はファイルを持つ（同じパスなら等しい）', () {
      const stored = OutboxPhotoInput.stored('$_uid/old.jpg');
      final file = OutboxPhotoInput.file(File('/tmp/picked.jpg'));

      expect(stored, isA<OutboxStoredPhotoInput>());
      expect((stored as OutboxStoredPhotoInput).path, '$_uid/old.jpg');
      expect(file, isA<OutboxFilePhotoInput>());
      expect((file as OutboxFilePhotoInput).file.path, '/tmp/picked.jpg');

      expect(file, OutboxPhotoInput.file(File('/tmp/picked.jpg')));
      expect(file.hashCode,
          OutboxPhotoInput.file(File('/tmp/picked.jpg')).hashCode);
      expect(file, isNot(OutboxPhotoInput.file(File('/tmp/other.jpg'))));
      expect(stored, const OutboxPhotoInput.stored('$_uid/old.jpg'));
      expect(stored, isNot(OutboxPhotoInput.file(File('$_uid/old.jpg'))));
    });
  });

  group('OutboxItem の JSON', () {
    test('すべての欄が往復する（stored と local の写真・推定の列の入れ子）', () {
      final item = _mealCreate();
      final decoded = _roundTrip(item);

      expect(decoded, item);
      expect(decoded.id, 'item-1');
      expect(decoded.uid, _uid);
      expect(decoded.clientId, _clientId);
      expect(decoded.kind, RecordKind.meal);
      expect(decoded.operation, OutboxOperation.create);
      expect(decoded.recordId, 'record-1');
      expect(decoded.values, item.values);
      expect(decoded.values['ai_foods'], [
        {
          'name': '鮭',
          'calories': 200.0,
          'protein_g': 22.0,
          'fat_g': 10.0,
          'carbs_g': 0.0,
        },
        {
          'name': 'ごはん',
          'calories': 320.0,
          'protein_g': 8.5,
          'fat_g': 2.0,
          'carbs_g': 70.0,
        },
      ]);
      expect(decoded.recordedAt, DateTime.utc(2026, 12, 5, 3, 30));
      expect(decoded.pressedAt, DateTime.utc(2026, 12, 5, 3, 31, 12, 345, 678));
      expect(decoded.photos, const [
        OutboxPhoto.stored('$_uid/ai/estimate.jpg'),
        OutboxPhoto.local('aaaaaaaa-0000-4000-8000-000000000001'),
      ]);
      expect(decoded.deleteOnSuccess, ['$_uid/old.jpg']);
      expect(decoded.state, OutboxState.failed);
      expect(decoded.attempts, 3);
      expect(decoded.lastReason, 'rejected');
      expect(decoded.queuedAt, DateTime.utc(2026, 12, 5, 3, 31, 13));
    });

    test('書く形: キーは snake_case、日時は UTC の ISO 8601（末尾 Z）、列挙は名前', () {
      final json = _mealCreate().toJson();

      expect(json.keys, [
        'id',
        'uid',
        'client_id',
        'kind',
        'operation',
        'record_id',
        'values',
        'recorded_at',
        'pressed_at',
        'photos',
        'delete_on_success',
        'state',
        'attempts',
        'last_reason',
        'queued_at',
      ]);
      expect(json['kind'], 'meal');
      expect(json['operation'], 'create');
      expect(json['state'], 'failed');
      expect(json['recorded_at'], '2026-12-05T03:30:00.000Z');
      expect(json['pressed_at'], '2026-12-05T03:31:12.345678Z');
      expect(json['queued_at'], '2026-12-05T03:31:13.000Z');
      expect(json['photos'], [
        {'type': 'stored', 'path': '$_uid/ai/estimate.jpg'},
        {'type': 'local', 'photo_id': 'aaaaaaaa-0000-4000-8000-000000000001'},
      ]);
    });

    test('端末の時刻で渡した日時は UTC にして持ち、末尾 Z で書く', () {
      final local = DateTime(2026, 12, 5, 7, 30);
      final item = OutboxItem(
        id: 'item-3',
        uid: _uid,
        clientId: _clientId,
        kind: RecordKind.weight,
        operation: OutboxOperation.create,
        recordId: 'record-3',
        values: {'weight': 61.1},
        recordedAt: local,
        pressedAt: local,
        queuedAt: local,
      );

      for (final dateTime in [
        item.recordedAt!,
        item.pressedAt,
        item.queuedAt
      ]) {
        expect(dateTime.isUtc, isTrue);
        expect(dateTime.isAtSameMomentAs(local), isTrue);
      }
      final json = item.toJson();
      for (final key in ['recorded_at', 'pressed_at', 'queued_at']) {
        expect(json[key], local.toUtc().toIso8601String());
        expect(json[key] as String, endsWith('Z'));
      }
      expect(_roundTrip(item), item);
    });

    test('写真の null（変えない）と空（すべて外す）は往復しても分かれる', () {
      final unchanged = _weightUpdate().copyWith(kind: RecordKind.meal);
      final removeAll = unchanged.copyWith(photos: const <OutboxPhoto>[]);

      expect(unchanged.toJson()['photos'], isNull);
      expect(removeAll.toJson()['photos'], isEmpty);
      expect(_roundTrip(unchanged).photos, isNull);
      expect(_roundTrip(removeAll).photos, isNotNull);
      expect(_roundTrip(removeAll).photos, isEmpty);
      expect(_roundTrip(unchanged), isNot(_roundTrip(removeAll)));
    });

    test('編集の日時 null（変えない）・値の null（列を空にする）・数の型が往復する', () {
      final decoded = _roundTrip(_weightUpdate());

      expect(decoded.recordedAt, isNull);
      expect(decoded.values, {'weight': 61.1, 'notes': null});
      expect(decoded.values.containsKey('notes'), isTrue);

      final exercise = OutboxItem(
        id: 'item-4',
        uid: _uid,
        clientId: _clientId,
        kind: RecordKind.exercise,
        operation: OutboxOperation.create,
        recordId: 'record-4',
        values: {
          'exercise_type': 'cardio',
          'memo': 'ラン',
          'duration': 30,
          'calories': 200.0,
        },
        pressedAt: DateTime.utc(2026, 12, 5),
        queuedAt: DateTime.utc(2026, 12, 5),
      );
      final exerciseDecoded = _roundTrip(exercise);
      expect(exerciseDecoded.values['duration'], isA<int>());
      expect(exerciseDecoded.values['calories'], isA<double>());
      expect(exerciseDecoded, exercise);
    });

    test('削除（値は空）が往復する', () {
      final delete = OutboxItem(
        id: 'item-5',
        uid: _uid,
        clientId: _clientId,
        kind: RecordKind.meal,
        operation: OutboxOperation.delete,
        recordId: 'record-5',
        pressedAt: DateTime.utc(2026, 12, 5),
        deleteOnSuccess: const ['$_uid/a.jpg', '$_uid/b.jpg'],
        queuedAt: DateTime.utc(2026, 12, 5),
      );
      final decoded = _roundTrip(delete);

      expect(decoded, delete);
      expect(decoded.values, isEmpty);
      expect(decoded.state, OutboxState.pending);
      expect(decoded.attempts, 0);
      expect(decoded.lastReason, isNull);
      expect(decoded.deleteOnSuccess, ['$_uid/a.jpg', '$_uid/b.jpg']);
    });

    test('無くてもよい欄が無ければ既定（日時・写真・理由は null、回数は 0、消すパスは空）', () {
      final json = _mealCreate().toJson()
        ..remove('recorded_at')
        ..remove('photos')
        ..remove('last_reason')
        ..remove('attempts')
        ..remove('delete_on_success');
      final item = OutboxItem.fromJson(json);

      expect(item.recordedAt, isNull);
      expect(item.photos, isNull);
      expect(item.lastReason, isNull);
      expect(item.attempts, 0);
      expect(item.deleteOnSuccess, isEmpty);
    });

    for (final key in [
      'id',
      'uid',
      'client_id',
      'kind',
      'operation',
      'record_id',
      'values',
      'pressed_at',
      'state',
      'queued_at',
    ]) {
      test('必須の欄 $key が無ければ FormatException', () {
        final json = _mealCreate().toJson()..remove(key);
        expect(() => OutboxItem.fromJson(json), throwsFormatException);
      });
    }

    for (final (key, value) in <(String, Object?)>[
      ('kind', 'sleep'),
      ('kind', 0),
      ('operation', 'upsert'),
      ('state', 'delivered'),
      ('id', ''),
      ('uid', 42),
      ('record_id', null),
      ('values', ['weight']),
      ('values', {'weight': double.infinity}),
      ('recorded_at', 1733369400),
      ('recorded_at', 'きのう'),
      ('pressed_at', 'not-a-date'),
      ('queued_at', null),
      ('photos', {'type': 'local', 'photo_id': 'p1'}),
      (
        'photos',
        [
          {'type': 'cloud', 'path': 'a.jpg'},
        ]
      ),
      ('attempts', -1),
      ('attempts', '3'),
      ('attempts', 1.5),
      ('delete_on_success', 'a.jpg'),
      ('delete_on_success', [1]),
      ('delete_on_success', ['']),
      ('last_reason', false),
    ]) {
      test('$key が $value なら FormatException', () {
        final json = _mealCreate().toJson()..[key] = value;
        expect(() => OutboxItem.fromJson(json), throwsFormatException);
      });
    }

    test('オブジェクトでなければ FormatException', () {
      for (final json in [null, 'item', 1, <Object?>[]]) {
        expect(() => OutboxItem.fromJson(json), throwsFormatException,
            reason: '$json');
      }
    });

    test('values のキーが文字列でなければ FormatException', () {
      final json = _mealCreate().toJson()..['values'] = {1: 'a'};
      expect(() => OutboxItem.fromJson(json), throwsFormatException);
    });
  });

  group('OutboxItem の値', () {
    test('values（入れ子も）・photos・deleteOnSuccess は変更できない', () {
      final item = _mealCreate();
      final foods = item.values['ai_foods'] as List;

      expect(() => item.values['notes'] = 'x', throwsUnsupportedError);
      expect(() => foods.add({'name': 'x'}), throwsUnsupportedError);
      expect(() => (foods.first as Map)['name'] = 'x', throwsUnsupportedError);
      expect(() => item.photos!.add(const OutboxPhoto.local('p9')),
          throwsUnsupportedError);
      expect(() => item.deleteOnSuccess.add('x'), throwsUnsupportedError);
    });

    test('渡した Map・List をあとで変えても、項目は変わらない（複製を持つ）', () {
      final food = <String, Object?>{'name': '鮭', 'calories': 200.0};
      final values = <String, Object?>{
        'meal_type': 'lunch',
        'ai_foods': [food],
      };
      final photos = <OutboxPhoto>[const OutboxPhoto.local('p1')];
      final deleteOnSuccess = ['$_uid/old.jpg'];
      final item = OutboxItem(
        id: 'item-6',
        uid: _uid,
        clientId: _clientId,
        kind: RecordKind.meal,
        operation: OutboxOperation.create,
        recordId: 'record-6',
        values: values,
        pressedAt: DateTime.utc(2026, 12, 5),
        photos: photos,
        deleteOnSuccess: deleteOnSuccess,
        queuedAt: DateTime.utc(2026, 12, 5),
      );

      values['meal_type'] = 'dinner';
      food['name'] = 'さば';
      photos.add(const OutboxPhoto.local('p2'));
      deleteOnSuccess.clear();

      expect(item.values['meal_type'], 'lunch');
      expect((item.values['ai_foods'] as List).single, {
        'name': '鮭',
        'calories': 200.0,
      });
      expect(item.photos, const [OutboxPhoto.local('p1')]);
      expect(item.deleteOnSuccess, ['$_uid/old.jpg']);
    });

    for (final (label, values) in <(String, Map<String, Object?>)>[
      ('DateTime', {'recorded_at': DateTime.utc(2026, 12, 5)}),
      ('NaN', {'weight': double.nan}),
      ('無限大', {'weight': double.infinity}),
      (
        '入れ子の DateTime',
        {
          'ai_foods': [
            {'at': DateTime.utc(2026, 12, 5)},
          ],
        }
      ),
      (
        '文字列でないキー',
        {
          'ai_foods': [
            {1: 'a'},
          ],
        }
      ),
      ('ほかのオブジェクト', {'photo': File('a.jpg')}),
    ]) {
      test('JSON にできない値（$label）は ArgumentError', () {
        expect(
          () => _weightUpdate().copyWith(values: values),
          throwsArgumentError,
        );
      });
    }

    test('送り始めた回数が負なら ArgumentError', () {
      expect(() => _weightUpdate().copyWith(attempts: -1), throwsArgumentError);
    });
  });

  group('OutboxItem.copyWith', () {
    test('何も渡さなければ同じ値の別の項目', () {
      final item = _mealCreate();
      final copy = item.copyWith();

      expect(copy, item);
      expect(identical(copy, item), isFalse);
    });

    test('渡した欄だけ替わる', () {
      final item = _mealCreate();
      final copy = item.copyWith(
        state: OutboxState.sending,
        attempts: 4,
        values: {'meal_type': 'dinner'},
        deleteOnSuccess: const [],
      );

      expect(copy.state, OutboxState.sending);
      expect(copy.attempts, 4);
      expect(copy.values, {'meal_type': 'dinner'});
      expect(copy.deleteOnSuccess, isEmpty);
      expect(copy.id, item.id);
      expect(copy.recordedAt, item.recordedAt);
      expect(copy.photos, item.photos);
      expect(copy.lastReason, item.lastReason);
      expect(copy.queuedAt, item.queuedAt);
      expect(copy.pressedAt, item.pressedAt);
    });

    test('日時・写真・理由は、渡さなければそのまま、null を渡すと空になる', () {
      final item = _mealCreate();

      final kept = item.copyWith(state: OutboxState.pending);
      expect(kept.recordedAt, item.recordedAt);
      expect(kept.photos, item.photos);
      expect(kept.lastReason, 'rejected');

      final cleared =
          item.copyWith(recordedAt: null, photos: null, lastReason: null);
      expect(cleared.recordedAt, isNull);
      expect(cleared.photos, isNull);
      expect(cleared.lastReason, isNull);

      final replaced = item.copyWith(
        recordedAt: DateTime.utc(2026, 12, 4),
        photos: const [OutboxPhoto.local('p2')],
        lastReason: 'network',
      );
      expect(replaced.recordedAt, DateTime.utc(2026, 12, 4));
      expect(replaced.photos, const [OutboxPhoto.local('p2')]);
      expect(replaced.lastReason, 'network');
    });
  });

  group('OutboxItem の == と hashCode', () {
    test('別々に作った同じ値の項目は等しい（Map のキーの並びによらない）', () {
      final a =
          _weightUpdate().copyWith(values: {'weight': 61.1, 'notes': 'a'});
      final b =
          _weightUpdate().copyWith(values: {'notes': 'a', 'weight': 61.1});

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(_mealCreate(), _mealCreate());
      expect(_mealCreate().hashCode, _mealCreate().hashCode);
    });

    test('入れ子の値・写真・状態が違えば等しくない', () {
      final item = _mealCreate();
      final foods = (item.values['ai_foods'] as List)
          .map((food) => Map<String, Object?>.of(food as Map<String, Object?>))
          .toList();
      foods.first['calories'] = 201.0;

      expect(item.copyWith(values: {...item.values, 'ai_foods': foods}),
          isNot(item));
      expect(
          item.copyWith(photos: const [OutboxPhoto.local('p9')]), isNot(item));
      expect(item.copyWith(state: OutboxState.pending), isNot(item));
      expect(item.copyWith(deleteOnSuccess: const []), isNot(item));
    });

    test('toString に列の値（記録の内容）を出さない', () {
      final text = _mealCreate().toString();

      expect(text, contains('item-1'));
      expect(text, isNot(contains('鮭')));
    });
  });
}
