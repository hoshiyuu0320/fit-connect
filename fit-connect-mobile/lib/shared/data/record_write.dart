import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart';

// 記録の表（体重・食事・運動）へ、記録タブから直接書くときの共通の部分（フェーズ10.2）。
//
// - 書き込みの問い合わせ 1 回を待つ上限は [recordWriteTimeout]。過ぎたら [TimeoutException]
//   （画面は入力を残し、同じ id で送り直せる）
// - 作成は端末で決めた id で行い、送り直しが主キーの重複（23505）になったら自分の行を読み直して
//   成功扱いにする（8.9 のメッセージの送信と同じ考え方。[insertOwnRecord]）
// - 更新で送ってよいのは、DB の書き込みのガード（5.14）が顧客に直させる列だけ（[recordEditableColumns]）
// - ガードの拒否（42501 と固定のコード）は同じ内容で送り直しても通らないので、送り直せる失敗
//   （通信の失敗・時間切れ）と [recordWriteRejectionOf] で分ける

/// 記録の INSERT・UPDATE・DELETE（と、送り直しの重複のときの読み直し）の問い合わせ 1 回を待つ上限
const Duration recordWriteTimeout = Duration(seconds: 20);

/// 同じ id の 2 回目の INSERT が落ちるときの SQLSTATE（unique_violation）
const _uniqueViolation = '23505';

/// DB の書き込みのガード（5.14）が拒むときの SQLSTATE（insufficient_privilege。HTTP 403）
const _insufficientPrivilege = '42501';

/// ガードの拒否のメッセージ（固定のコード。例 `RECORDS_COLUMN_LOCKED`）の形。英大文字と `_` だけ
final _fixedErrorCode = RegExp(r'^[A-Z][A-Z_]*$');

/// [table] に [row] を INSERT し、[columns] で読んだ登録済みの行を返す（記録タブからの直接記録）。
///
/// [row] には端末で決めた `id`（UUID v4）と `client_id` を必ず入れる（無ければ [ArgumentError]）。
/// 同じ入力を送り直すときは同じ id を渡す。前の試行が応答の前に時間切れ・通信断になっても、実はサーバーに
/// 届いていたなら、同じ id の INSERT は主キー（`<table>_pkey`）の重複（23505）で落ちるので、二重に作らず、
/// 同じ id・同じ client_id の行を同じ [columns] で読み直して、その行を返す（顧客は RLS で自分の行を読める）。
/// 読み直して行が無ければ、元の重複のエラーを投げる。
///
/// ほかの失敗（ガードの拒否・ほかの制約の重複など）と時間切れ（[TimeoutException]。[timeout] は
/// INSERT と読み直しのそれぞれに掛ける）はそのまま投げる
Future<Map<String, dynamic>> insertOwnRecord({
  required SupabaseClient client,
  required String table,
  required Map<String, dynamic> row,
  String columns = '*',
  required Duration timeout,
}) async {
  final id = row['id'];
  final clientId = row['client_id'];
  if (id is! String || id.isEmpty) {
    throw ArgumentError.value(id, 'row[id]', '端末で決めた記録の id を入れてください');
  }
  if (clientId is! String || clientId.isEmpty) {
    throw ArgumentError.value(
        clientId, 'row[client_id]', '記録する顧客の id を入れてください');
  }

  try {
    return await client
        .from(table)
        .insert(row)
        .select(columns)
        .single()
        .timeout(timeout);
  } on PostgrestException catch (e) {
    if (!_isDuplicatePrimaryKey(e, table)) rethrow;
    // 前の試行がもう登録していた（届いたが、応答を受け取る前に時間切れ・通信断になった）
    final existing = await client
        .from(table)
        .select(columns)
        .eq('id', id)
        .eq('client_id', clientId)
        .maybeSingle()
        .timeout(timeout);
    if (existing == null) rethrow;
    debugPrint('[record_write] 記録済みの $table $id を、送り直しの結果として返す');
    return existing;
  }
}

/// 主キー（`<table>_pkey`）の重複で INSERT が落ちたか（同じ id の行がもうある）。
/// 主キー以外の一意制約の重複は、同じ記録の送り直しとは限らないので含めない
bool _isDuplicatePrimaryKey(PostgrestException e, String table) =>
    e.code == _uniqueViolation && e.message.contains('${table}_pkey');

