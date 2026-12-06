import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show
        AuthClientOptions,
        AuthRetryableFetchException,
        PostgrestException,
        StorageException,
        SupabaseClient;

import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/services/storage_service.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';

// 送る係が受け取る例外の値を、本物の SupabaseClient（pubspec.lock の supabase 2.10.2・postgrest 2.6.0・
// storage_client 2.4.1・gotrue 2.18.0・http 1.6.0）で確かめ、classifyOutboxError の分け方を固定する。
// 相手は 127.0.0.1 の偽サーバー（dart:io の HttpServer）で、kong・PostgREST（ローカルの v16.4）・
// storage-api（v1.79.36）・GoTrue が返す形の応答を返す。書き込みとアップロードは、送る係が使う関数
// （insertOwnRecord・updateOwnRecordColumns・StorageService.uploadImageToPathWith）を通す

const _uid = '11111111-1111-4111-8111-111111111111';
const _clientId = '22222222-2222-2222-2222-222222222222';
const _recordId = '44444444-4444-4444-8444-444444444444';
const _table = 'weight_records';
const _anonKey = 'test-anon-key';

const _restPath = '/rest/v1/weight_records';
const _storagePath = '/storage/v1/object/message-photos/';
const _tokenPath = '/auth/v1/token';

/// すぐ応答が来る確認で待つ上限
const _timeout = Duration(seconds: 10);

/// 偽サーバーが受け取った 1 リクエスト
typedef _Request = ({String method, String path, String? authorization});

/// kong の前に立つ偽サーバー。パスの先頭で応答を決める（後で登録したものが先）
class _FakeServer {
  _FakeServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;
  final requests = <_Request>[];
  final _routes = <(String, Future<void> Function(HttpRequest))>[];

  static Future<_FakeServer> start() async =>
      _FakeServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  String get url => 'http://127.0.0.1:${_server.port}';

  /// [pathPrefix] で始まるパスに、状態 [status] と本文 [body] を返す
  void reply(
    String pathPrefix,
    int status,
    String body, {
    ContentType? contentType,
  }) {
    _routes.add((
      pathPrefix,
      (request) async {
        request.response
          ..persistentConnection = false
          ..statusCode = status
          ..headers.contentType = contentType ?? ContentType.json
          ..write(body);
        await request.response.close();
      },
    ));
  }

  void replyJson(String pathPrefix, int status, Object json) =>
      reply(pathPrefix, status, jsonEncode(json));

  /// [pathPrefix] で始まるパスは、要求を読んだあと、応答の前に接続を切る
  void hangUp(String pathPrefix) {
    _routes.add((
      pathPrefix,
      (request) async {
        final socket = await request.response.detachSocket(writeHeaders: false);
        socket.destroy();
      },
    ));
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    await request.drain<void>();
    requests.add((
      method: request.method,
      path: request.uri.path,
      authorization: request.headers.value(HttpHeaders.authorizationHeader),
    ));
    for (final (prefix, handler) in _routes.reversed) {
      if (request.uri.path.startsWith(prefix)) return handler(request);
    }
    request.response
      ..persistentConnection = false
      ..statusCode = HttpStatus.notFound;
    await request.response.close();
  }
}

/// [url] へ向けたクライアント。背面でトークンを更新させない（更新は送る前の _getAccessToken のものだけ）
SupabaseClient _clientFor(String url) => SupabaseClient(
      url,
      _anonKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

/// 待ち受けていないポートの URL
Future<String> _closedPortUrl() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return 'http://127.0.0.1:$port';
}

Future<void> _insert(
  SupabaseClient client, {
  Duration timeout = _timeout,
}) =>
    insertOwnRecord(
      client: client,
      table: _table,
      row: {
        'id': _recordId,
        'client_id': _clientId,
        'weight': 64.8,
        'source': 'manual',
      },
      timeout: timeout,
    );

Future<void> _upload(SupabaseClient client, File file) =>
    StorageService.uploadImageToPathWith(
      client.storage,
      file,
      '$_uid/p1.jpg',
      timeout: _timeout,
    );

