import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

class WeightRepository {
  /// [client] はテストで偽のサーバーへ向けたクライアントを渡すためのもの（省略時はアプリ共通のクライアント）。
  /// [writeTimeout] も同じく、テストで待つ上限を短くするためのもの（省略時は [recordWriteTimeout]）
  WeightRepository({
    SupabaseClient? client,
    this.writeTimeout = recordWriteTimeout,
  }) : _supabase = client ?? SupabaseService.client;

  static const _table = 'weight_records';

  final SupabaseClient _supabase;

  /// 直接記録の作成・更新・削除の問い合わせ 1 回を待つ上限
  final Duration writeTimeout;

  /// 体重記録を取得（期間フィルタ付き）
  Future<List<WeightRecord>> getWeightRecords({
    required String clientId,
    PeriodFilter? period,
  }) async {
    var query =
        _supabase.from('weight_records').select().eq('client_id', clientId);

    // 期間フィルタを適用
    if (period != null && period != PeriodFilter.all) {
      final startDate = period.getStartDate();
      query = query.gte('recorded_at', startDate.toUtc().toIso8601String());
    }

    final response = await query.order('recorded_at', ascending: false);
    return (response as List)
        .map((json) => WeightRecord.fromJson(json))
        .toList();
  }

  /// 最新の体重記録を取得
  Future<WeightRecord?> getLatestWeightRecord(String clientId) async {
    final response = await _supabase
        .from('weight_records')
        .select()
        .eq('client_id', clientId)
        .order('recorded_at', ascending: false)
        .limit(1)
        .maybeSingle();

    if (response == null) return null;
    return WeightRecord.fromJson(response);
  }

  /// 体重を直接記録する（記録タブから。`source = 'manual'`）。登録された行を返す。
  ///
  /// [id] は端末で決めた記録の id（UUID v4）。同じ入力を送り直すときは同じ値を渡す
  /// （前の試行が届いていたら、その行を返す。[insertOwnRecord]）。
  /// [recordedAt] が null（「今」）なら `recorded_at` を送らず、サーバーの `now()` にする（端末の時計に頼らない）。
  /// 渡したときは時差付きの UTC で送る。`message_id`・`created_at`・`updated_at` はサーバーが決めるので送らない。
  /// 失敗と時間切れ（[writeTimeout]）はそのまま投げる（拒否かどうかは [recordWriteRejectionOf]）
  Future<WeightRecord> createWeightRecord({
    required String id,
    required String clientId,
    required double weight,
    String? notes,
    DateTime? recordedAt,
  }) async {
    final row = await insertOwnRecord(
      client: _supabase,
      table: _table,
      row: {
        'id': id,
        'client_id': clientId,
        'weight': weight,
        'notes': notes,
        'source': 'manual',
        if (recordedAt != null)
          'recorded_at': recordedAt.toUtc().toIso8601String(),
      },
      timeout: writeTimeout,
    );
    return WeightRecord.fromJson(row);
  }

  /// 体重記録を作成（source指定あり、HealthKit連携用）
  Future<WeightRecord> createWeightRecordWithSource({
    required String clientId,
    required double weight,
    required DateTime recordedAt,
    required String source,
    String? notes,
  }) async {
    final response = await _supabase
        .from('weight_records')
        .insert({
          'client_id': clientId,
          'weight': weight,
          'notes': notes,
          'recorded_at': recordedAt.toUtc().toIso8601String(),
          'source': source,
        })
        .select()
        .single();

    return WeightRecord.fromJson(response);
  }

  /// 体重記録を更新（HealthKit連携用。null の項目は送らない。直接記録の編集は [updateWeightRecordColumns]）
  Future<WeightRecord> updateWeightRecord({
    required String id,
    double? weight,
    String? notes,
    DateTime? recordedAt,
  }) async {
    final updateData = <String, dynamic>{};
    if (weight != null) updateData['weight'] = weight;
    if (notes != null) updateData['notes'] = notes;
    if (recordedAt != null) {
      updateData['recorded_at'] = recordedAt.toUtc().toIso8601String();
    }

    final response = await _supabase
        .from('weight_records')
        .update(updateData)
        .eq('id', id)
        .select()
        .single();

    return WeightRecord.fromJson(response);
  }

  /// 直接記録した体重を直す（記録タブの編集）。直したあとの行を返す。
  ///
  /// [changes] は変えた列だけ（キーは列名。直せるのは `weight`・`notes`・`recorded_at`）。
  /// 空にする項目は null。日時は [DateTime] で渡すと時差付きの UTC で送る（[updateOwnRecordColumns]）
  Future<WeightRecord> updateWeightRecordColumns(
    String id,
    Map<String, Object?> changes,
  ) async {
    final row = await updateOwnRecordColumns(
      client: _supabase,
      table: _table,
      id: id,
      changes: changes,
      timeout: writeTimeout,
    );
    return WeightRecord.fromJson(row);
  }

  /// 直接記録した体重を消す。もう無い行（前の試行で消えていた）でも成功
  Future<void> deleteWeightRecord(String id) => deleteOwnRecord(
        client: _supabase,
        table: _table,
        id: id,
        timeout: writeTimeout,
      );

  /// 指定期間の統計を取得
  Future<Map<String, double>> getWeightStats({
    required String clientId,
    required PeriodFilter period,
  }) async {
    final records = await getWeightRecords(
      clientId: clientId,
      period: period,
    );

    if (records.isEmpty) {
      return {
        'average': 0.0,
        'min': 0.0,
        'max': 0.0,
        'change': 0.0,
      };
    }

    final weights = records.map((r) => r.weight).toList();
    final average = weights.reduce((a, b) => a + b) / weights.length;
    final min = weights.reduce((a, b) => a < b ? a : b);
    final max = weights.reduce((a, b) => a > b ? a : b);
    final change = records.first.weight - records.last.weight;

    return {
      'average': average,
      'min': min,
      'max': max,
      'change': change,
    };
  }
}
