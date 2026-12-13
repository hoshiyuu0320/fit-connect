import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/record_reminders/domain/queued_record_kinds.dart';
import 'package:fit_connect_mobile/features/record_reminders/models/reminder_kind.dart';

/// 送信待ちの記録から「今日記録した項目」を数える純関数（queuedRecordedKindsToday）のテスト。
///
/// 今は 2026-11-07 12:00 JST。日本時間の今日は、UTC の [11-06 15:00, 11-07 15:00)
const _userA = '11111111-1111-4111-8111-111111111111';
const _userB = '22222222-2222-4222-8222-222222222222';
const _clientId = '33333333-3333-4333-8333-333333333333';

late tz.Location _tokyo;

/// 日本時間の日時
tz.TZDateTime _jst(int year, int month, int day,
        [int hour = 0, int minute = 0]) =>
    tz.TZDateTime(_tokyo, year, month, day, hour, minute);

/// 日本時間の日時と同じ瞬間の UTC の DateTime（項目の日時はこの形で持つ）
DateTime _utcOf(tz.TZDateTime jst) => jst.native;

/// 項目（既定は [_userA] の体重の作成・待ち。押した時刻は今日 08:00 JST）
OutboxItem _item(
  String id, {
  String uid = _userA,
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  Map<String, Object?> values = const {'weight': 61.1},
  DateTime? recordedAt,
  DateTime? pressedAt,
  OutboxState state = OutboxState.pending,
}) {
  final pressed = pressedAt ?? _utcOf(_jst(2026, 11, 7, 8));
  return OutboxItem(
    id: id,
    uid: uid,
    clientId: _clientId,
    kind: kind,
    operation: operation,
    recordId: 'record-$id',
    values: values,
    recordedAt: recordedAt,
    pressedAt: pressed,
    state: state,
    attempts: state == OutboxState.pending ? 0 : 1,
    queuedAt: pressed,
  );
}

/// 食事の作成（区分は [mealType]）
OutboxItem _meal(
  String id,
  String mealType, {
  OutboxOperation operation = OutboxOperation.create,
  OutboxState state = OutboxState.pending,
}) =>
    _item(
      id,
      kind: RecordKind.meal,
      operation: operation,
      values: {'meal_type': mealType, 'notes': '鮭'},
      state: state,
    );

/// [uid] の読み込み済みのキュー
OutboxSnapshot _snapshot(List<OutboxItem> items, {String uid = _userA}) =>
    OutboxSnapshot(
      uid: uid,
      items: items,
      photoDirectory: '/fake-outbox/$uid/photos',
      loaded: true,
    );

/// [_userA] の読み込み済みのキュー [items] から、[now]（既定は 11-07 12:00 JST）の今日の分を数える
Set<ReminderKind> _count(List<OutboxItem> items, {tz.TZDateTime? now}) =>
    queuedRecordedKindsToday(
      _snapshot(items),
      userId: _userA,
      nowJst: now ?? _jst(2026, 11, 7, 12),
    );