/// [action] が投げた例外（投げなければテストを失敗にする）
Future<Object> _errorOf(Future<void> Function() action) async {
  try {
    await action();
  } catch (error) {
    return error;
  }
  fail('失敗せずに終わった');
}

String _base64UrlJson(Map<String, Object?> json) =>
    base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');

/// 1 時間前に期限が切れた JWT のセッション（setInitialSession に渡す JSON）
String _expiredSession() {
  final exp = DateTime.now()
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch ~/
      1000;
  final accessToken = [
    _base64UrlJson({'alg': 'HS256', 'typ': 'JWT'}),
    _base64UrlJson({'sub': _uid, 'role': 'authenticated', 'exp': exp}),
    'signature',
  ].join('.');
  return jsonEncode({
    'access_token': accessToken,
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': 'test-refresh-token',
    'user': {
      'id': _uid,
      'aud': 'authenticated',
      'role': 'authenticated',
      'created_at': '2026-12-01T00:00:00Z',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
    },
  });
}

void main() {
  late _FakeServer server;
  late SupabaseClient client;
  late Directory tempDir;

  setUp(() async {
    server = await _FakeServer.start();
    client = _clientFor(server.url);
    tempDir = Directory.systemTemp.createTempSync('outbox_outcome_client_');
  });

  tearDown(() async {
    await client.dispose();
    await server.close();
    tempDir.deleteSync(recursive: true);
  });

  File photo() => File('${tempDir.path}/p1.jpg')
    ..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);

  group('PostgREST（記録の書き込み）', () {
    test('つながらない → SocketException でもある ClientException → もう一度・network',
        () async {
      final closed = _clientFor(await _closedPortUrl());
      addTearDown(closed.dispose);

      final error = await _errorOf(() => _insert(closed));

      expect(error, isA<SocketException>());
      expect(
          error.toString(), startsWith('ClientException with SocketException'));
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.network, error: error),
      );
    });

    test('応答の前に接続が切れた → ClientException（SocketException ではない）→ もう一度・network',
        () async {
      server.hangUp(_restPath);

      final error = await _errorOf(() => _insert(client));

      expect(error, isNot(isA<SocketException>()));
      expect(error, isNot(isA<PostgrestException>()));
      expect(
        error.toString(),
        startsWith(
            'ClientException: Connection closed before full header was received'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.network, error: error),
      );
    });

    test(
        'kong の 502（本文が HTML）→ code が HTTP の状態の PostgrestException → もう一度・server',
        () async {
      server.reply(
        _restPath,
        502,
        '<html><body><h1>502 Bad Gateway</h1></body></html>',
        contentType: ContentType.html,
      );

      final error = await _errorOf(() => _insert(client));

      expect(
        error,
        isA<PostgrestException>()
            .having((e) => e.code, 'code', '502')
            .having((e) => e.message, 'message', contains('502 Bad Gateway'))
            .having((e) => e.details, 'details', 'Bad Gateway'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error),
      );
    });

    test('kong の 503（JSON で code が無い）→ code は HTTP の状態 → もう一度・server',
        () async {
      server.replyJson(_restPath, 503, {'message': 'name resolution failed'});

      final error = await _errorOf(() => _insert(client));

      expect(
        error,
        isA<PostgrestException>()
            .having((e) => e.code, 'code', '503')
            .having((e) => e.message, 'message', 'name resolution failed'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error),
      );
    });

    test('JWT の期限切れ（401・PGRST303）→ もう一度・auth', () async {
      server.replyJson(_restPath, 401, {
        'code': 'PGRST303',
        'details': null,
        'hint': null,
        'message': 'JWT expired',
      });

      final error = await _errorOf(() => _insert(client));

      expect(error,
          isA<PostgrestException>().having((e) => e.code, 'code', 'PGRST303'));
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.auth, error: error),
      );
    });

    test('編集で行が無い（406・PGRST116）→ 送れなかった・notFound', () async {
      server.replyJson(_restPath, 406, {
        'code': 'PGRST116',
        'details': 'The result contains 0 rows',
        'hint': null,
        'message': 'Cannot coerce the result to a single JSON object',
      });

      final error = await _errorOf(
        () => updateOwnRecordColumns(
          client: client,
          table: _table,
          id: _recordId,
          changes: {'weight': 64.5},
          timeout: _timeout,
        ),
      );

      expect(server.requests.single.method, 'PATCH');
      expect(error,
          isA<PostgrestException>().having((e) => e.code, 'code', 'PGRST116'));
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.failed(OutboxFailureReason.notFound, error: error),
      );
    });

    test('ガードの拒否（403・42501・日時の範囲の外）→ 送れなかった・recordedAtOutOfRange', () async {
      server.replyJson(_restPath, 403, {
        'code': '42501',
        'details': 'table=weight_records',
        'hint': null,
        'message': 'RECORDS_RECORDED_AT_OUT_OF_RANGE',
      });

      final error = await _errorOf(() => _insert(client));

      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.failed(
          OutboxFailureReason.recordedAtOutOfRange,
          error: error,
        ),
      );
    });

    test('チェック制約（400・23514）→ 送れなかった・invalid', () async {
      server.replyJson(_restPath, 400, {
        'code': '23514',
        'details': null,
        'hint': null,
        'message': 'new row for relation "weight_records" violates check '
            'constraint "weight_records_weight_check"',
      });

      final error = await _errorOf(() => _insert(client));

      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.failed(OutboxFailureReason.invalid, error: error),
      );
    });

    test('文の時間切れ（500・57014）→ もう一度・server', () async {
      server.replyJson(_restPath, 500, {
        'code': '57014',
        'details': null,
        'hint': null,
        'message': 'canceling statement due to statement timeout',
      });

      final error = await _errorOf(() => _insert(client));

      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error),
      );
    });
  });

  group('Storage（写真を上げる）', () {
    test('つながらない → SocketException でもある ClientException → もう一度・network',
        () async {
      final closed = _clientFor(await _closedPortUrl());
      addTearDown(closed.dispose);

      final error = await _errorOf(() => _upload(closed, photo()));

      expect(error, isA<SocketException>());
      expect(
          error.toString(), startsWith('ClientException with SocketException'));
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.network, error: error),
      );
    });

    test(
        'kong の 502（本文が HTML）→ statusCode が HTTP の状態の StorageException → もう一度・server',
        () async {
      server.reply(
        _storagePath,
        502,
        '<html><body><h1>502 Bad Gateway</h1></body></html>',
        contentType: ContentType.html,
      );

      final error = await _errorOf(() => _upload(client, photo()));

      expect(server.requests.single.method, 'POST');
      expect(server.requests.single.path, '$_storagePath$_uid/p1.jpg');
      expect(
        error,
        isA<StorageException>()
            .having((e) => e.statusCode, 'statusCode', '502'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error),
      );
    });

    test('JWT の期限切れ（HTTP 400、本文の statusCode は 403）→ もう一度・auth', () async {
      server.replyJson(_storagePath, 400, {
        'statusCode': '403',
        'error': 'Unauthorized',
        'message': '"exp" claim timestamp check failed',
      });

      final error = await _errorOf(() => _upload(client, photo()));

      expect(
        error,
        isA<StorageException>()
            .having((e) => e.statusCode, 'statusCode', '403')
            .having((e) => e.error, 'error', 'Unauthorized'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.auth, error: error),
      );
    });

    test('RLS の拒否（HTTP 400、本文の statusCode は 403）→ 送れなかった・photoRejected',
        () async {
      server.replyJson(_storagePath, 400, {
        'statusCode': '403',
        'error': 'Unauthorized',
        'message': 'new row violates row-level security policy',
      });

      final error = await _errorOf(() => _upload(client, photo()));

      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.failed(
          OutboxFailureReason.photoRejected,
          error: error,
        ),
      );
    });

    test('同じパスの書き込みが進行中（HTTP 400、本文の statusCode は 423）→ もう一度・server', () async {
      server.replyJson(_storagePath, 400, {
        'statusCode': '423',
        'error': 'ResourceLocked',
        'message': 'The resource is locked',
      });

      final error = await _errorOf(() => _upload(client, photo()));

      expect(
        error,
        isA<StorageException>()
            .having((e) => e.statusCode, 'statusCode', '423'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error),
      );
    });

    test(
        'kong の 429（JSON で statusCode が無い）→ statusCode は HTTP の状態 → もう一度・server',
        () async {
      server.replyJson(_storagePath, 429, {
        'message': 'API rate limit exceeded',
      });

      final error = await _errorOf(() => _upload(client, photo()));

      expect(
        error,
        isA<StorageException>()
            .having((e) => e.statusCode, 'statusCode', '429'),
      );
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.retry(OutboxFailureReason.server, error: error),
      );
    });

    test('写真のコピーが無い → 送らずに PathNotFoundException → 送れなかった・photoMissing',
        () async {
      final error = await _errorOf(
        () => _upload(client, File('${tempDir.path}/missing.jpg')),
      );

      expect(server.requests, isEmpty);
      expect(error, isA<PathNotFoundException>());
      expect(
        classifyOutboxError(error),
        OutboxAttemptOutcome.failed(
          OutboxFailureReason.photoMissing,
          error: error,
        ),
      );
    });
  });

  group('トークンの更新（送る前の _getAccessToken）', () {
    test(
      '期限の切れた JWT で、更新が通信の失敗 → gotrue が送り直したあと AuthRetryableFetchException'
      '（PostgREST へは送らない。記録の書き込みの 20 秒より先に終わる）→ もう一度・network',
      () async {
        server.hangUp(_tokenPath);
        await client.auth.setInitialSession(_expiredSession());

        final stopwatch = Stopwatch()..start();
        final error =
            await _errorOf(() => _insert(client, timeout: recordWriteTimeout));
        stopwatch.stop();

        expect(
          error,
          isA<AuthRetryableFetchException>()
              .having((e) => e.statusCode, 'statusCode', isNull)
              .having(
                  (e) => e.message, 'message', startsWith('ClientException')),
        );
        // gotrue が送り直した（すぐ失敗するなら 6 回・約 12.4 秒。手元では 6 回・12.47 秒）
        final paths = server.requests.map((r) => r.path).toList();
        expect(paths, everyElement(_tokenPath));
        expect(paths.length, greaterThan(1));
        expect(stopwatch.elapsed, greaterThan(const Duration(seconds: 5)));
        expect(stopwatch.elapsed, lessThan(recordWriteTimeout));
        // 通信の失敗ではセッションを消さない（次の回にまた更新する）
        expect(client.auth.currentSession, isNotNull);
        expect(
          classifyOutboxError(error),
          OutboxAttemptOutcome.retry(OutboxFailureReason.network, error: error),
        );
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      '更新が拒まれた（400）→ セッションが消え、例外にならずに anon のキーで送られる'
      '（RLS の 42501 → 送れなかった・rejected。分け方では見分けられない）',
      () async {
        server.replyJson(_tokenPath, 400, {
          'code': 'refresh_token_not_found',
          'error_code': 'refresh_token_not_found',
          'message': 'Invalid Refresh Token: Refresh Token Not Found',
        });
        server.replyJson(_restPath, 403, {
          'code': '42501',
          'details': null,
          'hint': null,
          'message': 'new row violates row-level security policy for table '
              '"weight_records"',
        });
        await client.auth.setInitialSession(_expiredSession());

        final error = await _errorOf(() => _insert(client));

        expect(
          server.requests.map((r) => r.path).toList(),
          [_tokenPath, _restPath],
        );
        expect(server.requests.last.authorization, 'Bearer $_anonKey');
        expect(client.auth.currentSession, isNull);
        expect(
          classifyOutboxError(error),
          OutboxAttemptOutcome.failed(
            OutboxFailureReason.rejected,
            error: error,
          ),
        );
      },
    );
  });
}
