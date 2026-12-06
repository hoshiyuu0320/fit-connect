import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthException,
        AuthRetryableFetchException,
        PostgrestException,
        StorageException;

import 'package:fit_connect_mobile/shared/data/record_write.dart';

// ============================================
// 送った結果の分け方（フェーズ10.4 設計 §4.2、計画 Task 2）
//
// 送る係が、キューの項目を送ったときの失敗を「もう一度（retry）」と「送れなかった（failed）」に分ける。
// 成功（delivered）は送る係が決める（作成の 23505 の読み直し・削除の 0 行・写真の重複は、
// 書き込みとアップロードの関数が成功として返すので、ここには来ない）。
//
// どの失敗がどの例外のどの値になるかは、pubspec.lock の版（supabase_flutter 2.12.0・supabase 2.10.2・
// postgrest 2.6.0・gotrue 2.18.0・storage_client 2.4.1・http 1.6.0）の ~/.pub-cache のソースで確かめた。
// アプリは Supabase.initialize に httpClient を渡さない（http の Client() = dart:io の IOClient）、
// ストレージの再試行は 0 回（StorageClientOptions の既定）。
//
// - 通信の失敗: http の IOClient.send は SocketException を、SocketException でもある ClientException に包む
//   （toString は 'ClientException with SocketException: ...'）。応答の前に接続が切れた HttpException
//   （'Connection closed before full header was received' など）は ClientException（SocketException ではない）。
//   TLS の HandshakeException と、応答の本文を読む途中の SocketException は包まない。
//   postgrest（PostgrestBuilder._execute）も storage_client（Fetch._handleMultipartRequest）も、これらを
//   PostgrestException・StorageException にせず、そのまま投げる
// - 本文が JSON でない 5xx（kong の 502・503 など）: postgrest は
//   PostgrestException(message: 本文, code: 'HTTP の状態'〈'502' など〉, details: 理由の句)。本文が JSON でも
//   code が無ければ（kong の `{"message": ...}`）code は HTTP の状態。storage_client は
//   StorageException(本文, statusCode: 'HTTP の状態')。JSON なら statusCode は本文の statusCode が先
//   （Storage API は 4xx を HTTP 400 で返し、本当の状態を本文の statusCode に入れる。500 はそのまま）
// - JWT の期限切れ: supabase の _getAccessToken は期限の 30 秒前から送る前に更新するので、ふつうは届かない。
//   届いたとき（端末の時計のずれなど）は、PostgREST は 401・PGRST303 'JWT expired'（JWT の claims の失敗。
//   古い版は PGRST301。ローカルの PostgREST 16.4 の実行ファイルに PGRST303 と 'JWT expired' がある）、
//   Storage（storage-api v1.79.36）は StorageException(statusCode: '403', error: 'Unauthorized',
//   message: '"exp" claim timestamp check failed')
// - トークンの更新の通信の失敗: gotrue は、送れない・5xx を AuthRetryableFetchException（statusCode は null か
//   '5xx'）にし、次の送り直しが始めから 10 秒を超えるまで送り直してから投げる（retry 3.1.2。間は 0.4・0.8・
//   1.6・3.2・6.4 秒。すぐ失敗するなら 6 回・約 12 秒で、記録の書き込みの 20 秒の時間切れより先）。
//   supabase の _getAccessToken は、JWT がもう切れていればそれをそのまま投げる（PostgREST・Storage へは
//   送らない）。まだ切れていなければ前の JWT で送る。
//   更新が拒まれた（リフレッシュトークンが無いなど）ときは gotrue がセッションを消し、例外にならずに
//   anon のキーで送られる（RLS の 42501・行が無い・削除の 0 行になる。ここでは見分けられない）
// ============================================

/// 1 回送った結果
enum OutboxAttemptResult {
  /// 届いた（項目を消す）
  delivered,

  /// もう一度（待ちに戻し、間隔を空けて送り直す）
  retry,

  /// 送れなかった（自動では送り直さない。記録のタブに理由を出す）
  failed,
}

/// 失敗の理由のコード（項目の lastReason としてファイルに書くので、値を変えない）
abstract final class OutboxFailureReason {
  // ---- 送れなかった（failed）----

  /// 日時が書ける範囲（今の 31 日前〜10 分後）の外（5.14 のガードの RECORDS_RECORDED_AT_OUT_OF_RANGE）
  static const String recordedAtOutOfRange = 'recorded_at_out_of_range';