void main() {
  setUpAll(() {
    tzdata.initializeTimeZones();
    _tokyo = tz.getLocation('Asia/Tokyo');
  });

  group('queuedRecordedKindsToday', () {
    test('今日の送信待ちの体重・夕食を数える', () {
      expect(
        _count([_item('w'), _meal('d', 'dinner')]),
        {ReminderKind.weight, ReminderKind.dinner},
      );
    });

    test('送信中も数え、朝食・昼食はその項目として数える', () {
      expect(
        _count([
          _meal('b', 'breakfast', state: OutboxState.sending),
          _meal('l', 'lunch', state: OutboxState.sending),
          _item('w', state: OutboxState.sending),
        ]),
        {ReminderKind.breakfast, ReminderKind.lunch, ReminderKind.weight},
      );
    });

    test('日時は recordedAt（選んだ日時）で決め、無ければ pressedAt（押した時刻）で決める', () {
      final yesterdayNight = _utcOf(_jst(2026, 11, 6, 23, 50));
      final todayMorning = _utcOf(_jst(2026, 11, 7, 7));

      // 今日押したが、日時に昨日を選んだ → 昨日の記録
      expect(
        _count(
            [_item('a', recordedAt: yesterdayNight, pressedAt: todayMorning)]),
        isEmpty,
      );
      // 昨夜押した送信待ちの日時を、今朝の日時に直した（まとめた） → 今日の記録
      expect(
        _count(
            [_item('b', recordedAt: todayMorning, pressedAt: yesterdayNight)]),
        {ReminderKind.weight},
      );
      // 日時が「今」（recordedAt なし）は、押した時刻の日
      expect(_count([_item('c', pressedAt: yesterdayNight)]), isEmpty);
      expect(
          _count([_item('d', pressedAt: todayMorning)]), {ReminderKind.weight});
    });

    test('今日の区切りは日本時間（UTC 15:00 が日付の境目。終わりは含まない）', () {
      // 11-06 15:00 UTC = 11-07 00:00 JST（今日の始まり）
      expect(_count([_item('a', pressedAt: DateTime.utc(2026, 11, 6, 15))]),
          {ReminderKind.weight});
      // 11-06 14:59:59.999 UTC = 11-06 23:59:59.999 JST（昨日）
      expect(
        _count([
          _item('b', pressedAt: DateTime.utc(2026, 11, 6, 14, 59, 59, 999)),
        ]),
        isEmpty,
      );
      // 11-07 14:59:59.999 UTC = 11-07 23:59:59.999 JST（今日の終わり）
      expect(
        _count([
          _item('c', recordedAt: DateTime.utc(2026, 11, 7, 14, 59, 59, 999)),
        ]),
        {ReminderKind.weight},
      );
      // 11-07 15:00 UTC = 11-08 00:00 JST（明日。端末の時計が進んでいたときなど）
      expect(
        _count([_item('d', recordedAt: DateTime.utc(2026, 11, 7, 15))]),
        isEmpty,
      );
    });

    test('00:30 JST（UTC ではまだ前の日）でも、日本時間の日付で数える', () {
      final now = _jst(2026, 11, 7, 0, 30);
      // 00:10 JST は今日、前の日の 23:50 JST は昨日（UTC ではどちらも 11-06）
      expect(
        _count([_item('a', pressedAt: _utcOf(_jst(2026, 11, 7, 0, 10)))],
            now: now),
        {ReminderKind.weight},
      );
      expect(
        _count([_item('b', pressedAt: _utcOf(_jst(2026, 11, 6, 23, 50)))],
            now: now),
        isEmpty,
      );
      // 今を UTC の TZDateTime で渡しても、日本時間の日で数える
      expect(
        _count(
          [_item('c', pressedAt: _utcOf(_jst(2026, 11, 7, 0, 10)))],
          now: tz.TZDateTime.from(now, tz.UTC),
        ),
        {ReminderKind.weight},
      );
    });

    test('送れなかったもの・編集・削除・間食・運動・区分の無い食事は数えない', () {
      final notCounted = <String, OutboxItem>{
        '送れなかった体重': _item('a', state: OutboxState.failed),
        '送れなかった夕食': _meal('b', 'dinner', state: OutboxState.failed),
        '体重の編集': _item(
          'c',
          operation: OutboxOperation.update,
          values: const {'weight': 60.5},
          recordedAt: _utcOf(_jst(2026, 11, 7, 7)),
        ),
        '区分を夕食にする編集': _meal('d', 'dinner', operation: OutboxOperation.update),
        '体重の削除':
            _item('e', operation: OutboxOperation.delete, values: const {}),
        '間食': _meal('f', 'snack'),
        '運動': _item(
          'g',
          kind: RecordKind.exercise,
          values: const {'exercise_type': 'walking', 'duration': 30},
        ),
        '区分の無い食事': _item(
          'h',
          kind: RecordKind.meal,
          values: const {'notes': '鮭'},
        ),
      };
      for (final MapEntry(key: name, value: item) in notCounted.entries) {
        expect(_count([item]), isEmpty, reason: name);
      }
      expect(_count(notCounted.values.toList()), isEmpty);
    });

    test('ほかのアカウントのキュー・項目は数えない', () {
      final queueOfB = _snapshot([_item('a', uid: _userB)], uid: _userB);
      final now = _jst(2026, 11, 7, 12);

      expect(
        queuedRecordedKindsToday(queueOfB, userId: _userA, nowJst: now),
        isEmpty,
      );
      // 同じキューを B として数えれば数える
      expect(
        queuedRecordedKindsToday(queueOfB, userId: _userB, nowJst: now),
        {ReminderKind.weight},
      );
      // A のキューに B の項目が混じっていても数えない
      expect(_count([_item('b', uid: _userB)]), isEmpty);
    });

    test('ログインしていない（OutboxSnapshot.empty）・読み込み前（loaded が false。項目は空）は空', () {
      final now = _jst(2026, 11, 7, 12);
      expect(
        queuedRecordedKindsToday(
          OutboxSnapshot.empty,
          userId: _userA,
          nowJst: now,
        ),
        isEmpty,
      );

      final beforeLoad = OutboxSnapshot(uid: _userA);
      expect(beforeLoad.loaded, isFalse);
      expect(
        queuedRecordedKindsToday(beforeLoad, userId: _userA, nowJst: now),
        isEmpty,
      );
    });
  });
}
