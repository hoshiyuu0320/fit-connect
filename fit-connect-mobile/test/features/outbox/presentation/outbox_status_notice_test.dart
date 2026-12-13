import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_status_notice.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 送信キューの件数の知らせ（OutboxStatusNotice）のテスト。
/// キューは状態を差し替えられる偽物、送る係は sendNow を数えて待たせられる偽物
const _uid = 'user-1';
final _pressedAt = DateTime.utc(2026, 12, 5, 22, 30);

const _pendingText = '送信待ち 2 件';
const _sendNowLabel = '今すぐ送る';

/// キューの偽物（[replace] で状態を差し替える）
class _FakeQueue extends OutboxQueue {
  _FakeQueue(this._initial);

  final OutboxSnapshot _initial;

  @override
  OutboxSnapshot build() => _initial;

  void replace(OutboxSnapshot snapshot) => state = snapshot;
}

/// 送る係の偽物（sendNow を数え、[gate] が終わるまで返さない。終わる前に [onSendNow] を呼ぶ）
class _FakeSender extends OutboxSender {
  _FakeSender(super.ref);

  int sendNowCalls = 0;
  Completer<void>? gate;
  void Function()? onSendNow;

  @override
  Future<void> sendNow() async {
    sendNowCalls++;
    final gate = this.gate;
    if (gate != null) await gate.future;
    onSendNow?.call();
  }
}

OutboxItem _item(
  String id, {
  RecordKind kind = RecordKind.weight,
  OutboxOperation operation = OutboxOperation.create,
  OutboxState state = OutboxState.pending,
}) =>
    OutboxItem(
      id: id,
      uid: _uid,
      clientId: 'client-1',
      kind: kind,
      operation: operation,
      recordId: 'record-$id',
      values: switch (kind) {
        RecordKind.weight => const {'weight': 61.1},
        RecordKind.meal => const {'meal_type': 'lunch'},
        RecordKind.exercise => const {'exercise_type': 'walking'},
      },
      pressedAt: _pressedAt,
      state: state,
      attempts: state == OutboxState.pending ? 0 : 1,
      lastReason:
          state == OutboxState.failed ? OutboxFailureReason.rejected : null,
      queuedAt: _pressedAt,
    );

OutboxSnapshot _snapshot(List<OutboxItem> items) => OutboxSnapshot(
      uid: _uid,
      items: items,
      photoDirectory: '/outbox/user-1/photos',
      loaded: true,
    );

/// 体重の送信待ち 2 件（待ち・送信中）と、数えないほかの種類
List<OutboxItem> _twoPendingWeights() => [
      _item('w1'),
      _item('w2',
          operation: OutboxOperation.update, state: OutboxState.sending),
      _item('m1', kind: RecordKind.meal),
      _item('e1', kind: RecordKind.exercise, state: OutboxState.failed),
    ];

typedef _Harness = ({_FakeQueue queue, _FakeSender sender});