  /// ほかの拒否（5.14 のガード・RLS の 42501）
  static const String rejected = 'rejected';

  /// 対象の行が無い（編集の PGRST116。ほかの端末で削除された）
  static const String notFound = 'not_found';

  /// この内容では書けない（23514 などの 4xx・送る前に分かる誤り）
  static const String invalid = 'invalid';

  /// 端末の写真のコピーが無い
  static const String photoMissing = 'photo_missing';

  /// ストレージが写真を拒んだ（RLS・大きさ・種類など）
  static const String photoRejected = 'photo_rejected';

  // ---- もう一度（retry）----

  /// 通信の失敗（つながらない・接続が切れた・トークンの更新の通信の失敗）
  static const String network = 'network';

  /// 時間切れ
  static const String timeout = 'timeout';

  /// サーバーの一時的な失敗（5xx・429・DB の接続・混雑・ロック）
  static const String server = 'server';

  /// 認証（JWT の期限切れ・401・トークンの更新の失敗）
  static const String auth = 'auth';

  /// 分からない失敗（ログに出す）
  static const String unknown = 'unknown';
}

/// 1 回送った結果と理由。[error] は元の例外（シートの中で今までの文言を出すため）
class OutboxAttemptOutcome {
  /// 届いた
  const OutboxAttemptOutcome.delivered()
      : result = OutboxAttemptResult.delivered,
        reason = null,
        error = null;

  /// もう一度（[reason] は [OutboxFailureReason] のもう一度の理由）
  const OutboxAttemptOutcome.retry(String this.reason, {this.error})
      : result = OutboxAttemptResult.retry;

  /// 送れなかった（[reason] は [OutboxFailureReason] の送れなかった理由）
  const OutboxAttemptOutcome.failed(String this.reason, {this.error})
      : result = OutboxAttemptResult.failed;

  final OutboxAttemptResult result;

  /// 理由のコード（[OutboxFailureReason]）。届いたときは null
  final String? reason;

  /// 元の例外（届いたとき・例外が無いときは null）
  final Object? error;

  @override
  bool operator ==(Object other) =>
      other is OutboxAttemptOutcome &&
      other.result == result &&
      other.reason == reason &&
      other.error == error;

  @override
  int get hashCode => Object.hash(result, reason, error);

  @override
  String toString() => 'OutboxAttemptOutcome(${result.name}, $reason'
      '${error == null ? '' : ', error: $error'})';
}

/// 送ったときの失敗 [error] を、もう一度か送れなかったかに分ける（設計 §4.2）。
///
/// - 時間切れ（[TimeoutException]）→ もう一度・timeout
/// - 端末の写真のコピーが無い（[FileSystemException]。[PathNotFoundException] を含む）→ 送れなかった・photoMissing
/// - 通信の失敗（[SocketException]・TLS の失敗・[HttpException]・http の ClientException）と
///   トークンの更新の通信の失敗（[AuthRetryableFetchException]）→ もう一度・network
/// - [PostgrestException] → [_classifyPostgrest]
/// - [StorageException] → [_classifyStorage]
/// - ほかの [AuthException] → もう一度・auth（statusCode が 4xx ならログに出す）
/// - [ArgumentError]（送る前に分かる誤り。直せない列を含む編集など。同じ内容では何度送っても通らない）
///   → 送れなかった・invalid
/// - ほか → もう一度・unknown（ログに出す）
OutboxAttemptOutcome classifyOutboxError(Object error) {
  if (error is TimeoutException) {
    return OutboxAttemptOutcome.retry(OutboxFailureReason.timeout,
        error: error);
  }
  if (error is FileSystemException) {
    return OutboxAttemptOutcome.failed(OutboxFailureReason.photoMissing,
        error: error);
  }
  if (error is AuthRetryableFetchException || _isConnectionError(error)) {
    return OutboxAttemptOutcome.retry(OutboxFailureReason.network,
        error: error);
  }
  if (error is PostgrestException) return _classifyPostgrest(error);
  if (error is StorageException) return _classifyStorage(error);
  if (error is AuthException) {
    final status = int.tryParse(error.statusCode?.trim() ?? '');
    if (status != null && status < 500) {
      debugPrint('[outbox] 認証の失敗（もう一度として扱う）: $error');
    }
    return OutboxAttemptOutcome.retry(OutboxFailureReason.auth, error: error);
  }
  if (error is ArgumentError) {
    return OutboxAttemptOutcome.failed(OutboxFailureReason.invalid,
        error: error);
  }
  return _unknown(error);
}

