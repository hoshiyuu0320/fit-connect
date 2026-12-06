import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/weight_records/data/weight_repository.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

import '../../../shared/fake_supabase_instance.dart';

const _clientId = '22222222-2222-2222-2222-222222222222';
const _weightPath = '/rest/v1/weight_records';

/// 期間の始まりに使う絞り込み（今日・今週・今月・3ヶ月）
const _periods = [
  PeriodFilter.today,
  PeriodFilter.week,
  PeriodFilter.month,
  PeriodFilter.threeMonths,
];

/// 時差付きの UTC の ISO 文字列（'...Z'）。端末のローカル時刻から期待値を作るのに使う
String _utc(DateTime local) => local.toUtc().toIso8601String();

// WeightRepository は SupabaseService.client（= Supabase.instance.client）を使うので、Supabase を
// 偽サーバーへ向けて初期化し、PostgREST へ送る recorded_at の値を確かめる。
//
// recorded_at は timestamptz で、DB のセッションの時間帯は UTC。時差の無い文字列
// （'2026-11-29T00:00:00.000'）は UTC として読まれるので、日本の端末では境目が 9:00 にずれる。
// 期待値は端末のローカル時刻 → UTC の変換で作る（'...Z'）ので、どの時間帯の端末で回しても
// 同じことを確かめる（UTC の端末でも、Z の無い文字列は一致しない）。
void main() {
  final server = setUpFakeSupabaseInstance();

  group('WeightRepository.getWeightRecords（期間の始まり）', () {
    for (final period in _periods) {
      test('${period.label}: 期間の始まり（端末のローカルの 0:00）を時差付きの UTC で送る', () async {
        server().respond(_weightPath, []);

        // 日付の変わり目をまたいでも落ちないように、呼び出しの前後のどちらかと一致すればよい
        final before = _utc(period.getStartDate());
        await WeightRepository().getWeightRecords(
          clientId: _clientId,
          period: period,
        );
        final after = _utc(period.getStartDate());

        final request = server().requests.single;
        expect(request.method, 'GET');
        expect(request.path, _weightPath);
        expect(request.query['client_id'], 'eq.$_clientId');
        expect(
          request.uri.queryParametersAll['recorded_at'],
          anyOf(equals(['gte.$before']), equals(['gte.$after'])),
        );
      });
    }

    test('全期間: recorded_at で絞らない', () async {
      server().respond(_weightPath, []);

      await WeightRepository().getWeightRecords(
        clientId: _clientId,
        period: PeriodFilter.all,
      );

      final request = server().requests.single;
      expect(request.query['client_id'], 'eq.$_clientId');
      expect(request.uri.queryParametersAll['recorded_at'], isNull);
    });
  });
}
