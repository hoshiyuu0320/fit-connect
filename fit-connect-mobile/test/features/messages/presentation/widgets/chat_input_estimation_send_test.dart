import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/chat_input.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/quick_action_bar.dart';
import 'package:fit_connect_mobile/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

import '../../../../shared/fake_supabase_rest_server.dart';

const _estimatePath = '/functions/v1/estimate-meal-nutrition';

/// 推定（Edge Function estimate-meal-nutrition）の応答
const _estimation = {
  'foods': [
    {
      'name': '鶏むね肉のグリル',
      'calories': 320,
      'protein_g': 30,
      'fat_g': 10,
      'carbs_g': 4,
    },
    {'name': 'ごはん', 'calories': 280, 'protein_g': 4, 'fat_g': 1, 'carbs_g': 62},
    {'name': 'サラダ', 'calories': 40, 'protein_g': 2, 'fat_g': 3, 'carbs_g': 5},
  ],
  'totals': {'calories': 640, 'protein_g': 38, 'fat_g': 18, 'carbs_g': 82},
};

/// 食事のフォームの推定つきの送信（「この内容で送信」）が失敗したとき、推定の確認（直した値）を残すテスト。
///
/// 推定は MealEstimationApi（SupabaseService.client の functions）を通るので、Supabase を偽サーバー
/// （FakeSupabaseRestServer）へ向けて初期化し、推定の応答を返させる。推定の通信は本物（127.0.0.1）なので、
/// testWidgets の偽の時計の中では進まない。runAsync で実際のイベントループを回して進める
void main() {
  late FakeSupabaseRestServer server;

  setUpAll(() async {
    // TestWidgetsFlutterBinding は HTTP をすべて 400 にする（HttpOverrides.global）。
    // 偽サーバー（127.0.0.1）へは本物の通信で届ける（外れるのは、このファイルの isolate だけ）
    HttpOverrides.global = null;
    server = await FakeSupabaseRestServer.start();
    server.respond(_estimatePath, _estimation, method: 'POST');
    SharedPreferences.setMockInitialValues({});
    // セッションなし・自動更新なし（auth は通信しない）。
    // ディープリンクの監視（app_links）も止める。テストにはプラグインが無く、監視を始めると
    // MissingPluginException が後から届き、runAsync でイベントループを回している最中のテストを落とす
    await Supabase.initialize(
      url: server.url,
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        localStorage: EmptyLocalStorage(),
        detectSessionInUri: false,
      ),
    );
  });

  tearDownAll(() async {
    await Supabase.instance.dispose();
    await server.close();
  });

  Future<void> pump(WidgetTester tester,
      {required ChatSendCallback onSend}) async {
    tester.view.physicalSize = const Size(390, 1000) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          aiFeaturesEnabledProvider.overrideWith((ref) async => true),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Column(
              children: [
                const Spacer(),
                ChatInput(onSend: onSend, userId: 'user-1'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 推定が返って確認の画面になるまで、実際のイベントループ（通信・JSON の isolate）と偽の時計を交互に進める
  Future<void> waitForConfirm(WidgetTester tester) async {
    for (var i = 0; i < 200; i++) {
      if (find.text('推定結果を確認').evaluate().isNotEmpty) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  /// 食事のフォームを開き、内容を入れて推定し、カロリーを 640 → 700 に直す
  Future<void> estimateAndEdit(WidgetTester tester) async {
    await tester.tap(find.descendant(
        of: find.byType(QuickActionBar), matching: find.text('食事')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, '食事内容やコメントを入力'), '鶏むね肉のグリル定食');
    await tester.pump();
    await tester.tap(find.text('推定する'));
    await waitForConfirm(tester);
    expect(find.text('推定結果を確認'), findsOneWidget);

    await tester.tap(find.text('修正'));
    await tester.pumpAndSettle();
    // 4 つの入力欄（カロリー・たんぱく質・脂質・炭水化物）の先頭がカロリー
    await tester.enterText(find.byType(TextField).first, '700');
    await tester.pump();
    await tester.tap(find.text('完了'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('700kcal'), findsOneWidget);
  }

  testWidgets('推定つきの送信が失敗しても、推定の確認と直した値を残す。送り直すと同じ id で、送れたらフォームを閉じる',
      (tester) async {
    final ids = <String>[];
    final metadata = <Map<String, dynamic>?>[];
    final texts = <String>[];
    var fail = true;
    Completer<void>? response;
    await pump(
      tester,
      onSend: (text, images, replyTo, meta, messageId) async {
        ids.add(messageId);
        metadata.add(meta);
        texts.add(text);
        final pending = response;
        if (pending != null) await pending.future;
        if (fail) throw TimeoutException('no response');
      },
    );
    await estimateAndEdit(tester);

    // 1 回目: 送れない
    await tester.tap(find.text('この内容で送信'));
    await tester.pumpAndSettle();

    // 区分（朝食など）は今の時刻で決まるので、タグの形と内容だけ確かめる
    expect(texts.single, startsWith('#食事:'));
    expect(texts.single, endsWith(' 鶏むね肉のグリル定食'));
    expect((metadata.single!['meal_estimation'] as Map)['calories'], 700);
    // 知らせはスナックバーでなく、記録フォームのカードと入力行のあいだに 1 つ
    expect(find.byType(SnackBar), findsNothing);
    final notice = find.ancestor(
      of: find.text(ChatInput.sendFailedMessage),
      matching: find.byType(FcInlineNotice),
    );
    expect(notice, findsOneWidget);
    expect(tester.getRect(notice).top,
        greaterThanOrEqualTo(tester.getRect(find.text('この内容で送信')).bottom));
    expect(tester.getRect(notice).bottom,
        lessThanOrEqualTo(tester.getRect(find.bySemanticsLabel('送信')).top));
    // 推定の確認は閉じず、直した値（700 kcal）もそのまま。送信ボタンは押せる状態に戻る
    expect(find.text('推定結果を確認'), findsOneWidget);
    expect(find.bySemanticsLabel('700kcal'), findsOneWidget);
    expect(find.text('この内容で送信'), findsOneWidget);
    expect(find.byType(QuickActionBar), findsNothing);

    // 2 回目: 応答を待つあいだは、フォームの送信も入力行の送信も処理中。「戻る」で推定を捨てられない
    fail = false;
    response = Completer<void>();
    await tester.tap(find.text('この内容で送信'));
    await tester.pump();
    expect(find.text('送信しています…'), findsOneWidget);
    expect(find.bySemanticsLabel('送信しています'), findsOneWidget);
    expect(find.bySemanticsLabel('送信'), findsNothing);
    await tester.tap(find.text('戻る'), warnIfMissed: false);
    await tester.pump();
    expect(find.text('推定結果を確認'), findsOneWidget);

    response.complete();
    await tester.pumpAndSettle();

    // 同じ内容の送り直しなので同じ id。送れたのでフォームを閉じて会話の入力に戻る
    expect(ids, hasLength(2));
    expect(ids[1], ids[0]);
    expect(find.text('推定結果を確認'), findsNothing);
    expect(find.byType(QuickActionBar), findsOneWidget);
    // 送れたので知らせも消える
    expect(find.byType(FcInlineNotice), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('送れなかったあとに推定の値を直して送ると、別のメッセージとして新しい id', (tester) async {
    final ids = <String>[];
    await pump(
      tester,
      onSend: (text, images, replyTo, meta, messageId) async {
        ids.add(messageId);
        throw TimeoutException('no response');
      },
    );
    await estimateAndEdit(tester);
    await tester.tap(find.text('この内容で送信'));
    await tester.pumpAndSettle();

    // カロリーを 700 → 650 に直して送り直す
    await tester.tap(find.text('修正'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '650');
    await tester.pump();
    await tester.tap(find.text('完了'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('この内容で送信'));
    await tester.pumpAndSettle();

    expect(ids, hasLength(2));
    expect(ids[1], isNot(ids[0]));
  });

  testWidgets('送れなかったあと、「戻る」では知らせを残し、記録フォームを閉じたら知らせも消す', (tester) async {
    await pump(
      tester,
      onSend: (text, images, replyTo, meta, messageId) async =>
          throw TimeoutException('no response'),
    );
    await estimateAndEdit(tester);
    await tester.tap(find.text('この内容で送信'));
    await tester.pumpAndSettle();
    expect(find.byType(FcInlineNotice), findsOneWidget);

    // 「戻る」: フォームの入力は残っているので、知らせも残す
    await tester.tap(find.text('戻る'));
    await tester.pumpAndSettle();
    expect(find.text('食事を記録'), findsOneWidget);
    expect(find.byType(FcInlineNotice), findsOneWidget);

    // フォームの×: フォームの中身が消えるので、「入力はそのまま残しています」の知らせも消す
    await tester.tap(find.byType(FcCloseButton));
    await tester.pumpAndSettle();
    expect(find.text('食事を記録'), findsNothing);
    expect(find.byType(FcInlineNotice), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
}