/// 通信の失敗か（つながらない・接続が切れた・TLS の失敗）。
///
/// http の ClientException は、http がこのアプリの依存に無い（supabase の推移的な依存）ので型では見ず、
/// toString の先頭で見る（'ClientException: ...'・'ClientException with SocketException: ...'。
/// 後ろは SocketException でもある）
bool _isConnectionError(Object error) =>
    error is SocketException ||
    error is TlsException ||
    error is HttpException ||
    error.toString().startsWith('ClientException');

/// PostgREST の失敗を分ける（code は SQLSTATE・PGRST のコード、本文に code が無ければ HTTP の状態）。
///
/// - 42501 → 送れなかった（[recordWriteRejectionOf] が日時の範囲の外なら recordedAtOutOfRange、ほかは rejected）
/// - PGRST116（編集で行が無い）→ 送れなかった・notFound
/// - PGRST3xx（JWT。期限切れは PGRST303、前の版は PGRST301）→ もう一度・auth。PGRST300（サーバーに JWT の鍵が無い）は server
/// - PGRST0xx（DB へつながらない・時間切れ）・PGRSTX00（内部）→ もう一度・server
/// - ほかの PGRST1xx・2xx（要求・スキーマ）→ 送れなかった・invalid
/// - HTTP の状態（3 桁）→ [_classifyHttpStatus]（4xx は invalid）
/// - SQLSTATE（5 文字）→ PostgREST が 5xx にするもの（[_isServerSqlState]）はもう一度・server、
///   ほか（22・23 の class、42501 のほかの 42 の class、P0001 など。PostgREST は 4xx）は送れなかった・invalid
/// - ほか（code が無いなど）→ もう一度・unknown（ログに出す）
OutboxAttemptOutcome _classifyPostgrest(PostgrestException error) {
  final rejection = recordWriteRejectionOf(error);
  if (rejection != null) {
    return OutboxAttemptOutcome.failed(
      rejection.isRecordedAtOutOfRange
          ? OutboxFailureReason.recordedAtOutOfRange
          : OutboxFailureReason.rejected,
      error: error,
    );
  }

  final code = error.code?.trim() ?? '';
  if (code == _rowNotFound) {
    return OutboxAttemptOutcome.failed(OutboxFailureReason.notFound,
        error: error);
  }
  if (code.startsWith('PGRST')) {
    switch (code.length > 5 ? code[5] : '') {
      case '0':
      case 'X':
        return OutboxAttemptOutcome.retry(OutboxFailureReason.server,
            error: error);
      case '1':
      case '2':
        return OutboxAttemptOutcome.failed(OutboxFailureReason.invalid,
            error: error);
      case '3':
        return OutboxAttemptOutcome.retry(
          code == _jwtSecretMissing
              ? OutboxFailureReason.server
              : OutboxFailureReason.auth,
          error: error,
        );
    }
    return _unknown(error);
  }
  if (_httpStatusPattern.hasMatch(code)) {
    return _classifyHttpStatus(int.parse(code), error,
        clientError: OutboxFailureReason.invalid);
  }
  if (_sqlStatePattern.hasMatch(code)) {
    return _isServerSqlState(code)
        ? OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error)
        : OutboxAttemptOutcome.failed(OutboxFailureReason.invalid,
            error: error);
  }
  return _unknown(error);
}

/// 更新で対象の行が無い（`.single()` が 0 行）ときの PostgREST のコード
const String _rowNotFound = 'PGRST116';

/// サーバーに JWT の鍵が無い（設定の誤り。HTTP 500）ときの PostgREST のコード
const String _jwtSecretMissing = 'PGRST300';

/// 本文に code が無い応答の code（HTTP の状態。postgrest 2.6.0 は '${response.statusCode}' を入れる）
final RegExp _httpStatusPattern = RegExp(r'^\d{3}$');

/// SQLSTATE（5 文字の英大文字と数字）
final RegExp _sqlStatePattern = RegExp(r'^[0-9A-Z]{5}$');

