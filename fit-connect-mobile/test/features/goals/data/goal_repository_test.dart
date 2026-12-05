import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/goals/data/goal_repository.dart';

import '../../../shared/fake_supabase_instance.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _trainerId = '11111111-1111-1111-1111-111111111111';
const _clientsPath = '/rest/v1/clients';

/// clients の1行（PostgREST の応答）
Map<String, dynamic> _clientRow() => {
      'client_id': _clientId,
      'name': 'テスト太郎',
      'email': 'taro@example.com',
      'trainer_id': _trainerId,
      'gender': 'male',
      'age': 30,
      'height': 170.5,
      'initial_weight': 70.0,
      'target_weight': 65.0,
      'goal_deadline': '2026-12-31',
      'goal_description': '体重を落とす',
      'goal_set_at': '2026-11-29T00:00:00Z',
      'goal_achieved_at': null,
      'profile_image_url': null,
      'created_at': '2026-09-01T00:00:00Z',
    };

// GoalRepository は SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、目標の更新で PostgREST へ送る値を確かめる。
//
// goal_set_at は timestamptz なので時差付きの UTC で書く（時差の無い文字列は UTC として読まれ、
// 日本の端末では 9 時間先になる）。goal_deadline は date の列なので、端末のローカルの日付のまま
// 書く（UTC にすると、日本の端末では 0:00 が前日の 15:00 になり、前日の日付になる）。
void main() {
  final server = setUpFakeSupabaseInstance();

  group('GoalRepository.updateGoal', () {
    test('goal_set_at は今の時刻を時差付きの UTC で、goal_deadline は日付のまま書く', () async {
      server().respond(_clientsPath, _clientRow());

      final before = DateTime.now();
      await GoalRepository().updateGoal(
        clientId: _clientId,
        targetWeight: 65.0,
        goalDeadline: DateTime(2026, 12, 31),
      );
      final after = DateTime.now();

      final request = server().requests.single;
      expect(request.method, 'PATCH');
      expect(request.path, _clientsPath);
      expect(request.query['client_id'], 'eq.$_clientId');
      final body = request.body as Map<String, dynamic>;
      final sent = body['goal_set_at'] as String;
      // Z の無い文字列は、Dart では端末のローカル時刻として読めてしまうので、Z を先に確かめる
      expect(sent, endsWith('Z'));
      final sentAt = DateTime.parse(sent);
      expect(sentAt.isBefore(before), isFalse);
      expect(sentAt.isAfter(after), isFalse);
      expect(body['goal_deadline'], startsWith('2026-12-31'));
      expect(body['target_weight'], 65.0);
      expect(body.containsKey('goal_achieved_at'), isTrue);
      expect(body['goal_achieved_at'], isNull);
    });
  });
}