Future<_Harness> _pump(
  WidgetTester tester, {
  OutboxSnapshot? snapshot,
  List<OutboxItem> items = const [],
  RecordKind kind = RecordKind.weight,
  EdgeInsetsGeometry padding = EdgeInsets.zero,
  Size size = const Size(390, 844),
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(
    overrides: [
      outboxQueueProvider
          .overrideWith(() => _FakeQueue(snapshot ?? _snapshot(items))),
      outboxSenderProvider.overrideWith((ref) => _FakeSender(ref)),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutboxStatusNotice(kind: kind, padding: padding),
                  const Text('体重を記録'),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (
    queue: container.read(outboxQueueProvider.notifier) as _FakeQueue,
    sender: container.read(outboxSenderProvider) as _FakeSender,
  );
}

Finder get _sendNowButton => find.ancestor(
      of: find.text(_sendNowLabel),
      matching: find.byType(FcPressable),
    );

void main() {
  group('出る・出ない', () {
    testWidgets('項目が無ければ何も出さない（高さ 0。padding も付けない）', (tester) async {
      await _pump(
        tester,
        padding: const EdgeInsets.only(bottom: 12),
      );
      expect(find.byType(FcInlineNotice), findsNothing);
      expect(tester.getSize(find.byType(OutboxStatusNotice)).height, 0);
    });

    testWidgets('ログインしていない・読み込み前も何も出さない', (tester) async {
      await _pump(tester, snapshot: OutboxSnapshot.empty);
      expect(find.byType(FcInlineNotice), findsNothing);

      await _pump(tester, snapshot: OutboxSnapshot(uid: _uid));
      expect(find.byType(FcInlineNotice), findsNothing);
    });

    testWidgets('ほかの種類の項目だけなら何も出さない', (tester) async {
      await _pump(tester, items: [
        _item('m1', kind: RecordKind.meal),
        _item('e1', kind: RecordKind.exercise, state: OutboxState.failed),
      ]);
      expect(find.byType(FcInlineNotice), findsNothing);
    });

    testWidgets('送信待ちだけ: 「送信待ち N 件」と「今すぐ送る」（送信中も数え、ほかの種類は数えない）',
        (tester) async {
      await _pump(tester, items: _twoPendingWeights());
      expect(find.text(_pendingText), findsOneWidget);
      expect(find.text(_sendNowLabel), findsOneWidget);
      expect(find.textContaining('送れなかった記録'), findsNothing);
      expect(find.byType(FcInlineNotice), findsOneWidget);
      expect(tester.widget<FcInlineNotice>(find.byType(FcInlineNotice)).kind,
          FcNoticeKind.info);
    });

    testWidgets('送れなかったものだけ: 注意の知らせ（操作なし）で、出たときに読み上げられる（live region）',
        (tester) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester, items: [
        _item('w1', state: OutboxState.failed),
        _item('w2',
            operation: OutboxOperation.delete, state: OutboxState.failed),
      ]);
      expect(find.text('送れなかった記録が 2 件あります'), findsOneWidget);
      expect(find.text(_sendNowLabel), findsNothing);
      final notice = find.byType(FcInlineNotice);
      expect(tester.widget<FcInlineNotice>(notice).kind, FcNoticeKind.warning);
      expect(tester.getSemantics(notice), isSemantics(isLiveRegion: true));
      semantics.dispose();
    });

    testWidgets('両方: 送れなかった知らせを上に、送信待ちを下に並べる', (tester) async {
      await _pump(tester, items: [
        ..._twoPendingWeights(),
        _item('w3', state: OutboxState.failed),
      ]);
      final failed = tester.getTopLeft(find.text('送れなかった記録が 1 件あります'));
      final pending = tester.getTopLeft(find.text(_pendingText));
      expect(failed.dy, lessThan(pending.dy));
    });

    testWidgets('padding は知らせを出すときだけ付ける', (tester) async {
      await _pump(
        tester,
        items: [_item('w1')],
        padding: const EdgeInsets.only(bottom: 12),
      );
      final noticeHeight = tester.getSize(find.byType(FcInlineNotice)).height;
      expect(tester.getSize(find.byType(OutboxStatusNotice)).height,
          noticeHeight + 12);
    });

    testWidgets('キューが変わると件数を出し直す', (tester) async {
      final harness = await _pump(tester, items: _twoPendingWeights());
      expect(find.text(_pendingText), findsOneWidget);

      harness.queue.replace(_snapshot([_item('w1')]));
      await tester.pump();
      expect(find.text('送信待ち 1 件'), findsOneWidget);

      harness.queue.replace(_snapshot(const []));
      await tester.pump();
      expect(find.byType(FcInlineNotice), findsNothing);
    });

    testWidgets('食事・運動もその種類だけを数える', (tester) async {
      final items = [
        _item('w1'),
        _item('m1', kind: RecordKind.meal),
        _item('m2', kind: RecordKind.meal, state: OutboxState.failed),
        _item('e1', kind: RecordKind.exercise),
        _item('e2', kind: RecordKind.exercise),
      ];
      await _pump(tester, items: items, kind: RecordKind.meal);
      expect(find.text('送信待ち 1 件'), findsOneWidget);
      expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);

      await _pump(tester, items: items, kind: RecordKind.exercise);
      expect(find.text('送信待ち 2 件'), findsOneWidget);
      expect(find.textContaining('送れなかった記録'), findsNothing);
    });
  });

  group('今すぐ送る', () {
    testWidgets('送る係の sendNow を呼び、その回が終わるまで二重に押せない（進み具合の帯を出す）', (tester) async {
      final semantics = tester.ensureSemantics();
      final harness = await _pump(tester, items: _twoPendingWeights());
      final gate = harness.sender.gate = Completer<void>();
      expect(find.byType(LinearProgressIndicator), findsNothing);

      await tester.tap(find.text(_sendNowLabel));
      await tester.pump();
      expect(harness.sender.sendNowCalls, 1);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      // 形は変えない（操作は出たまま）が、押しても・読み上げの操作でも呼ばない
      expect(find.text(_sendNowLabel), findsOneWidget);
      await tester.tap(find.text(_sendNowLabel), warnIfMissed: false);
      await tester.pump();
      expect(harness.sender.sendNowCalls, 1);
      expect(tester.getSemantics(_sendNowButton),
          isSemantics(hasTapAction: false));

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
          tester.getSemantics(_sendNowButton), isSemantics(hasTapAction: true));

      harness.sender.gate = null;
      await tester.tap(find.text(_sendNowLabel));
      await tester.pump();
      expect(harness.sender.sendNowCalls, 2);
      await tester.pumpAndSettle();
      semantics.dispose();
    });

    testWidgets('終わってもその種類の送信待ちが残っていれば、トースト', (tester) async {
      final harness = await _pump(tester, items: _twoPendingWeights());
      // 1 件だけ届いた
      harness.sender.onSendNow =
          () => harness.queue.replace(_snapshot([_item('w1')]));

      await tester.tap(find.text(_sendNowLabel));
      await tester.pumpAndSettle();
      expect(harness.sender.sendNowCalls, 1);
      expect(find.text('送信待ち 1 件'), findsOneWidget);
      expect(find.text('まだ送れていません。つながったら送ります'), findsOneWidget);
    });

    testWidgets('終わって送信待ちが無ければ、トーストを出さない（知らせも消える）', (tester) async {
      final harness = await _pump(tester, items: _twoPendingWeights());
      // 体重はすべて届いた（ほかの種類の送信待ち・送れなかった体重は残っている）
      harness.sender.onSendNow = () => harness.queue.replace(_snapshot([
            _item('m1', kind: RecordKind.meal),
            _item('w3', state: OutboxState.failed),
          ]));

      await tester.tap(find.text(_sendNowLabel));
      await tester.pumpAndSettle();
      expect(find.text(outboxStillQueuedText), findsNothing);
      expect(find.text(_sendNowLabel), findsNothing);
      expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);
    });
  });

  group('文字の拡大・狭い幅・ダーク', () {
    for (final brightness in Brightness.values) {
      testWidgets(
          '幅 320・文字 2.0 でも切らずに折り返し、はみ出さない。押せる大きさは 44 以上（${brightness.name}）',
          (tester) async {
        await _pump(
          tester,
          items: [
            ..._twoPendingWeights(),
            _item('w3', state: OutboxState.failed),
          ],
          size: const Size(320, 568),
          textScale: 2.0,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        expect(find.text(_pendingText), findsOneWidget);
        expect(find.text('送れなかった記録が 1 件あります'), findsOneWidget);

        final button = tester.getSize(_sendNowButton);
        expect(button.width, greaterThanOrEqualTo(44));
        expect(button.height, greaterThanOrEqualTo(44));

        // 文字を切らない（省略しない・行数を絞らない）
        for (final text in [_pendingText, '送れなかった記録が 1 件あります', _sendNowLabel]) {
          final widget = tester.widget<Text>(find.text(text));
          expect(widget.maxLines, isNull, reason: text);
          expect(widget.overflow, isNot(TextOverflow.ellipsis), reason: text);
        }
        // 知らせは画面の幅に収まる
        final screenWidth = tester.view.physicalSize.width / 3;
        for (final notice in tester.widgetList(find.byType(FcInlineNotice))) {
          final rect = tester.getRect(find.byWidget(notice));
          expect(rect.right, lessThanOrEqualTo(screenWidth));
        }
      });
    }
  });
}
