import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';

/// 記録のタブに送信キューを重ねる純関数（outbox_display.dart）のテスト。
/// 日時は UTC で作り、行には端末の時刻（toLocal）で出ることを確かめる（テストを動かす端末の時差によらない）
const _uid = 'user-1';
const _clientId = 'client-1';
const _photoDirectory = '/outbox/user-1/photos';

/// 「記録する」を押した時刻（UTC）
final _pressedAt = DateTime.utc(2026, 12, 5, 22, 30);

OutboxItem _item(
  String id, {
  required String recordId,
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  Map<String, Object?> values = const {},
  DateTime? recordedAt,
  DateTime? pressedAt,
  List<OutboxPhoto>? photos,
  OutboxState state = OutboxState.pending,
  String? lastReason,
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
      pressedAt: pressedAt ?? _pressedAt,
      photos: photos,
      state: state,
      attempts: state == OutboxState.pending ? 0 : 1,
      lastReason: lastReason,
      queuedAt: pressedAt ?? _pressedAt,
    );

OutboxSnapshot _snapshot(
  List<OutboxItem> items, {
  String? photoDirectory = _photoDirectory,
}) =>
    OutboxSnapshot(
      uid: _uid,
      items: items,
      photoDirectory: photoDirectory,
      loaded: true,
    );

/// 届いている体重の行（端末の時刻）
WeightRecord _weightRow(
  String id, {
  double weight = 60.0,
  String? notes,
  String source = 'manual',
}) {
  final at = DateTime(2026, 12, 4, 7, 30);
  return WeightRecord(
    id: id,
    clientId: _clientId,
    weight: weight,
    notes: notes,
    recordedAt: at,
    source: source,
    createdAt: at,
    updatedAt: at,
  );
}

const _weightValues = {'weight': 61.1, 'notes': '朝'};

void main() {
  group('ラベル・理由の文言（文言の表のとおり）', () {
    test('行のラベル', () {
      expect(OutboxRowLabel.pending.text, '送信待ち');
      expect(OutboxRowLabel.pendingUpdate.text, '変更を送信待ち');
      expect(OutboxRowLabel.pendingDelete.text, '削除を送信待ち');
      expect(OutboxRowLabel.failed.text, '送れませんでした');
    });

    test('理由（ダイアログの本文）', () {
      expect(
        outboxFailureReasonText(OutboxFailureReason.recordedAtOutOfRange),
        '日時が記録できる範囲（31日前から今まで）の外です。端末の時計がずれていないか確かめてください。',
      );
      expect(
        outboxFailureReasonText(OutboxFailureReason.notFound),
        '記録が見つかりませんでした。ほかの端末で削除された可能性があります。',
      );
      expect(
        outboxFailureReasonText(OutboxFailureReason.photoMissing),
        '写真が見つかりませんでした。写真を選び直してください。',
      );
      expect(
        outboxFailureReasonText(OutboxFailureReason.photoRejected),
        '写真を保存できませんでした。',
      );
      for (final other in [
        OutboxFailureReason.rejected,
        OutboxFailureReason.invalid,
        'something_new',
        null,
      ]) {
        expect(outboxFailureReasonText(other), 'この内容では送れませんでした。',
            reason: '$other');
      }
    });
  });

  group('体重: 送信待ちの作成の行（leading）', () {
    test('作成の項目から行を作る（id・値・押した時刻・出どころは manual）', () {
      final create = _item('c1', recordId: 'r1', values: _weightValues);
      final overlay =
          weightOutboxOverlay(_snapshot([create]), records: const []);

      expect(overlay.leading, hasLength(1));
      final entry = overlay.leading.single;
      expect(entry.id, 'r1');
      expect(entry.label, OutboxRowLabel.pending);
      expect(entry.item, create);
      expect(entry.canEdit, isTrue);
      expect(entry.isFailed, isFalse);
      expect(entry.localPhotos, isEmpty);
      final record = entry.record;
      expect(record.id, 'r1');
      expect(record.clientId, _clientId);
      expect(record.weight, 61.1);
      expect(record.notes, '朝');
      expect(record.source, 'manual');
      expect(record.recordedAt, _pressedAt.toLocal());
      expect(record.recordedAt.isUtc, isFalse);
      expect(record.createdAt, _pressedAt.toLocal());
      expect(overlay.failedWithoutRow, isEmpty);
    });

    test('日時を選んだ作成は、その日時（端末の時刻）', () {
      final chosen = DateTime.utc(2026, 12, 3, 12);
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('c1',
              recordId: 'r1', values: _weightValues, recordedAt: chosen),
        ]),
        records: const [],
      );
      expect(overlay.leading.single.record.recordedAt, chosen.toLocal());
      expect(overlay.leading.single.record.createdAt, _pressedAt.toLocal());
    });

    test('送信中の作成も「送信待ち」', () {
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('c1',
              recordId: 'r1',
              values: _weightValues,
              state: OutboxState.sending),
        ]),
        records: const [],
      );
      expect(overlay.leading.single.label, OutboxRowLabel.pending);
      expect(overlay.leading.single.canEdit, isTrue);
    });

    test('日時の新しい順に並べる', () {
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('a',
              recordId: 'ra',
              values: _weightValues,
              recordedAt: DateTime.utc(2026, 12, 3, 12)),
          _item('b', recordId: 'rb', values: _weightValues),
          _item('c',
              recordId: 'rc',
              values: _weightValues,
              recordedAt: DateTime.utc(2026, 12, 4, 12)),
        ]),
        records: const [],
      );
      expect([for (final e in overlay.leading) e.id], ['rb', 'rc', 'ra']);
    });

    test('ほかの種類の項目は混ぜない', () {
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('m1',
              recordId: 'm-r1',
              kind: RecordKind.meal,
              values: const {'meal_type': 'lunch'}),
          _item('e1',
              recordId: 'e-r1',
              kind: RecordKind.exercise,
              values: const {'exercise_type': 'walking'},
              state: OutboxState.failed,
              lastReason: OutboxFailureReason.rejected),
        ]),
        records: const [],
      );
      expect(overlay.leading, isEmpty);
      expect(overlay.failedWithoutRow, isEmpty);
    });

    test('送れなかった作成も先頭の行（「送れませんでした」・押すとダイアログ）', () {
      final create = _item('c1',
          recordId: 'r1',
          values: _weightValues,
          state: OutboxState.failed,
          lastReason: OutboxFailureReason.recordedAtOutOfRange);
      final overlay =
          weightOutboxOverlay(_snapshot([create]), records: const []);
      final entry = overlay.leading.single;
      expect(entry.label, OutboxRowLabel.failed);
      expect(entry.isFailed, isTrue);
      expect(entry.canEdit, isFalse);
      expect(entry.item, create);
      expect(overlay.failedWithoutRow, isEmpty);
    });

    test('送信中の作成のあとの編集は、作成の行に重ねる（ラベルは「送信待ち」）', () {
      final edit = _item('u1',
          recordId: 'r1',
          operation: OutboxOperation.update,
          values: const {'notes': '夜'},
          recordedAt: DateTime.utc(2026, 12, 5, 11));
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('c1',
              recordId: 'r1',
              values: _weightValues,
              state: OutboxState.sending),
          edit,
        ]),
        records: const [],
      );
      final entry = overlay.leading.single;
      expect(entry.label, OutboxRowLabel.pending);
      expect(entry.item, edit);
      expect(entry.record.weight, 61.1);
      expect(entry.record.notes, '夜');
      expect(entry.record.recordedAt, DateTime.utc(2026, 12, 5, 11).toLocal());
    });

    test('送信中の作成のあとの削除は「削除を送信待ち」（押せない）', () {
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('c1',
              recordId: 'r1',
              values: _weightValues,
              state: OutboxState.sending),
          _item('d1', recordId: 'r1', operation: OutboxOperation.delete),
        ]),
        records: const [],
      );
      final entry = overlay.leading.single;
      expect(entry.label, OutboxRowLabel.pendingDelete);
      expect(entry.canEdit, isFalse);
      expect(entry.record.weight, 61.1);
    });

    test('値が読めない作成は行にしない（送れなかったなら failedWithoutRow）', () {
      final broken = _item('c1',
          recordId: 'r1',
          values: const {'notes': '体重が無い'},
          state: OutboxState.failed,
          lastReason: OutboxFailureReason.invalid);
      final pending =
          _item('c2', recordId: 'r2', values: const {'weight': 'abc'});
      final overlay =
          weightOutboxOverlay(_snapshot([broken, pending]), records: const []);
      expect(overlay.leading, isEmpty);
      expect(overlay.failedWithoutRow, [broken]);
    });
  });

  group('体重: 届いている行（decorate）', () {
    test('項目が無い行はそのまま（押せるのは直接記録だけ）', () {
      final manual = _weightRow('r1');
      final message = _weightRow('r2', source: 'message');
      final overlay =
          weightOutboxOverlay(_snapshot(const []), records: [manual, message]);

      final manualEntry = overlay.decorate(manual);
      expect(manualEntry.id, 'r1');
      expect(manualEntry.record, same(manual));
      expect(manualEntry.label, isNull);
      expect(manualEntry.item, isNull);
      expect(manualEntry.canEdit, isTrue);
      expect(manualEntry.isFailed, isFalse);

      final messageEntry = overlay.decorate(message);
      expect(messageEntry.label, isNull);
      expect(messageEntry.canEdit, isFalse);
    });

    test('届いた行と同じ id の作成は先頭に出さず、届いた行に重ねる（「送信待ち」）', () {
      final row = _weightRow('r1', weight: 60);
      final create = _item('c1',
          recordId: 'r1', values: const {'weight': 61.1, 'notes': null});
      final overlay = weightOutboxOverlay(_snapshot([create]), records: [row]);

      expect(overlay.leading, isEmpty);
      final entry = overlay.decorate(row);
      expect(entry.label, OutboxRowLabel.pending);
      expect(entry.canEdit, isTrue);
      expect(entry.item, create);
      expect(entry.record.weight, 61.1);
      // 作成の日時が「今」（null）なら、届いた行の日時のまま
      expect(entry.record.recordedAt, row.recordedAt);
    });

    test('編集の値と日時を重ねる（空にした列も）。ほかの欄は届いた行のまま', () {
      final row = _weightRow('r1', weight: 60, notes: '前');
      final edit = _item('u1',
          recordId: 'r1',
          operation: OutboxOperation.update,
          values: const {'weight': 62.5, 'notes': null},
          recordedAt: DateTime.utc(2026, 12, 3, 23));
      final overlay = weightOutboxOverlay(_snapshot([edit]), records: [row]);

      final entry = overlay.decorate(row);
      expect(entry.label, OutboxRowLabel.pendingUpdate);
      expect(entry.canEdit, isTrue);
      expect(entry.item, edit);
      expect(entry.record.weight, 62.5);
      expect(entry.record.notes, isNull);
      expect(entry.record.recordedAt, DateTime.utc(2026, 12, 3, 23).toLocal());
      expect(entry.record.id, 'r1');
      expect(entry.record.source, 'manual');
      expect(entry.record.createdAt, row.createdAt);
    });

    test('日時を変えない編集は、届いた行の日時のまま', () {
      final row = _weightRow('r1');
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('u1',
              recordId: 'r1',
              operation: OutboxOperation.update,
              values: const {'notes': '直した'}),
        ]),
        records: [row],
      );
      final record = overlay.decorate(row).record;
      expect(record.recordedAt, row.recordedAt);
      expect(record.weight, row.weight);
      expect(record.notes, '直した');
    });

    test('削除は「削除を送信待ち」で押せない（値は変えない）', () {
      final row = _weightRow('r1', weight: 60);
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('d1', recordId: 'r1', operation: OutboxOperation.delete),
        ]),
        records: [row],
      );
      final entry = overlay.decorate(row);
      expect(entry.label, OutboxRowLabel.pendingDelete);
      expect(entry.canEdit, isFalse);
      expect(entry.isFailed, isFalse);
      expect(entry.record.weight, 60);
    });

    test('送信中の編集のあとの削除は「削除を送信待ち」', () {
      final row = _weightRow('r1');
      final overlay = weightOutboxOverlay(
        _snapshot([
          _item('u1',
              recordId: 'r1',
              operation: OutboxOperation.update,
              values: const {'weight': 61.0},
              state: OutboxState.sending),
          _item('d1', recordId: 'r1', operation: OutboxOperation.delete),
        ]),
        records: [row],
      );
      final entry = overlay.decorate(row);
      expect(entry.label, OutboxRowLabel.pendingDelete);
      expect(entry.canEdit, isFalse);
      expect(entry.item?.id, 'd1');
    });

    test('送れなかった編集・削除は「送れませんでした」（押すとダイアログ。項目はその送れなかった項目）', () {
      final edited = _weightRow('r1');
      final deleted = _weightRow('r2');
      final failedEdit = _item('u1',
          recordId: 'r1',
          operation: OutboxOperation.update,
          values: const {'weight': 61.0},
          state: OutboxState.failed,
          lastReason: OutboxFailureReason.rejected);
      final failedDelete = _item('d2',
          recordId: 'r2',
          operation: OutboxOperation.delete,
          state: OutboxState.failed,
          lastReason: OutboxFailureReason.rejected);
      final overlay = weightOutboxOverlay(
        _snapshot([failedEdit, failedDelete]),
        records: [edited, deleted],
      );

      final editEntry = overlay.decorate(edited);
      expect(editEntry.label, OutboxRowLabel.failed);
      expect(editEntry.isFailed, isTrue);
      expect(editEntry.canEdit, isFalse);
      expect(editEntry.item, failedEdit);
      // 「直して送る」で開くシートには、送れなかった値を重ねた行を出す
      expect(editEntry.record.weight, 61.0);

      final deleteEntry = overlay.decorate(deleted);
      expect(deleteEntry.label, OutboxRowLabel.failed);
      expect(deleteEntry.item, failedDelete);
      expect(overlay.failedWithoutRow, isEmpty);
    });

    test('一覧に行が無い送れなかった編集・削除は failedWithoutRow（待ちの編集は出さない）', () {
      final notFound = _item('u1',
          recordId: 'gone',
          operation: OutboxOperation.update,
          values: const {'notes': 'x'},
          state: OutboxState.failed,
          lastReason: OutboxFailureReason.notFound);
      final waitingEdit = _item('u2',
          recordId: 'outside',
          operation: OutboxOperation.update,
          values: const {'notes': 'y'});
      final failedDelete = _item('d1',
          recordId: 'gone-2',
          operation: OutboxOperation.delete,
          state: OutboxState.failed,
          lastReason: OutboxFailureReason.rejected);
      final shown = _weightRow('r1');
      final overlay = weightOutboxOverlay(
        _snapshot([notFound, waitingEdit, failedDelete]),
        records: [shown],
      );
      expect(overlay.leading, isEmpty);
      expect(overlay.failedWithoutRow, [notFound, failedDelete]);
      expect(overlay.decorate(shown).label, isNull);
    });
  });

  group('食事', () {
    const estimate = {
      'meal_type': 'dinner',
      'notes': '鮭の定食',
      'calories': 640.0,
      'protein_g': 38,
      'fat_g': 18.5,
      'carbs_g': 82.0,
      'ai_foods': [
        {
          'name': '鮭',
          'calories': 200,
          'protein_g': 20,
          'fat_g': 10,
          'carbs_g': 0,
        },
      ],
      'estimated_by_ai': true,
      'ai_source': 'photo',
    };

    MealRecord mealRow(String id, {List<String>? images, String? notes}) {
      final at = DateTime(2026, 12, 4, 12);
      return MealRecord(
        id: id,
        clientId: _clientId,
        mealType: 'lunch',
        notes: notes,
        images: images,
        calories: 500,
        estimatedByAi: true,
        recordedAt: at,
        source: 'manual',
        createdAt: at,
        updatedAt: at,
      );
    }

    test('作成: 値・推定の列と、写真の上げる先の並び・端末のコピー', () {
      final overlay = mealOutboxOverlay(
        _snapshot([
          _item('c1',
              recordId: 'r1',
              kind: RecordKind.meal,
              values: estimate,
              photos: const [
                OutboxPhoto.stored('user-1/ai/a.jpg'),
                OutboxPhoto.local('p1'),
              ]),
        ]),
        records: const [],
      );
      final entry = overlay.leading.single;
      final record = entry.record;
      expect(entry.label, OutboxRowLabel.pending);
      expect(record.mealType, 'dinner');
      expect(record.notes, '鮭の定食');
      expect(record.calories, 640.0);
      expect(record.proteinG, 38.0);
      expect(record.fatG, 18.5);
      expect(record.carbsG, 82.0);
      expect(record.estimatedByAi, isTrue);
      expect(record.aiSource, 'photo');
      expect(record.aiFoods, hasLength(1));
      expect(record.aiFoods!.single.name, '鮭');
      expect(record.aiFoods!.single.calories, 200.0);
      expect(record.source, 'manual');
      expect(record.images, ['user-1/ai/a.jpg', 'user-1/p1.jpg']);
      expect(entry.localPhotos.keys, ['user-1/p1.jpg']);
      expect(
          entry.localPhotos['user-1/p1.jpg']!.path, '$_photoDirectory/p1.jpg');
    });

    test('作成で写真なし（null）は images も null・端末のコピーなし', () {
      final overlay = mealOutboxOverlay(
        _snapshot([
          _item('c1',
              recordId: 'r1',
              kind: RecordKind.meal,
              values: const {'meal_type': 'snack'}),
        ]),
        records: const [],
      );
      final entry = overlay.leading.single;
      expect(entry.record.images, isNull);
      expect(entry.record.estimatedByAi, isFalse);
      expect(entry.localPhotos, isEmpty);
    });

    test('写真のフォルダが分からないときは、上げる先だけ出し、端末のコピーは入れない', () {
      final overlay = mealOutboxOverlay(
        _snapshot(
          [
            _item('c1',
                recordId: 'r1',
                kind: RecordKind.meal,
                values: const {'meal_type': 'lunch'},
                photos: const [OutboxPhoto.local('p1')]),
          ],
          photoDirectory: null,
        ),
        records: const [],
      );
      final entry = overlay.leading.single;
      expect(entry.record.images, ['user-1/p1.jpg']);
      expect(entry.localPhotos, isEmpty);
    });

    test('編集: 写真を変えない（null）なら届いた行の写真のまま', () {
      final row = mealRow('r1', images: const ['user-1/old.jpg']);
      final overlay = mealOutboxOverlay(
        _snapshot([
          _item('u1',
              recordId: 'r1',
              kind: RecordKind.meal,
              operation: OutboxOperation.update,
              values: const {'notes': '直した'}),
        ]),
        records: [row],
      );
      final entry = overlay.decorate(row);
      expect(entry.label, OutboxRowLabel.pendingUpdate);
      expect(entry.record.images, ['user-1/old.jpg']);
      expect(entry.record.notes, '直した');
      expect(entry.record.calories, 500);
      expect(entry.localPhotos, isEmpty);
    });

    test('編集: 写真をすべて外した（空）なら images は null', () {
      final row = mealRow('r1', images: const ['user-1/old.jpg']);
      final overlay = mealOutboxOverlay(
        _snapshot([
          _item('u1',
              recordId: 'r1',
              kind: RecordKind.meal,
              operation: OutboxOperation.update,
              photos: const []),
        ]),
        records: [row],
      );
      expect(overlay.decorate(row).record.images, isNull);
    });

    test('編集: 写真を足したら、上げる先の並びと端末のコピー（推定の列を空にした編集も重ねる）', () {
      final row = mealRow('r1', images: const ['user-1/old.jpg']);
      final overlay = mealOutboxOverlay(
        _snapshot([
          _item('u1',
              recordId: 'r1',
              kind: RecordKind.meal,
              operation: OutboxOperation.update,
              values: const {
                'calories': null,
                'ai_foods': null,
                'estimated_by_ai': false,
                'ai_source': null,
              },
              photos: const [
                OutboxPhoto.stored('user-1/old.jpg'),
                OutboxPhoto.local('p2'),
              ]),
        ]),
        records: [row],
      );
      final entry = overlay.decorate(row);
      expect(entry.record.images, ['user-1/old.jpg', 'user-1/p2.jpg']);
      expect(entry.localPhotos.keys, ['user-1/p2.jpg']);
      expect(entry.record.calories, isNull);
      expect(entry.record.aiFoods, isNull);
      expect(entry.record.estimatedByAi, isFalse);
      expect(entry.record.aiSource, isNull);
    });
  });

  group('運動', () {
    test('作成: 種目・メモ・時間・カロリー', () {
      final overlay = exerciseOutboxOverlay(
        _snapshot([
          _item('c1', recordId: 'r1', kind: RecordKind.exercise, values: const {
            'exercise_type': 'running',
            'memo': '朝ラン',
            'duration': 30,
            'calories': 200.0,
          }),
        ]),
        records: const [],
      );
      final record = overlay.leading.single.record;
      expect(record.id, 'r1');
      expect(record.exerciseType, 'running');
      expect(record.memo, '朝ラン');
      expect(record.duration, 30);
      expect(record.calories, 200.0);
      expect(record.images, isNull);
      expect(record.source, 'manual');
      expect(record.recordedAt, _pressedAt.toLocal());
    });

    test('編集: 空にした列を重ね、元のメッセージ（sourceMessage）は残す', () {
      const sourceMessage = ExerciseRecordSourceMessage(tags: ['#運動']);
      final at = DateTime(2026, 12, 4, 18);
      final row = ExerciseRecord(
        id: 'r1',
        clientId: _clientId,
        exerciseType: 'walking',
        memo: '前',
        duration: 30,
        distance: 2.5,
        recordedAt: at,
        source: 'manual',
        createdAt: at,
        updatedAt: at,
        sourceMessage: sourceMessage,
      );
      final overlay = exerciseOutboxOverlay(
        _snapshot([
          _item('u1',
              recordId: 'r1',
              kind: RecordKind.exercise,
              operation: OutboxOperation.update,
              values: const {'memo': '直した', 'duration': null}),
        ]),
        records: [row],
      );
      final entry = overlay.decorate(row);
      expect(entry.label, OutboxRowLabel.pendingUpdate);
      expect(entry.record.memo, '直した');
      expect(entry.record.duration, isNull);
      expect(entry.record.distance, 2.5);
      expect(entry.record.exerciseType, 'walking');
      expect(entry.record.sourceMessage, same(sourceMessage));
      expect(entry.localPhotos, isEmpty);
    });
  });
}
