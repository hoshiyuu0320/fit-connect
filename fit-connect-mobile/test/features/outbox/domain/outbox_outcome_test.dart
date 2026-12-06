import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthApiException,
        AuthException,
        AuthRetryableFetchException,
        AuthSessionMissingException,
        AuthUnknownException,
        PostgrestException,
        StorageException;

import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';

// 例外の値は、pubspec.lock の版（postgrest 2.6.0・storage_client 2.4.1・gotrue 2.18.0・http 1.6.0）の
// ソースとローカルのスタック（postgrest v16.4・storage-api v1.79.36）で確かめた形にする。
// 本物の SupabaseClient で同じ値になることは outbox_outcome_client_test.dart で確かめる

/// http の ClientException の代わり（http はこのアプリの依存に無いので、toString の形だけ同じにする）
class _ClientExceptionLike implements Exception {
  const _ClientExceptionLike(this.text);

  final String text;

  @override
  String toString() => text;
}

void _expectRetry(Object error, String reason) {
  expect(
    classifyOutboxError(error),
    OutboxAttemptOutcome.retry(reason, error: error),
  );
}

void _expectFailed(Object error, String reason) {
  expect(
    classifyOutboxError(error),
    OutboxAttemptOutcome.failed(reason, error: error),
  );
}

PostgrestException _postgrest(String? code, {String message = 'error'}) =>
    PostgrestException(message: message, code: code);

StorageException _storage(
  String? statusCode, {
  String message = 'error',
  String? error,
}) =>
    StorageException(message, statusCode: statusCode, error: error);