/// 顧客が直せる列（表ごと）。DB の書き込みのガード（5.14、設計書 §6）と同じ。
/// ほかの列（`source`・`message_id`・`client_id`・`created_at` など）を変える UPDATE は
/// `RECORDS_COLUMN_LOCKED` で拒まれるので、[updateOwnRecordColumns] は送る前に止める
const Map<String, Set<String>> recordEditableColumns = {
  'weight_records': {'weight', 'notes', 'recorded_at'},
  'meal_records': {
    'meal_type',
    'notes',
    'images',
    'calories',
    'protein_g',
    'fat_g',
    'carbs_g',
    'estimated_by_ai',
    'ai_foods',
    'ai_source',
    'recorded_at',
  },
  'exercise_records': {
    'exercise_type',
    'memo',
    'images',
    'duration',
    'distance',
    'calories',
    'recorded_at',
  },
};

/// [table] の [id] の行の、[changes] の列だけを直し（PATCH）、[columns] で読んだ直したあとの行を返す
/// （記録タブで直接記録を直すとき）。
///
/// [changes] のキーは列名で、変えた列だけを入れる。値が null の列は空にする（null をそのまま送る）。
/// 値が [DateTime] なら時差付きの UTC（`toUtc().toIso8601String()`、末尾が `Z`）で送る。
/// [changes] が空、または [recordEditableColumns] に無い列を含むときは、送らずに [ArgumentError]。
/// 失敗と時間切れ（[TimeoutException]）はそのまま投げる
Future<Map<String, dynamic>> updateOwnRecordColumns({
  required SupabaseClient client,
  required String table,
  required String id,
  required Map<String, Object?> changes,
  String columns = '*',
  required Duration timeout,
}) async {
  final editable = recordEditableColumns[table];
  if (editable == null) {
    throw ArgumentError.value(table, 'table', '直せる列の決まりが無い表です');
  }
  if (changes.isEmpty) {
    throw ArgumentError.value(changes, 'changes', '直す列がありません');
  }
  final locked = [
    for (final column in changes.keys)
      if (!editable.contains(column)) column,
  ];
  if (locked.isNotEmpty) {
    throw ArgumentError.value(
      changes,
      'changes',
      '$table で直せない列があります: ${locked.join(', ')}',
    );
  }

  final values = <String, Object?>{
    for (final MapEntry(:key, :value) in changes.entries)
      key: value is DateTime ? value.toUtc().toIso8601String() : value,
  };
  return client
      .from(table)
      .update(values)
      .eq('id', id)
      .select(columns)
      .single()
      .timeout(timeout);
}

/// [table] の [id] の行を消す（記録タブで直接記録を消すとき）。
///
/// 消えた行が 0 でも成功（前の試行が、応答の前に時間切れ・通信断になったが消せていた）。
/// 失敗と時間切れ（[TimeoutException]）はそのまま投げる
Future<void> deleteOwnRecord({
  required SupabaseClient client,
  required String table,
  required String id,
  required Duration timeout,
}) async {
  await client.from(table).delete().eq('id', id).timeout(timeout);
}

/// DB の書き込みのガード（5.14）や RLS に拒まれた、記録の書き込み。
/// 同じ内容で送り直しても通らない（自動では送り直さない）
class RecordWriteRejection {
  const RecordWriteRejection(this.code);

  /// ガードの固定のコード（`RECORDS_RECORDED_AT_OUT_OF_RANGE`・`RECORDS_COLUMN_LOCKED` など）。
  /// RLS の拒否など、メッセージが固定のコードでないときは null
  final String? code;

  /// 日時が書ける範囲（今の 31 日前〜10 分後）の外。端末の時計のずれが考えられる
  bool get isRecordedAtOutOfRange => code == 'RECORDS_RECORDED_AT_OUT_OF_RANGE';

  @override
  String toString() => 'RecordWriteRejection($code)';
}

/// [error] が記録の書き込みの拒否（[PostgrestException] の SQLSTATE が 42501）なら、その中身。
/// ほか（通信の失敗・時間切れ・ほかの SQLSTATE）は null。通信の失敗と時間切れは、同じ内容で送り直せる
RecordWriteRejection? recordWriteRejectionOf(Object error) {
  if (error is! PostgrestException || error.code != _insufficientPrivilege) {
    return null;
  }
  final message = error.message.trim();
  return RecordWriteRejection(
    _fixedErrorCode.hasMatch(message) ? message : null,
  );
}
