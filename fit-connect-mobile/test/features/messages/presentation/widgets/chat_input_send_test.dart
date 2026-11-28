import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/chat_input.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/quick_action_bar.dart';
import 'package:fit_connect_mobile/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 1×1 の PNG（写真のタイルが読む本物のファイルにする）
const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0x7A, 0x5E, 0xAB, 0x3F, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

/// UUID v4 の形
final _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

late Directory _photoDir;

/// 写真 [n]（photo-n.png）
File _photo(int n) => File('${_photoDir.path}/photo-$n.png');

String _name(File file) => file.uri.pathSegments.last;

/// 偽のアップロード: 写真ごとに 'user-1/photo-n.png' を返す。[failing] に名前がある写真は上がらない（null）
class _FakeUploader {
  final calls = <List<String>>[];
  final failing = <String>{};

  Future<List<String?>> call(List<File> files, String userId) async {
    calls.add([for (final file in files) _name(file)]);
    return [
      for (final file in files)
        failing.contains(_name(file)) ? null : '$userId/${_name(file)}',
    ];
  }
}

/// onSend に渡ったもの
typedef _Sent = ({
  String text,
  List<String>? images,
  String? replyTo,
  Map<String, dynamic>? metadata,
  String messageId,
});

/// 入力エリアの送信（送れなかったときに下書きを残す・送信中は重ねない・同じ下書きは同じ id）
Future<void> _pump(
  WidgetTester tester, {
  required ChatSendCallback onSend,
  _FakeUploader? uploader,
  List<File> pickable = const [],
  String? replyToContent,
  String? editingMessageId,
  String? editingMessageContent,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(390, 844) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final toPick = [...pickable];
  final upload = uploader ?? _FakeUploader();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        aiFeaturesEnabledProvider.overrideWith((ref) async => false),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Column(
            children: [
              const Spacer(),
              ChatInput(
                onSend: onSend,
                userId: 'user-1',
                replyToMessageId: replyToContent == null ? null : 'm1',
                replyToContent: replyToContent,
                replyToSenderName: replyToContent == null ? null : '田中トレーナー',
                onCancelReply: () {},
                editingMessageId: editingMessageId,
                editingMessageContent: editingMessageContent,
                onCancelEdit: () {},
                pickImage: (_) async =>
                    toPick.isEmpty ? null : toPick.removeAt(0),
                uploadImages: upload.call,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _inputText(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField)).controller!.text;

Finder get _sendButton => find.bySemanticsLabel('送信');
Finder get _sending => find.bySemanticsLabel('送信しています');

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump();
}

/// 写真を 1 枚選ぶ（入力行の「写真を添付」）
Future<void> _addPhoto(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('写真を添付'));
  await tester.pump();
}

int _photoCount(WidgetTester tester) => find
    .byWidgetPredicate((w) =>
        w is Semantics && (w.properties.label ?? '').startsWith('選んだ写真 '))
    .evaluate()
    .length;

/// 入力行の上に出る、送れなかったときの知らせ（[message] の文言のもの）
Finder _notice(String message) => find.ancestor(
      of: find.text(message),
      matching: find.byType(FcInlineNotice),
    );

/// 送れなかったときの知らせが [message] の 1 つだけ出ていて、スナックバーは出ていない
void _expectOnlyNotice(String message) {
  expect(find.byType(FcInlineNotice), findsOneWidget);
  expect(_notice(message), findsOneWidget);
  expect(find.byType(SnackBar), findsNothing);
}

/// 送れなかったときの知らせが出ていない（スナックバーも出ていない）
void _expectNoNotice() {
  expect(find.byType(FcInlineNotice), findsNothing);
  expect(find.byType(SnackBar), findsNothing);
}

void main() {
  setUpAll(() {
    _photoDir = Directory.systemTemp.createTempSync('chat_input_send_test');
    for (var n = 1; n <= 3; n++) {
      _photo(n).writeAsBytesSync(_png);
    }
  });

  tearDownAll(() => _photoDir.deleteSync(recursive: true));

  group('送れなかったとき', () {
    testWidgets('本文を残し、入力行の上に知らせを 1 つ出す（スナックバーは出さない・生の例外は出さない）',
        (tester) async {
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw Exception('PostgrestException(message: boom)'),
      );
      await _type(tester, '今日は 30 分歩きました');

      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(_inputText(tester), '今日は 30 分歩きました');
      _expectOnlyNotice(ChatInput.sendFailedMessage);
      expect(find.textContaining('boom'), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
      // 送り直せる（送信ボタンは押せる状態に戻る）
      expect(_sending, findsNothing);
      expect(_sendButton, findsOneWidget);
    });

    testWidgets('写真付きでも、本文と写真をすべて残す', (tester) async {
      final sent = <_Sent>[];
      await _pump(
        tester,
        pickable: [_photo(1), _photo(2)],
        onSend: (text, images, replyTo, metadata, messageId) async {
          sent.add((
            text: text,
            images: images,
            replyTo: replyTo,
            metadata: metadata,
            messageId: messageId,
          ));
          throw TimeoutException('no response');
        },
      );
      await _addPhoto(tester);
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');
      expect(_photoCount(tester), 2);

      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      // 写真は 2 枚とも上がって送られようとした
      expect(sent.single.images, ['user-1/photo-1.png', 'user-1/photo-2.png']);
      expect(_inputText(tester), '朝ごはん');
      expect(_photoCount(tester), 2);
      _expectOnlyNotice(ChatInput.sendFailedMessage);
    });

    testWidgets('タグを選んだあとの入力例も残す（タグ＋写真で送ったとき）', (tester) async {
      await _pump(
        tester,
        pickable: [_photo(1)],
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw Exception('network'),
      );
      await _type(tester, '#食');
      await tester.pumpAndSettle();
      await tester.tap(find.text('#食事:昼食'));
      await tester.pumpAndSettle();
      await _addPhoto(tester);
      expect(find.textContaining('例: '), findsOneWidget);

      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(_inputText(tester), '#食事:昼食 ');
      expect(find.textContaining('例: '), findsOneWidget);
      expect(_photoCount(tester), 1);
    });

    testWidgets('返信中に送れなくても、返信先のバナーを残す（やめる操作を呼ばない）', (tester) async {
      var cancelled = 0;
      tester.view.physicalSize = const Size(390, 844) * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            aiFeaturesEnabledProvider.overrideWith((ref) async => false),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: Column(
                children: [
                  const Spacer(),
                  ChatInput(
                    onSend:
                        (text, images, replyTo, metadata, messageId) async =>
                            throw Exception('network'),
                    userId: 'user-1',
                    replyToMessageId: 'm1',
                    replyToContent: 'お疲れさまでした。',
                    replyToSenderName: '田中トレーナー',
                    onCancelReply: () => cancelled++,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _type(tester, 'ありがとうございます');

      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(cancelled, 0);
      expect(find.text('田中トレーナーに返信'), findsOneWidget);
      expect(_inputText(tester), 'ありがとうございます');
    });

    testWidgets('編集の保存に失敗したら、編集中の本文を残す（知らせは編集の文言）', (tester) async {
      await _pump(
        tester,
        editingMessageId: 'm9',
        editingMessageContent: '訂正前の本文',
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw TimeoutException('no response'),
      );
      await _type(tester, '訂正後の本文');

      await tester.tap(find.bySemanticsLabel('編集を保存'));
      await tester.pumpAndSettle();

      expect(_inputText(tester), '訂正後の本文');
      expect(find.text('メッセージを編集中'), findsOneWidget);
      _expectOnlyNotice(ChatInput.editFailedMessage);
      expect(find.text(ChatInput.sendFailedMessage), findsNothing);
    });
  });

  group('送信中', () {
    testWidgets('送信ボタンは処理中の表示になり、本文・写真・クイック操作は変えられない', (tester) async {
      final response = Completer<void>();
      await _pump(
        tester,
        pickable: [_photo(1), _photo(2)],
        onSend: (text, images, replyTo, metadata, messageId) => response.future,
      );
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');

      await tester.tap(_sendButton);
      await tester.pump();

      // 送信ボタンは処理中の表示（押せるボタンは無い）
      expect(_sending, findsOneWidget);
      expect(_sendButton, findsNothing);
      // 写真の添付は押せない
      final camera = tester.widget<FcIconButton>(
          find.widgetWithIcon(FcIconButton, LucideIcons.camera));
      expect(camera.onPressed, isNull);
      // 本文は変わらない。キーボードは閉じない（フォーカスは入力欄のまま。文字の変更だけを止める）
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isTrue);
      await tester.enterText(find.byType(TextField), '書き換え');
      await tester.pump();
      expect(_inputText(tester), '朝ごはん');
      expect(field.focusNode!.hasFocus, isTrue);
      // 写真は外せない
      await tester.tap(find.bySemanticsLabel('写真 1 を削除'), warnIfMissed: false);
      await tester.pump();
      expect(_photoCount(tester), 1);
      // 記録フォームは開かない
      await tester.tap(
        find.descendant(
            of: find.byType(QuickActionBar), matching: find.text('体重')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(find.text('体重を記録'), findsNothing);

      response.complete();
      await tester.pumpAndSettle();
      expect(_sending, findsNothing);
      expect(_inputText(tester), '');
    });

    testWidgets('連打しても onSend は 1 回だけ', (tester) async {
      final response = Completer<void>();
      var calls = 0;
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) {
          calls++;
          return response.future;
        },
      );
      await _type(tester, 'こんにちは');

      // 同じフレームのうちに 2 回押す
      await tester.tap(_sendButton);
      await tester.tap(_sendButton, warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);
      // 処理中の表示を押しても送らない
      await tester.tap(_sending, warnIfMissed: false);
      await tester.pump();
      expect(calls, 1);

      response.complete();
      await tester.pumpAndSettle();
      expect(calls, 1);
    });
  });

  group('送り直し', () {
    testWidgets('送れなかった下書きをそのまま送り直すと、同じ id を使う。送れたら次は新しい id', (tester) async {
      final ids = <String>[];
      var fail = true;
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async {
          ids.add(messageId);
          if (fail) throw TimeoutException('no response');
        },
      );
      await _type(tester, 'こんにちは');

      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      fail = false;
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(ids, hasLength(2));
      expect(ids[0], matches(_uuidV4));
      expect(ids[1], ids[0]);
      expect(_inputText(tester), '');

      // 送れたあとの次のメッセージは、同じ本文でも別のメッセージ
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      expect(ids, hasLength(3));
      expect(ids[2], matches(_uuidV4));
      expect(ids[2], isNot(ids[0]));
    });

    testWidgets('送れなかったあとに本文を直したら、新しい id にする', (tester) async {
      final ids = <String>[];
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async {
          ids.add(messageId);
          throw TimeoutException('no response');
        },
      );
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      await _type(tester, 'こんにちは。よろしくお願いします');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(ids, hasLength(2));
      expect(ids[1], isNot(ids[0]));
    });

    testWidgets('送れなかったあとに写真を足したら、新しい id にする', (tester) async {
      final ids = <String>[];
      await _pump(
        tester,
        pickable: [_photo(1), _photo(2)],
        onSend: (text, images, replyTo, metadata, messageId) async {
          ids.add(messageId);
          throw TimeoutException('no response');
        },
      );
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      await _addPhoto(tester);
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(ids, hasLength(2));
      expect(ids[1], isNot(ids[0]));
    });

    testWidgets('写真の一部が上がらなければ送らない。本文と写真を残し、送り直しでは上がらなかった写真だけを上げる',
        (tester) async {
      final uploader = _FakeUploader()..failing.add('photo-2.png');
      final sent = <_Sent>[];
      await _pump(
        tester,
        uploader: uploader,
        pickable: [_photo(1), _photo(2)],
        onSend: (text, images, replyTo, metadata, messageId) async {
          sent.add((
            text: text,
            images: images,
            replyTo: replyTo,
            metadata: metadata,
            messageId: messageId,
          ));
        },
      );
      await _addPhoto(tester);
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');

      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      // 1 枚欠けたまま送らない（黙って落とさない）
      expect(sent, isEmpty);
      _expectOnlyNotice(ChatInput.photoFailedMessage);
      expect(_inputText(tester), '朝ごはん');
      expect(_photoCount(tester), 2);
      expect(uploader.calls, [
        ['photo-1.png', 'photo-2.png'],
      ]);

      uploader.failing.clear();
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      // 上がった 1 枚目は上げ直さず、2 枚目だけを上げて、写真の順のまま送る
      expect(uploader.calls, [
        ['photo-1.png', 'photo-2.png'],
        ['photo-2.png'],
      ]);
      expect(sent.single.images, ['user-1/photo-1.png', 'user-1/photo-2.png']);
      expect(_inputText(tester), '');
      expect(_photoCount(tester), 0);
    });

    testWidgets('写真付きで送れなかったあとの送り直しは、写真を上げ直さず同じ id で送る', (tester) async {
      final uploader = _FakeUploader();
      final sent = <_Sent>[];
      var fail = true;
      await _pump(
        tester,
        uploader: uploader,
        pickable: [_photo(1)],
        onSend: (text, images, replyTo, metadata, messageId) async {
          sent.add((
            text: text,
            images: images,
            replyTo: replyTo,
            metadata: metadata,
            messageId: messageId,
          ));
          if (fail) throw TimeoutException('no response');
        },
      );
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      fail = false;
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(uploader.calls, [
        ['photo-1.png'],
      ]);
      expect(sent, hasLength(2));
      expect(sent[1].messageId, sent[0].messageId);
      expect(sent[1].images, ['user-1/photo-1.png']);
    });
  });

  group('送れなかったときの知らせ（入力行の上・スナックバーにしない）', () {
    /// 入力行（カメラ・入力欄の面・送信ボタン）のうち、いちばん上の端
    double inputRowTop(WidgetTester tester) => [
          tester.getRect(find.bySemanticsLabel('写真を添付')).top,
          tester
              .getRect(find
                  .ancestor(
                      of: find.byType(TextField),
                      matching: find.byType(Container))
                  .first)
              .top,
          tester.getRect(_sendButton).top,
        ].reduce((a, b) => a < b ? a : b);

    testWidgets('入力行のすぐ上（クイック操作の下）に出て、入力行・送信ボタンを覆わない。知らせを出したまますぐ送り直せる',
        (tester) async {
      var calls = 0;
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async {
          calls++;
          throw TimeoutException('no response');
        },
      );
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      final notice = tester.getRect(_notice(ChatInput.sendFailedMessage));
      expect(notice.bottom, lessThanOrEqualTo(inputRowTop(tester)));
      expect(
          notice.top,
          greaterThanOrEqualTo(
              tester.getRect(find.byType(QuickActionBar)).bottom));
      // 知らせを消さなくても、送信ボタンはそのまま押せる
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      expect(calls, 2);
      // 同時に 2 つは出さない（新しい知らせで置き換える）
      _expectOnlyNotice(ChatInput.sendFailedMessage);
    });

    for (final formOpen in [false, true]) {
      testWidgets(
          '知らせが出ても閉じても、入力欄は作り直さず、フォーカスも外れない（${formOpen ? '記録フォームを開いたまま' : '会話'}）',
          (tester) async {
        await _pump(
          tester,
          onSend: (text, images, replyTo, metadata, messageId) async =>
              throw TimeoutException('no response'),
        );
        if (formOpen) {
          await tester.tap(find.descendant(
              of: find.byType(QuickActionBar), matching: find.text('体重')));
          await tester.pumpAndSettle();
          expect(find.text('体重を記録'), findsOneWidget);
        }
        // 入力行の入力欄（記録フォームの入力欄とは別）
        final inputField = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == 'メッセージを入力');
        EditableTextState editable() => tester.state<EditableTextState>(find
            .descendant(of: inputField, matching: find.byType(EditableText)));
        await tester.enterText(inputField, 'こんにちは');
        await tester.pump();
        final focusNode = tester.widget<TextField>(inputField).focusNode!;
        final before = editable();
        expect(focusNode.hasFocus, isTrue);

        await tester.tap(_sendButton);
        await tester.pumpAndSettle();
        _expectOnlyNotice(ChatInput.sendFailedMessage);
        expect(editable(), same(before));
        expect(focusNode.hasFocus, isTrue);

        await tester.tap(find.descendant(
          of: _notice(ChatInput.sendFailedMessage),
          matching: find.text('閉じる'),
        ));
        await tester.pumpAndSettle();
        _expectNoNotice();
        expect(editable(), same(before));
        expect(focusNode.hasFocus, isTrue);
      });
    }

    testWidgets('×（閉じる）で閉じられる。本文はそのまま', (tester) async {
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw TimeoutException('no response'),
      );
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      final close = find.descendant(
        of: _notice(ChatInput.sendFailedMessage),
        matching: find.text('閉じる'),
      );
      expect(close, findsOneWidget);
      expect(
          find.descendant(
            of: _notice(ChatInput.sendFailedMessage),
            matching: find.byIcon(LucideIcons.x),
          ),
          findsOneWidget);
      // 閉じるの押せる範囲は 44 以上
      expect(
          tester
              .getSize(find
                  .ancestor(of: close, matching: find.byType(FcPressable))
                  .first)
              .height,
          greaterThanOrEqualTo(44));

      await tester.tap(close);
      await tester.pumpAndSettle();

      _expectNoNotice();
      expect(_inputText(tester), 'こんにちは');
    });

    testWidgets('送れたら消える', (tester) async {
      var fail = true;
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async {
          if (fail) throw TimeoutException('no response');
        },
      );
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      _expectOnlyNotice(ChatInput.sendFailedMessage);

      fail = false;
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      _expectNoNotice();
      expect(_inputText(tester), '');
    });

    testWidgets('次の送信を始めたら消え（送信中は出さない）、また送れなければ新しい知らせに置き換わる', (tester) async {
      final uploader = _FakeUploader()..failing.add('photo-1.png');
      Completer<void>? response;
      await _pump(
        tester,
        uploader: uploader,
        pickable: [_photo(1)],
        onSend: (text, images, replyTo, metadata, messageId) async {
          await response?.future;
          throw TimeoutException('no response');
        },
      );
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');
      // 1 回目: 写真が上がらない
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      _expectOnlyNotice(ChatInput.photoFailedMessage);

      // 2 回目: 送信を始めたら前の知らせは消える
      uploader.failing.clear();
      response = Completer<void>();
      await tester.tap(_sendButton);
      await tester.pump();
      expect(_sending, findsOneWidget);
      _expectNoNotice();

      // 送れなかったので、新しい知らせだけが出る（写真の知らせは残らない）
      response.complete();
      await tester.pumpAndSettle();
      _expectOnlyNotice(ChatInput.sendFailedMessage);
      expect(find.text(ChatInput.photoFailedMessage), findsNothing);
    });

    testWidgets('下書き（本文・写真）を空にしたら消える', (tester) async {
      await _pump(
        tester,
        pickable: [_photo(1)],
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw TimeoutException('no response'),
      );
      await _addPhoto(tester);
      await _type(tester, '朝ごはん');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();
      _expectOnlyNotice(ChatInput.sendFailedMessage);

      // 本文を消しても、写真が残っているあいだは消さない
      await _type(tester, '');
      _expectOnlyNotice(ChatInput.sendFailedMessage);
      // 写真も外して空になったら消える
      await tester.tap(find.bySemanticsLabel('写真 1 を削除'));
      await tester.pumpAndSettle();
      _expectNoNotice();
    });

    testWidgets('出たときに読み上げられる（live region）', (tester) async {
      await _pump(
        tester,
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw TimeoutException('no response'),
      );
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.byType(FcInlineNotice)),
        isSemantics(isLiveRegion: true),
      );
      expect(
          find.bySemanticsLabel(ChatInput.sendFailedMessage), findsOneWidget);
    });

    testWidgets('文字 2 倍でも、はみ出さず、入力行・送信ボタンを覆わない', (tester) async {
      await _pump(
        tester,
        textScale: 2.0,
        onSend: (text, images, replyTo, metadata, messageId) async =>
            throw TimeoutException('no response'),
      );
      await _type(tester, 'こんにちは');
      await tester.tap(_sendButton);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      _expectOnlyNotice(ChatInput.sendFailedMessage);
      final notice = tester.getRect(_notice(ChatInput.sendFailedMessage));
      expect(notice.bottom, lessThanOrEqualTo(inputRowTop(tester)));
      expect(notice.right, lessThanOrEqualTo(390));
      expect(tester.getRect(_sendButton).bottom, lessThanOrEqualTo(844));
      // 「閉じる」は本文の下に回り、本文は知らせの幅いっぱいを使う
      final text = tester.getRect(find.text(ChatInput.sendFailedMessage));
      final close = tester.getRect(find.descendant(
        of: _notice(ChatInput.sendFailedMessage),
        matching: find.text('閉じる'),
      ));
      expect(close.top, greaterThanOrEqualTo(text.bottom));
      expect(text.width, closeTo(notice.width - 12 - 16 - 8 - 12, 0.5));
    });

    testWidgets('編集の保存に失敗したときのログは編集の文言（「送信できませんでした」にしない）', (tester) async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint =
          (String? message, {int? wrapWidth}) => logs.add(message ?? '');
      try {
        await _pump(
          tester,
          editingMessageId: 'm9',
          editingMessageContent: '訂正前の本文',
          onSend: (text, images, replyTo, metadata, messageId) async =>
              throw TimeoutException('no response'),
        );
        await _type(tester, '訂正後の本文');
        await tester.tap(find.bySemanticsLabel('編集を保存'));
        await tester.pumpAndSettle();
      } finally {
        debugPrint = originalDebugPrint;
      }

      expect(logs.where((l) => l.startsWith('[ChatInput] 編集を保存できませんでした')),
          hasLength(1));
      expect(logs.where((l) => l.contains('送信できませんでした')), isEmpty);
      _expectOnlyNotice(ChatInput.editFailedMessage);
    });
  });

  testWidgets('送れたら入力エリアを空にする（本文・写真・タグの入力例）', (tester) async {
    final sent = <_Sent>[];
    await _pump(
      tester,
      pickable: [_photo(1)],
      onSend: (text, images, replyTo, metadata, messageId) async {
        sent.add((
          text: text,
          images: images,
          replyTo: replyTo,
          metadata: metadata,
          messageId: messageId,
        ));
      },
    );
    await _type(tester, '#食');
    await tester.pumpAndSettle();
    await tester.tap(find.text('#食事:昼食'));
    await tester.pumpAndSettle();
    await _addPhoto(tester);
    // タグ＋写真なら送れる。入力例が出ている状態で送る
    expect(find.textContaining('例: '), findsOneWidget);
    expect(_photoCount(tester), 1);

    await tester.tap(_sendButton);
    await tester.pumpAndSettle();

    expect(sent.single.text, '#食事:昼食');
    expect(sent.single.images, ['user-1/photo-1.png']);
    expect(_inputText(tester), '');
    expect(_photoCount(tester), 0);
    expect(find.textContaining('例: '), findsNothing);
    _expectNoNotice();
  });
}