void main() {
  // debugPrint に出したもの（分からない失敗・4xx の認証の失敗はログに出す）
  final logs = <String>[];
  late DebugPrintCallback originalDebugPrint;

  setUp(() {
    logs.clear();
    originalDebugPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
  });

  tearDown(() {
    debugPrint = originalDebugPrint;
  });

  group('OutboxAttemptOutcome', () {
    test('届いたは理由と例外を持たない', () {
      const outcome = OutboxAttemptOutcome.delivered();

      expect(outcome.result, OutboxAttemptResult.delivered);
      expect(outcome.reason, isNull);
      expect(outcome.error, isNull);
      expect(outcome, const OutboxAttemptOutcome.delivered());
      expect(outcome.toString(), 'OutboxAttemptOutcome(delivered, null)');
    });

    test('もう一度・送れなかったは理由と元の例外を持ち、結果・理由・例外で比べる', () {
      final error = TimeoutException('x');
      final retry =
          OutboxAttemptOutcome.retry(OutboxFailureReason.timeout, error: error);
      final failed = OutboxAttemptOutcome.failed(OutboxFailureReason.invalid);

      expect(retry.result, OutboxAttemptResult.retry);
      expect(retry.reason, 'timeout');
      expect(retry.error, same(error));
      expect(failed.result, OutboxAttemptResult.failed);
      expect(failed.reason, 'invalid');
      expect(failed.error, isNull);

      expect(
        retry,
        OutboxAttemptOutcome.retry(OutboxFailureReason.timeout, error: error),
      );
      expect(
        retry.hashCode,
        OutboxAttemptOutcome.retry(OutboxFailureReason.timeout, error: error)
            .hashCode,
      );
      expect(
        retry,
        isNot(OutboxAttemptOutcome.failed(OutboxFailureReason.timeout,
            error: error)),
      );
      expect(
        retry,
        isNot(OutboxAttemptOutcome.retry(OutboxFailureReason.network,
            error: error)),
      );
      expect(
        retry,
        isNot(OutboxAttemptOutcome.retry(OutboxFailureReason.timeout,
            error: TimeoutException('x'))),
      );
      expect(failed.toString(), 'OutboxAttemptOutcome(failed, invalid)');
      expect(
        retry.toString(),
        'OutboxAttemptOutcome(retry, timeout, error: TimeoutException: x)',
      );
    });
  });

  test('理由のコードの値（項目の lastReason としてファイルに書くので変えない）', () {
    const reasons = {
      OutboxFailureReason.recordedAtOutOfRange: 'recorded_at_out_of_range',
      OutboxFailureReason.rejected: 'rejected',
      OutboxFailureReason.notFound: 'not_found',
      OutboxFailureReason.invalid: 'invalid',
      OutboxFailureReason.photoMissing: 'photo_missing',
      OutboxFailureReason.photoRejected: 'photo_rejected',
      OutboxFailureReason.network: 'network',
      OutboxFailureReason.timeout: 'timeout',
      OutboxFailureReason.server: 'server',
      OutboxFailureReason.auth: 'auth',
      OutboxFailureReason.unknown: 'unknown',
    };

    for (final MapEntry(:key, :value) in reasons.entries) {
      expect(key, value);
    }
    // どれも違う値
    expect(reasons.keys.toSet(), hasLength(11));
  });

  group('時間切れ・端末の写真・通信の失敗', () {
    test('時間切れ（TimeoutException）→ もう一度・timeout', () {
      _expectRetry(
        TimeoutException('timed out', const Duration(seconds: 20)),
        OutboxFailureReason.timeout,
      );
    });

    test(
        '写真のコピーが無い（PathNotFoundException・FileSystemException）→ 送れなかった・photoMissing',
        () {
      _expectFailed(
        const PathNotFoundException(
          '/outbox/photos/p1.jpg',
          OSError('No such file or directory', 2),
          'Cannot open file',
        ),
        OutboxFailureReason.photoMissing,
      );
      _expectFailed(
        const FileSystemException('Cannot open file', '/outbox/photos/p1.jpg'),
        OutboxFailureReason.photoMissing,
      );
    });

    test('つながらない・接続が切れた・TLS の失敗 → もう一度・network', () {
      for (final error in <Object>[
        const SocketException(
          'Connection refused',
          osError: OSError('Connection refused', 61),
        ),
        const SocketException.closed(),
        const HandshakeException('Handshake error in client'),
        const CertificateException('CERTIFICATE_VERIFY_FAILED'),
        const TlsException('TLS error'),
        HttpException(
          'Connection closed before full header was received',
          uri: Uri.parse('http://127.0.0.1/rest/v1/weight_records'),
        ),
      ]) {
        _expectRetry(error, OutboxFailureReason.network);
      }
    });

    test(
        'http の ClientException（toString が ClientException で始まる）→ もう一度・network',
        () {
      // http 1.6.0 の IOClient: HttpException は ClientException に、SocketException は
      // SocketException でもある ClientException（'ClientException with SocketException: ...'）に包む
      for (final text in [
        'ClientException: Connection closed before full header was received, '
            'uri=http://127.0.0.1/rest/v1/weight_records',
        'ClientException with SocketException: Connection refused '
            '(OS Error: Connection refused, errno = 61), address = 127.0.0.1, '
            'port = 54321, uri=http://127.0.0.1:54321/rest/v1/weight_records',
      ]) {
        _expectRetry(_ClientExceptionLike(text), OutboxFailureReason.network);
      }
      expect(logs, isEmpty);
    });

    test('トークンの更新の通信の失敗（AuthRetryableFetchException）→ もう一度・network', () {
      // gotrue 2.18.0: 送れない（statusCode は null）・Auth の 5xx（statusCode は '5xx'）
      _expectRetry(
        AuthRetryableFetchException(
          message: 'ClientException: Connection closed before full header was '
              'received, uri=http://127.0.0.1/auth/v1/token',
        ),
        OutboxFailureReason.network,
      );
      _expectRetry(
        AuthRetryableFetchException(
            message: '<html>502</html>', statusCode: '502'),
        OutboxFailureReason.network,
      );
      expect(logs, isEmpty);
    });
  });

  group('PostgREST', () {
    test('42501 の日時の範囲の外 → 送れなかった・recordedAtOutOfRange', () {
      _expectFailed(
        _postgrest('42501', message: 'RECORDS_RECORDED_AT_OUT_OF_RANGE'),
        OutboxFailureReason.recordedAtOutOfRange,
      );
    });

    test('ほかの 42501（ガードの固定のコード・RLS の拒否）→ 送れなかった・rejected', () {
      for (final message in [
        'RECORDS_COLUMN_LOCKED',
        'new row violates row-level security policy for table "weight_records"',
        'permission denied for table weight_records',
      ]) {
        _expectFailed(
          _postgrest('42501', message: message),
          OutboxFailureReason.rejected,
        );
      }
    });

    test('PGRST116（編集で行が無い）→ 送れなかった・notFound', () {
      _expectFailed(
        _postgrest(
          'PGRST116',
          message: 'Cannot coerce the result to a single JSON object',
        ),
        OutboxFailureReason.notFound,
      );
    });

    test('PGRST3xx（JWT。期限切れは PGRST303、前の版は PGRST301）→ もう一度・auth', () {
      for (final code in ['PGRST301', 'PGRST302', 'PGRST303']) {
        _expectRetry(_postgrest(code), OutboxFailureReason.auth);
      }
    });

    test(
        'PGRST300（サーバーに JWT の鍵が無い）・PGRST0xx（DB へつながらない）・PGRSTX00 → もう一度・server',
        () {
      for (final code in [
        'PGRST300',
        'PGRST000',
        'PGRST001',
        'PGRST002',
        'PGRST003',
        'PGRSTX00',
      ]) {
        _expectRetry(_postgrest(code), OutboxFailureReason.server);
      }
    });

    test('ほかの PGRST1xx・2xx（要求・スキーマ）→ 送れなかった・invalid', () {
      for (final code in [
        'PGRST100',
        'PGRST102',
        'PGRST103',
        'PGRST105',
        'PGRST117',
        'PGRST200',
        'PGRST204',
        'PGRST205',
      ]) {
        _expectFailed(_postgrest(code), OutboxFailureReason.invalid);
      }
    });

    test('知らない PGRST のコード → もう一度・unknown（ログに出す）', () {
      for (final code in ['PGRST', 'PGRST999', 'PGRSTZ00']) {
        _expectRetry(_postgrest(code), OutboxFailureReason.unknown);
      }
      expect(logs, hasLength(3));
    });

    test('PostgREST が 5xx にする SQLSTATE → もう一度・server', () {
      for (final code in [
        '08006', // 接続の失敗
        '08001',
        '09000', // トリガーの例外
        '25006', // 読み取り専用のトランザクション（PostgREST は 405）
        '25P02',
        '2D000',
        '38000',
        '39000',
        '3B000',
        '40001', // 直列化の失敗
        '40P01', // デッドロック
        '53300', // 接続が多すぎる
        '53400',
        '54000',
        '55P03', // ロックを取れない
        '57014', // 文の時間切れ
        '57P01', // 管理者の停止
        '58030',
        'F0000',
        'HV000',
        'P0002',
        'XX000',
        '21000', // 副問い合わせの行数
        '42P17', // ポリシーの無限の再帰
      ]) {
        _expectRetry(_postgrest(code), OutboxFailureReason.server);
      }
      expect(logs, isEmpty);
    });

    test('PostgREST が 4xx にする SQLSTATE → 送れなかった・invalid', () {
      for (final code in [
        '23514', // チェック制約
        '23502', // NOT NULL
        '23503', // 外部キー
        '23505', // 主キー以外の重複（主キーの重複は insertOwnRecord が読み直して成功にする）
        '22P02', // 値の形
        '22003', // 数の範囲
        '22023',
        '42703', // 列が無い
        '42P01', // 表が無い
        '42883', // 関数が無い
        'P0001', // RAISE の既定
        '0A000',
        '28000',
      ]) {
        _expectFailed(_postgrest(code), OutboxFailureReason.invalid);
      }
    });

    test('本文に code が無い応答（code は HTTP の状態）は HTTP の状態で分ける', () {
      // postgrest 2.6.0: 本文が JSON でない（kong の 502 の HTML など）・JSON でも code が無い
      for (final code in ['500', '502', '503', '504', '520', '429', '423']) {
        _expectRetry(_postgrest(code), OutboxFailureReason.server);
      }
      _expectRetry(_postgrest('408'), OutboxFailureReason.timeout);
      _expectRetry(_postgrest('401'), OutboxFailureReason.auth);
      for (final code in ['400', '403', '404', '405', '406', '409', '413']) {
        _expectFailed(_postgrest(code), OutboxFailureReason.invalid);
      }
      expect(logs, isEmpty);
    });

    test('code が無い・形が違う・HTTP の 1xx〜3xx → もう一度・unknown（ログに出す）', () {
      for (final code in [null, '', 'oops', '302', '2300', '230001']) {
        _expectRetry(_postgrest(code), OutboxFailureReason.unknown);
      }
      expect(logs, hasLength(6));
      expect(logs.first, contains('[outbox]'));
    });
  });

  group('Storage', () {
    test('5xx・429・423（同じパスの書き込みが進行中）→ もう一度・server', () {
      for (final status in ['500', '502', '503', '504', '544', '429', '423']) {
        _expectRetry(_storage(status), OutboxFailureReason.server);
      }
    });

    test('408 → もう一度・timeout、401 → もう一度・auth', () {
      _expectRetry(_storage('408'), OutboxFailureReason.timeout);
      _expectRetry(_storage('401'), OutboxFailureReason.auth);
    });

    test('400・403 で本文が JWT のこと → もう一度・auth', () {
      for (final error in [
        // storage-api v1.79.36 の期限切れ（jose の文言のまま AccessDenied。HTTP は 400）
        _storage(
          '403',
          message: '"exp" claim timestamp check failed',
          error: 'Unauthorized',
        ),
        _storage('403',
            message: 'signature verification failed', error: 'Unauthorized'),
        _storage('403', message: 'Invalid Compact JWS', error: 'Unauthorized'),
        _storage('400', message: 'jwt expired'),
        _storage('400', message: 'invalid token', error: 'Invalid JWT'),
        _storage('400', message: 'error', error: 'InvalidJWT'),
      ]) {
        _expectRetry(error, OutboxFailureReason.auth);
      }
    });

    test('ほかの 4xx（RLS の拒否・大きさ・種類・バケットが無い・キーの形・重複でない 409）→ 送れなかった・photoRejected',
        () {
      for (final error in [
        _storage(
          '403',
          message: 'new row violates row-level security policy',
          error: 'Unauthorized',
        ),
        _storage(
          '413',
          message: 'The object exceeded the maximum allowed size',
          error: 'Payload too large',
        ),
        _storage(
          '415',
          message: 'mime type image/heic is not supported',
          error: 'invalid_mime_type',
        ),
        _storage('404', message: 'Bucket not found', error: 'Bucket not found'),
        _storage('400', message: 'Invalid key: a/b.jpg', error: 'InvalidKey'),
        _storage(
          '409',
          message: 'The resource is referenced',
          error: 'ResourceReferenced',
        ),
      ]) {
        _expectFailed(error, OutboxFailureReason.photoRejected);
      }
      expect(logs, isEmpty);
    });

    test('statusCode が数でない（無い・型の名前）・1xx〜3xx → もう一度・unknown（ログに出す）', () {
      for (final status in [null, '', 'ClientException', '302']) {
        _expectRetry(_storage(status), OutboxFailureReason.unknown);
      }
      expect(logs, hasLength(4));
    });
  });

  group('ほかの例外', () {
    test('ほかの AuthException → もう一度・auth（4xx はログに出す）', () {
      _expectRetry(
          const AuthException('Session expired.'), OutboxFailureReason.auth);
      _expectRetry(
        AuthUnknownException(
          message: 'Failed to decode error response',
          originalError: const FormatException('Unexpected character'),
        ),
        OutboxFailureReason.auth,
      );
      _expectRetry(const AuthException('x', statusCode: '503'),
          OutboxFailureReason.auth);
      expect(logs, isEmpty);

      _expectRetry(
        AuthApiException(
          'Invalid Refresh Token: Refresh Token Not Found',
          statusCode: '400',
          code: 'refresh_token_not_found',
        ),
        OutboxFailureReason.auth,
      );
      _expectRetry(AuthSessionMissingException(), OutboxFailureReason.auth);
      expect(logs, hasLength(2));
    });

    test('ArgumentError（送る前に分かる誤り。同じ内容では何度送っても通らない）→ 送れなかった・invalid', () {
      _expectFailed(
        ArgumentError.value(
          const {'source': 'manual'},
          'changes',
          'weight_records で直せない列があります: source',
        ),
        OutboxFailureReason.invalid,
      );
    });

    test('ほか（StateError・FormatException・型の誤り・キューの保存の失敗など）→ もう一度・unknown（ログに出す）',
        () {
      final errors = <Object>[
        StateError('bad state'),
        const FormatException('Unexpected character'),
        Exception('x'),
        const OutboxStorageException('保存できませんでした'),
        'a string',
      ];
      for (final error in errors) {
        _expectRetry(error, OutboxFailureReason.unknown);
      }
      expect(logs, hasLength(errors.length));
    });
  });
}
