import 'package:flutter_test/flutter_test.dart';
import 'package:pocket_buddy/features/schedules/models/trainer_schedule_exception_model.dart';
import 'package:pocket_buddy/features/schedules/models/trainer_schedule_model.dart';

Map<String, dynamic> _scheduleRow({
  required String id,
  int dayOfWeek = 1,
  required String startTime,
  required String endTime,
}) =>
    {
      'id': id,
      'trainer_id': 'trainer-1',
      'day_of_week': dayOfWeek,
      'start_time': startTime,
      'end_time': endTime,
      'is_available': true,
      'created_at': '2026-12-18T00:00:00+00:00',
      'updated_at': '2026-12-18T00:00:00+00:00',
    };

void main() {
  group('TrainerSchedule.fromJson', () {
    test('同じ曜日の複数区間をそれぞれ別の行として読める', () {
      final rows = [
        _scheduleRow(id: 's1', startTime: '09:00:00', endTime: '12:00:00'),
        _scheduleRow(id: 's2', startTime: '15:00:00', endTime: '20:00:00'),
      ];

      final schedules = rows.map(TrainerSchedule.fromJson).toList();

      expect(schedules, hasLength(2));
      expect(schedules.every((s) => s.dayOfWeek == 1), isTrue);
      expect(schedules.map((s) => s.id), ['s1', 's2']);
      expect(schedules[0].startTime, '09:00:00');
      expect(schedules[0].endTime, '12:00:00');
      expect(schedules[1].startTime, '15:00:00');
      expect(schedules[1].endTime, '20:00:00');
    });

    test('end_time "24:00:00"（日の終わり）をそのまま保持する', () {
      final s = TrainerSchedule.fromJson(
        _scheduleRow(id: 's3', startTime: '20:00:00', endTime: '24:00:00'),
      );

      expect(s.endTime, '24:00:00');
      expect(s.toJson()['end_time'], '24:00:00');
      expect(s.createdAt.toUtc(), DateTime.utc(2026, 12, 18));
    });
  });

  group('TrainerScheduleException.fromJson', () {
    const base = {
      'id': 'e1',
      'trainer_id': 'trainer-1',
      'exception_date': '2026-12-24',
      'kind': 'off',
      'created_at': '2026-12-18T00:00:00+00:00',
      'updated_at': '2026-12-18T01:00:00+00:00',
    };

    test('start_time / end_time が null なら終日休み', () {
      final e = TrainerScheduleException.fromJson({
        ...base,
        'start_time': null,
        'end_time': null,
      });

      expect(e.id, 'e1');
      expect(e.trainerId, 'trainer-1');
      expect(e.exceptionDate, '2026-12-24');
      expect(e.startTime, isNull);
      expect(e.endTime, isNull);
      expect(e.isAllDay, isTrue);
      expect(e.isOff, isTrue);
      expect(e.createdAt.toUtc(), DateTime.utc(2026, 12, 18));
      expect(e.updatedAt.toUtc(), DateTime.utc(2026, 12, 18, 1));
    });

    test('キーが無くても終日休みとして読める', () {
      final e = TrainerScheduleException.fromJson(Map.of(base));
      expect(e.isAllDay, isTrue);
    });

    test('時間帯つきの休み（終わりが 24:00:00）', () {
      final e = TrainerScheduleException.fromJson({
        ...base,
        'start_time': '18:00:00',
        'end_time': '24:00:00',
      });

      expect(e.startTime, '18:00:00');
      expect(e.endTime, '24:00:00');
      expect(e.isAllDay, isFalse);
    });

    test('toJson → fromJson で往復できる', () {
      final e = TrainerScheduleException.fromJson({
        ...base,
        'start_time': '09:00:00',
        'end_time': '12:00:00',
      });
      final json = e.toJson();

      expect(json['exception_date'], '2026-12-24');
      expect(json['start_time'], '09:00:00');
      expect(json['end_time'], '12:00:00');
      expect(json['kind'], 'off');

      final back = TrainerScheduleException.fromJson(json);
      expect(back.exceptionDate, e.exceptionDate);
      expect(back.startTime, e.startTime);
      expect(back.endTime, e.endTime);
      expect(back.createdAt, e.createdAt);
    });
  });
}
