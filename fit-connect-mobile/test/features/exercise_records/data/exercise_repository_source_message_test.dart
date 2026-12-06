import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fit_connect_mobile/features/exercise_records/data/exercise_repository.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_rest_server.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _recordsPath = '/rest/v1/exercise_records';
const _completionContent = '本日のワークアウトプラン「全身」を達成しました！\n\n🔥 消費カロリー: 280kcal';

/// exercise_records の 1 行（`messages` は embed した元のメッセージ。[withMessages] が false なら key ごと無い）
Map<String, dynamic> _row(
  String id, {
  String exerciseType = 'other',
  String source = 'message',
  String? messageId,
  Map<String, dynamic>? messages,
  bool withMessages = true,
}) =>
    {
      'id': id,
      'client_id': _clientId,
      'exercise_type': exerciseType,
      'memo': null,
      'images': <String>[],
      'duration': null,
      'distance': null,
      'calories': null,
      'recorded_at': '2026-12-01T09:00:00+00:00',
      'source': source,
      'message_id': messageId,
      'created_at': '2026-12-01T09:00:00+00:00',
      'updated_at': '2026-12-01T09:00:00+00:00',
      if (withMessages) 'messages': messages,
    };

/// ExerciseRepository.getExerciseRecords が、運動の記録に元のメッセージ（タグと本文）を embed して
/// 読むことのテスト。運動のタブは、これでワークアウトの完了報告から作られた記録を見分ける。
///
/// ExerciseRepository は SupabaseService.client（= Supabase.instance.client）を直接使うので、Supabase を
/// 偽サーバー（FakeSupabaseRestServer）へ向けて初期化する。embed（messages の結合）そのものは偽サーバーでは
/// 評価されないので、select の指定と、embed された行の読み取りを確かめる。
/// 期間の絞り込みの文字列（別タスク）には触れないよう、期間は「全期間」で読む
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSupabaseRestServer server;

  setUpAll(() async {
    // TestWidgetsFlutterBinding は HTTP をすべて 400 にする（HttpOverrides.global）。
    // 偽サーバー（127.0.0.1）へは本物の通信で届ける（外れるのは、このファイルの isolate だけ）
    HttpOverrides.global = null;
    server = await FakeSupabaseRestServer.start();
    SharedPreferences.setMockInitialValues({});
    // セッションなし・自動更新なし（auth は通信しない）
    await Supabase.initialize(
      url: server.url,
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        localStorage: EmptyLocalStorage(),
      ),
    );
  });

  tearDownAll(() async {
    await Supabase.instance.dispose();
    await server.close();
  });

  setUp(() => server.requests.clear());

  group('ExerciseRepository.getExerciseRecords（元のメッセージの embed）', () {
    test('本人の記録を、元のメッセージのタグと本文を embed して読む', () async {
      server.respond(_recordsPath, []);

      await ExerciseRepository().getExerciseRecords(
        clientId: _clientId,
        period: PeriodFilter.all,
      );

      final request = server.requests.single;
      expect(request.method, 'GET');
      expect(request.path, _recordsPath);
      // FK は exercise_records.message_id → messages.id の 1 本なので、テーブル名で embed できる
      expect(request.query['select'], '*,messages(tags,content)');
      expect(request.query['client_id'], 'eq.$_clientId');
    });

    test('embed された元のメッセージを sourceMessage に入れる。元のメッセージが無い・読めない記録は null',
        () async {
      server.respond(_recordsPath, [
        _row(
          'report-1',
          messageId: 'm-1',
          messages: {
            'tags': ['#運動:完了'],
            'content': _completionContent,
          },
        ),
        // 手で付けた記録（message_id が無いので embed は null）
        _row(
          'manual-1',
          exerciseType: 'strength_training',
          source: 'manual',
        ),
        // 元のメッセージが RLS で読めない（embed は null）
        _row('hidden-1', messageId: 'm-2'),
        // embed しない取得の行（key が無い）
        _row('plain-1', messageId: 'm-3', withMessages: false),
        // タグが NULL のメッセージ
        _row(
          'untagged-1',
          messageId: 'm-4',
          messages: {'tags': null, 'content': '#運動 ランニング 5km'},
        ),
      ]);

      final records = await ExerciseRepository().getExerciseRecords(
        clientId: _clientId,
        period: PeriodFilter.all,
      );

      // 取得では除かない（除くのは運動のタブ。完了報告の記録もそのまま返す）
      expect(records.map((r) => r.id), [
        'report-1',
        'manual-1',
        'hidden-1',
        'plain-1',
        'untagged-1',
      ]);
      expect(records[0].sourceMessage?.tags, ['#運動:完了']);
      expect(records[0].sourceMessage?.content, _completionContent);
      expect(records[1].sourceMessage, isNull);
      expect(records[2].sourceMessage, isNull);
      expect(records[3].sourceMessage, isNull);
      expect(records[4].sourceMessage?.tags, isNull);
      expect(records[4].sourceMessage?.content, '#運動 ランニング 5km');
    });
  });

  test('ExerciseRecord.toJson に messages（exercise_records の列ではない）を含めない', () {
    final record = ExerciseRecord.fromJson(_row(
      'report-1',
      messageId: 'm-1',
      messages: {
        'tags': ['#運動:完了'],
        'content': _completionContent,
      },
    ));

    expect(record.sourceMessage?.tags, ['#運動:完了']);
    expect(record.toJson().containsKey('messages'), isFalse);
    expect(record.toJson()['message_id'], 'm-1');
  });
}
