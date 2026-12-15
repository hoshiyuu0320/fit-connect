import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

/// 偽サーバーが受け取った1リクエスト
class RecordedRequest {
  RecordedRequest(this.method, this.uri, this.body);

  final String method;
  final Uri uri;

  /// JSON ボディ（GET など本文なしは null）
  final Object? body;

  String get path => uri.path;
  Map<String, String> get query => uri.queryParameters;
}

/// PostgREST を模した偽サーバー（dart:io の HttpServer。127.0.0.1 の空きポートで待ち受ける）。
///
/// Repository に本物の SupabaseClient（[client]）を渡し、組み立てられた HTTP リクエスト
/// （RPC の引数名・フィルタ・並び順・件数）と、応答に対する Repository の振る舞いを検証するために使う。
/// パス（'/rest/v1/rpc/get_my_sessions' など）ごとに応答（ステータス + JSON）を [respond] で登録する。
/// 同じパスでメソッドごとに応答を変えるときは `method` を付ける（'POST' の INSERT と 'GET' の読み戻しなど。
/// メソッド付きの登録を先に探す）。[hang] で登録したパスには応答しない（時間切れの確認用）。
/// 未登録のパスには 404（関数・テーブルなし）を返す。
class FakeSupabaseRestServer {
  FakeSupabaseRestServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;

  /// 受け取った順のリクエスト
  final requests = <RecordedRequest>[];

  final _responses = <String, ({int status, Object? json})>{};

  /// 応答しないパス（キーは [_key]）
  final _hanging = <String>{};

  static Future<FakeSupabaseRestServer> start() async =>
      FakeSupabaseRestServer._(
          await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  static String _key(String path, String? method) =>
      method == null ? path : '${method.toUpperCase()} $path';

  /// [path] への応答を登録する（同じパス・メソッドは上書き）。[method] を付けるとそのメソッドだけ
  void respond(String path, Object? json, {int status = 200, String? method}) {
    final key = _key(path, method);
    _hanging.remove(key);
    _responses[key] = (status: status, json: json);
  }

  /// [path] へのリクエストに応答しない（接続は [close] まで開いたまま。クライアントの時間切れを確かめる）
  void hang(String path, {String? method}) {
    final key = _key(path, method);
    _responses.remove(key);
    _hanging.add(key);
  }

  /// このサーバーの URL（'http://127.0.0.1:<ポート>'）。
  /// SupabaseService.client を使うコードは、Supabase.initialize の url に渡してこのサーバーへ向ける
  /// （TestWidgetsFlutterBinding の下では、HTTP を 400 にする HttpOverrides.global を外すこと）
  String get url => 'http://127.0.0.1:${_server.port}';

  /// このサーバーへ向けた SupabaseClient（使い終わったら dispose すること）
  SupabaseClient client() => SupabaseClient(url, 'test-anon-key');

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final text = await utf8.decoder.bind(request).join();
    requests.add(RecordedRequest(
      request.method,
      request.uri,
      text.isEmpty ? null : jsonDecode(text),
    ));

    final path = request.uri.path;
    final methodKey = _key(path, request.method);
    if (_hanging.contains(methodKey) ||
        (!_responses.containsKey(methodKey) && _hanging.contains(path))) {
      return;
    }

    final response = _responses[methodKey] ??
        _responses[path] ??
        (
          status: 404,
          json: {
            'code': 'PGRST202',
            'message': 'not registered in FakeSupabaseRestServer',
          },
        );
    request.response
      // 接続を使い回させない（Connection: close）。クライアントが接続を待機させると、
      // testWidgets の偽の時計の中に待機の Timer（15 秒）が残り、テストの終わりに失敗する
      ..persistentConnection = false
      ..statusCode = response.status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(response.json));
    await request.response.close();
  }
}
