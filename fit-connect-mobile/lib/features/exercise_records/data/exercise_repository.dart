import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';

class ExerciseRepository {
  /// [client] はテストで偽のサーバーへ向けたクライアントを渡すためのもの（省略時はアプリ共通のクライアント）。
  /// [writeTimeout] も同じく、テストで待つ上限を短くするためのもの（省略時は [recordWriteTimeout]）
  ExerciseRepository({
    SupabaseClient? client,
    this.writeTimeout = recordWriteTimeout,
  }) : _supabase = client ?? SupabaseService.client;

  static const _table = 'exercise_records';

  /// 一覧の取得と、直接記録の作成・更新で読む列。元のメッセージのタグと本文も embed する
  /// （FK は message_id → messages.id の 1 本）。運動のタブは、これでワークアウトの完了報告から
  /// 作られた記録を見分ける（[ExerciseRecord.sourceMessage]。直接記録の行では null）
  static const _columnsWithSourceMessage = '*, messages(tags, content)';

  final SupabaseClient _supabase;

  /// 直接記録の作成・更新・削除の問い合わせ 1 回を待つ上限
  final Duration writeTimeout;

  /// 運動記録を取得（期間フィルタ付き）
  Future<List<ExerciseRecord>> getExerciseRecords({
    required String clientId,
    PeriodFilter? period,
    String? exerciseType,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    var query = _supabase
        .from('exercise_records')
        .select(_columnsWithSourceMessage)
        .eq('client_id', clientId);

    // 期間フィルタを適用
    if (startDate != null || endDate != null) {
      // startDate/endDate が指定された場合は period を無視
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

    // 運動タイプフィルタを適用
    if (exerciseType != null) {
      query = query.eq('exercise_type', exerciseType);
    }

    final response = await query.order('recorded_at', ascending: false);
    return (response as List)
        .map((json) => ExerciseRecord.fromJson(json))
        .toList();
  }

  /// 指定期間の運動回数を取得（タイプ別）
  Future<Map<String, int>> getExerciseTypeCounts({
    required String clientId,
    required PeriodFilter period,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final records = await getExerciseRecords(
      clientId: clientId,
      period: period,
      startDate: startDate,
      endDate: endDate,
    );

    final counts = <String, int>{};
    for (final record in records) {
      counts[record.exerciseType] = (counts[record.exerciseType] ?? 0) + 1;
    }

    return counts;
  }

  /// 週間カレンダー用のデータを取得
  Future<Map<DateTime, List<String>>> getWeeklyExerciseData({
    required String clientId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final response = await _supabase
        .from('exercise_records')
        .select()
        .eq('client_id', clientId)
        .gte('recorded_at', startDate.toUtc().toIso8601String())
        .lte('recorded_at', endDate.toUtc().toIso8601String())
        .order('recorded_at', ascending: false);

    final records = (response as List)
        .map((json) => ExerciseRecord.fromJson(json))
        .toList();

    // 日付ごとに運動タイプをグループ化
    final data = <DateTime, List<String>>{};
    for (final record in records) {
      final date = DateTime(
        record.recordedAt.year,
        record.recordedAt.month,
        record.recordedAt.day,
      );
      if (!data.containsKey(date)) {
        data[date] = [];
      }
      data[date]!.add(record.exerciseType);
    }

    return data;
  }

  /// 運動を直接記録する（記録タブから。`source = 'manual'`）。登録された行を、一覧の取得と同じ列で返す。
  ///
  /// [id] は端末で決めた記録の id（UUID v4）。同じ入力を送り直すときは同じ値を渡す
  /// （前の試行が届いていたら、その行を返す。[insertOwnRecord]）。
  /// [duration] は分。[recordedAt] が null（「今」）なら `recorded_at` を送らず、サーバーの `now()` にする
  /// （端末の時計に頼らない）。渡したときは時差付きの UTC で送る。
  /// `message_id`・`created_at`・`updated_at` はサーバーが決めるので送らない。
  /// 失敗と時間切れ（[writeTimeout]）はそのまま投げる（拒否かどうかは [recordWriteRejectionOf]）
  Future<ExerciseRecord> createExerciseRecord({
    required String id,
    required String clientId,
    required String exerciseType,
    String? memo,
    int? duration,
    double? calories,
    DateTime? recordedAt,
  }) async {
    final row = await insertOwnRecord(
      client: _supabase,
      table: _table,
      row: {
        'id': id,
        'client_id': clientId,
        'exercise_type': exerciseType,
        'memo': memo,
        'duration': duration,
        'calories': calories,
        'source': 'manual',
        if (recordedAt != null)
          'recorded_at': recordedAt.toUtc().toIso8601String(),
      },
      columns: _columnsWithSourceMessage,
      timeout: writeTimeout,
    );
    return ExerciseRecord.fromJson(row);
  }

  /// 直接記録した運動を直す（記録タブの編集）。直したあとの行を、一覧の取得と同じ列で返す。
  ///
  /// [changes] は変えた列だけ（キーは列名。直せるのは種類・メモ・写真・時間・距離・消費カロリー・日時）。
  /// 空にする項目は null。日時は [DateTime] で渡すと時差付きの UTC で送る（[updateOwnRecordColumns]）
  Future<ExerciseRecord> updateExerciseRecordColumns(
    String id,
    Map<String, Object?> changes,
  ) async {
    final row = await updateOwnRecordColumns(
      client: _supabase,
      table: _table,
      id: id,
      changes: changes,
      columns: _columnsWithSourceMessage,
      timeout: writeTimeout,
    );
    return ExerciseRecord.fromJson(row);
  }

  /// 直接記録した運動を消す。もう無い行（前の試行で消えていた）でも成功
  Future<void> deleteExerciseRecord(String id) => deleteOwnRecord(
        client: _supabase,
        table: _table,
        id: id,
        timeout: writeTimeout,
      );

  /// 月カレンダー用の日別運動回数を取得
  Future<Map<DateTime, int>> getExerciseRecordCounts({
    required String clientId,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final response = await _supabase
        .from('exercise_records')
        .select('recorded_at')
        .eq('client_id', clientId)
        .gte('recorded_at', startDate.toUtc().toIso8601String())
        .lte('recorded_at', endDate.toUtc().toIso8601String());

    final counts = <DateTime, int>{};
    for (final row in (response as List)) {
      final recordedAt = DateTime.parse(row['recorded_at'] as String).toLocal();
      final date = DateTime(recordedAt.year, recordedAt.month, recordedAt.day);
      counts[date] = (counts[date] ?? 0) + 1;
    }
    return counts;
  }

  /// 期間内の消費カロリー合計を取得
  Future<double> getTotalCalories({
    required String clientId,
    required PeriodFilter period,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final records = await getExerciseRecords(
      clientId: clientId,
      period: period,
      startDate: startDate,
      endDate: endDate,
    );

    double total = 0;
    for (final record in records) {
      if (record.calories != null) {
        total += record.calories!;
      }
    }
    return total;
  }

  /// 今週の運動回数を取得
  Future<int> getWeeklyExerciseCount(String clientId) async {
    final now = DateTime.now();
    final startOfWeek = now.subtract(Duration(days: now.weekday - 1));
    final startDate =
        DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
    // 今週 = [月曜 0:00, 翌週の月曜 0:00)（端末のローカル）。recorded_at とは時差付きの UTC で比べる
    final nextWeekStart =
        DateTime(startDate.year, startDate.month, startDate.day + 7);

    final response = await _supabase
        .from('exercise_records')
        .select('id')
        .eq('client_id', clientId)
        .gte('recorded_at', startDate.toUtc().toIso8601String())
        .lt('recorded_at', nextWeekStart.toUtc().toIso8601String());

    return (response as List).length;
  }
}
