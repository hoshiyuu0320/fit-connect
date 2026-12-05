import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fake_supabase_rest_server.dart';

/// SupabaseService.client（= Supabase.instance.client）を直接使う Repository を、
/// 偽サーバー（[FakeSupabaseRestServer]）へ向けて試すための準備。
///
/// 呼んだテストファイルに setUpAll / setUp / tearDownAll を登録する。Supabase.instance は
/// isolate（= テストファイル）ごとに1つなので、偽サーバーもファイルに1つ。受け取った
/// リクエストの記録は各テストの前に消す（応答は各テストで登録し直すこと）。
/// 戻り値は、その偽サーバーを返す関数（テストの中で呼ぶ）。
FakeSupabaseRestServer Function() setUpFakeSupabaseInstance() {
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

  setUp(() => server.requests.clear());

  tearDownAll(() async {
    await Supabase.instance.dispose();
    await server.close();
  });

  return () => server;
}