/// PostgREST が 5xx にする SQLSTATE の class（先頭 2 文字。PostgREST の Error.hs の pgErrorStatus）。
/// 08 接続・09 トリガー・25 トランザクションの状態・2D・38・39・3B・40 ロールバック（40001 直列化・40P01 デッドロック）・
/// 53 資源の不足・54・55 ロック（55P03）・57 操作の中断（57014 文の時間切れ・57P01 管理者の停止）・58・F0・HV・
/// P0（P0001 を除く）・XX
const Set<String> _serverSqlStateClasses = {
  '08',
  '09',
  '25',
  '2D',
  '38',
  '39',
  '3B',
  '40',
  '53',
  '54',
  '55',
  '57',
  '58',
  'F0',
  'HV',
  'P0',
  'XX',
};

/// [code] が、PostgREST が 5xx にする（サーバー側の一時的な）失敗か。
///
/// 21000（副問い合わせの行数）・42P17（ポリシーの無限の再帰）も 5xx。P0001（RAISE の既定）は 400。
/// 25006（読み取り専用のトランザクション）は PostgREST は 405 だが、書き込みでは DB が読み取り専用になっている
/// とき（ディスクの不足など）に出るので、もう一度にする
bool _isServerSqlState(String code) {
  if (code == 'P0001') return false;
  if (code == '21000' || code == '42P17') return true;
  return _serverSqlStateClasses.contains(code.substring(0, 2));
}

/// Storage の失敗を分ける（statusCode は本文の本当の状態。HTTP は 400 にまとまっていても '403'・'409' など）。
///
/// - 400・403 で、本文が JWT のこと（jwt・jws・token・signature・exp・expired）→ もう一度・auth
/// - ほかは [_classifyHttpStatus]（4xx は photoRejected。RLS の拒否・大きさ〈413〉・種類〈415〉・バケットが無い など）
/// - statusCode が数でない（無い・型の名前）→ もう一度・unknown（ログに出す）
///
/// 同じパスにもうある（重複）は、アップロードの関数（`StorageService.isDuplicateUploadError`）が成功にするので来ない
OutboxAttemptOutcome _classifyStorage(StorageException error) {
  final status = int.tryParse(error.statusCode?.trim() ?? '');
  if (status == null) return _unknown(error);
  if ((status == 400 || status == 403) &&
      (_jwtWords.hasMatch(error.message) ||
          _jwtWords.hasMatch(error.error ?? ''))) {
    return OutboxAttemptOutcome.retry(OutboxFailureReason.auth, error: error);
  }
  return _classifyHttpStatus(status, error,
      clientError: OutboxFailureReason.photoRejected);
}

/// Storage の本文が JWT のことか（storage-api は JWT の検証の失敗を jose の文言のまま AccessDenied にする。
/// 期限切れは '"exp" claim timestamp check failed'、形の誤りは 'Invalid Compact JWS' など）
final RegExp _jwtWords = RegExp(
  r'jwt|jws|token|signature|\bexp\b|expired',
  caseSensitive: false,
);

/// HTTP の状態 [status] で分ける（[clientError] はほかの 4xx の理由）。
///
/// - 5xx・429（混雑）・423（同じパスの書き込みが進行中。Storage の ResourceLocked）→ もう一度・server
/// - 408 → もう一度・timeout、401 → もう一度・auth
/// - ほかの 4xx → 送れなかった・[clientError]
/// - ほか（1xx〜3xx）→ もう一度・unknown（ログに出す）
OutboxAttemptOutcome _classifyHttpStatus(
  int status,
  Object error, {
  required String clientError,
}) {
  if (status >= 500 || status == 429 || status == 423) {
    return OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error);
  }
  if (status == 408) {
    return OutboxAttemptOutcome.retry(OutboxFailureReason.timeout,
        error: error);
  }
  if (status == 401) {
    return OutboxAttemptOutcome.retry(OutboxFailureReason.auth, error: error);
  }
  if (status >= 400) {
    return OutboxAttemptOutcome.failed(clientError, error: error);
  }
  return _unknown(error);
}

/// 分からない失敗（もう一度として扱い、ログに出す）
OutboxAttemptOutcome _unknown(Object error) {
  debugPrint('[outbox] 分からない失敗（もう一度として扱う）: $error');
  return OutboxAttemptOutcome.retry(OutboxFailureReason.unknown, error: error);
}
