import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

class MealRepository {
  /// [client] はテストで偽のサーバーへ向けたクライアントを渡すためのもの（省略時はアプリ共通のクライアント）。
  /// [writeTimeout] も同じく、テストで待つ上限を短くするためのもの（省略時は [recordWriteTimeout]）
  MealRepository({
    SupabaseClient? client,
    this.writeTimeout = recordWriteTimeout,
  }) : _supabase = client ?? SupabaseService.client;

  static const _table = 'meal_records';

  /// AI の推定の列（[createMealRecord] の `estimateColumns` に入れてよいキー）。
  /// メッセージから記録を作る `parse-message-tags` が推定を入れる列と同じ
  static const estimateColumnNames = {
    'calories',
    'protein_g',
    'fat_g',
    'carbs_g',
    'ai_foods',
    'estimated_by_ai',
    'ai_source',
  };

  final SupabaseClient _supabase;

  /// 直接記録の作成・更新・削除の問い合わせ 1 回を待つ上限
  final Duration writeTimeout;

  /// 食事記録を取得（期間フィルタ付き）
  Future<List<MealRecord>> getMealRecords({
    required String clientId,
    PeriodFilter? period,
    String? mealType,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    var query =
        _supabase.from('meal_records').select().eq('client_id', clientId);

    // startDate/endDate が指定された場合はそちらを優先、なければ period でフィルタ
    if (startDate != null || endDate != null) {
      if (startDate != null) {
        query = query.gte('recorded_at', startDate.toUtc().toIso8601String());
      }
      if (endDate != null) {
        query = query.lte('recorded_at', endDate.toUtc().toIso8601String());
      }
    } else if (period != null && period != PeriodFilter.all) {
      final periodStart = period.getStartDate();
      query = query.gte('recorded_at', periodStart.toUtc().toIso8601String());
    }

    // 食事タイプフィルタを適用
    if (mealType != null) {
      query = query.eq('meal_type', mealType);
    }

    final response = await query.order('recorded_at', ascending: false);
    return (response as List).map((json) => MealRecord.fromJson(json)).toList();
  }

  /// 指定日の食事記録数を取得（カレンダー表示用）
  Future<Map<DateTime, int>> getMealRecordCounts({
    required String clientId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final response = await _supabase
        .from('meal_records')
        .select()
        .eq('client_id', clientId)
        .gte('recorded_at', startDate.toUtc().toIso8601String())
        .lte('recorded_at', endDate.toUtc().toIso8601String());

    final records =
        (response as List).map((json) => MealRecord.fromJson(json)).toList();

    // 日付ごとにグループ化
    final counts = <DateTime, int>{};
    for (final record in records) {
      final date = DateTime(
        record.recordedAt.year,
        record.recordedAt.month,
        record.recordedAt.day,
      );
      counts[date] = (counts[date] ?? 0) + 1;
    }

    return counts;
  }

  /// 食事を直接記録する（記録タブから。`source = 'manual'`）。登録された行を返す。
  ///
  /// [id] は端末で決めた記録の id（UUID v4）。同じ入力を送り直すときは同じ値を渡す
  /// （前の試行が届いていたら、その行を返す。[insertOwnRecord]）。
  /// [images] は message-photos のバケット相対パス。
  /// [estimateColumns] は AI で推定したときの列（[estimateColumnNames] のキーだけ。ほかのキーがあれば
  /// 送らずに [ArgumentError]）で、そのまま足す。推定していなければ null（推定の列は既定のまま）。
  /// [recordedAt] が null（「今」）なら `recorded_at` を送らず、サーバーの `now()` にする（端末の時計に頼らない）。
  /// 渡したときは時差付きの UTC で送る。`message_id`・`created_at`・`updated_at` はサーバーが決めるので送らない。
  /// 失敗と時間切れ（[writeTimeout]）はそのまま投げる（拒否かどうかは [recordWriteRejectionOf]）
  Future<MealRecord> createMealRecord({
    required String id,
    required String clientId,
    required String mealType,
    String? notes,
    List<String>? images,
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  }) async {
    final unknown = [
      for (final column in estimateColumns?.keys ?? const <String>[])
        if (!estimateColumnNames.contains(column)) column,
    ];
    if (unknown.isNotEmpty) {
      throw ArgumentError.value(
        estimateColumns,
        'estimateColumns',
        '推定の列ではないキーがあります: ${unknown.join(', ')}',
      );
    }

    final row = await insertOwnRecord(
      client: _supabase,
      table: _table,
      row: {
        'id': id,
        'client_id': clientId,
        'meal_type': mealType,
        'notes': notes,
        'images': images,
        'source': 'manual',
        if (recordedAt != null)
          'recorded_at': recordedAt.toUtc().toIso8601String(),
        ...?estimateColumns,
      },
      timeout: writeTimeout,
    );
    return MealRecord.fromJson(row);
  }

  /// 直接記録した食事を直す（記録タブの編集）。直したあとの行を返す。
  ///
  /// [changes] は変えた列だけ（キーは列名。直せるのは区分・メモ・写真・推定の列・日時）。
  /// 空にする項目は null。日時は [DateTime] で渡すと時差付きの UTC で送る（[updateOwnRecordColumns]）
  Future<MealRecord> updateMealRecordColumns(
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
    return MealRecord.fromJson(row);
  }

  /// 直接記録した食事を消す。もう無い行（前の試行で消えていた）でも成功。
  /// 写真はストレージに残るので、消すのは呼ぶ側
  Future<void> deleteMealRecord(String id) => deleteOwnRecord(
        client: _supabase,
        table: _table,
        id: id,
        timeout: writeTimeout,
      );

  /// 今日の食事記録数を取得
  Future<int> getTodayMealCount(String clientId) async {
    final today = DateTime.now();
    // 今日 = [今日 0:00, 明日 0:00)（端末のローカル）。recorded_at とは時差付きの UTC で比べる
    final startOfDay = DateTime(today.year, today.month, today.day);
    final endOfDay = DateTime(today.year, today.month, today.day + 1);

    final response = await _supabase
        .from('meal_records')
        .select('id')
        .eq('client_id', clientId)
        .gte('recorded_at', startOfDay.toUtc().toIso8601String())
        .lt('recorded_at', endOfDay.toUtc().toIso8601String());

    return (response as List).length;
  }
}
