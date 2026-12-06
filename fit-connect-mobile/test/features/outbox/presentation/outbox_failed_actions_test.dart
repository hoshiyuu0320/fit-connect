import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/auth/providers/auth_provider.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_failed_actions.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart'
    show recordOutboxStorageFailedText;

import '../../quick_record/fakes.dart';
import '../fakes.dart';

/// 送れなかった行を押したときの操作（handleOutboxFailedTap）のテスト。
///
/// キューは本物（OutboxQueue）に、端末の保存の偽物（FakeOutboxStore）を入れる。
/// 送る係は sendNow を数える偽物（終わらない Future を返す。待たないことを確かめる）
const _uid = '11111111-1111-4111-8111-111111111111';
const _clientId = '33333333-3333-4333-8333-333333333333';
final _t0 = DateTime.utc(2026, 12, 5, 22, 30);

const _fix = '直して送る';
const _retry = 'もう一度送る';
const _discard = '消す';
const _close = '閉じる';

class _FakeAuth extends AuthNotifier {
  @override
  Future<User?> build() async => User(
        id: _uid,
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
}

/// 送る係の偽物（sendNow を数え、呼ばれたときに [onSendNow] を呼ぶ。返す Future は終わらない）
class _FakeSender extends OutboxSender {
  _FakeSender(super.ref);

  int sendNowCalls = 0;
  void Function()? onSendNow;

  @override
  Future<void> sendNow() {
    sendNowCalls++;
    onSendNow?.call();
    return Completer<void>().future;
  }
}

OutboxItem _item(
  String id, {
  OutboxOperation operation = OutboxOperation.update,
  OutboxState state = OutboxState.failed,
  String? reason = OutboxFailureReason.rejected,
}) =>
    OutboxItem(
      id: id,
      uid: _uid,
      clientId: _clientId,
      kind: RecordKind.weight,
      operation: operation,
      recordId: 'record-$id',
      values: operation == OutboxOperation.delete
          ? const {}
          : const {'weight': 61.1},
      pressedAt: _t0,
      state: state,
      attempts: state == OutboxState.pending ? 0 : 1,
      lastReason: state == OutboxState.failed ? reason : null,
      queuedAt: _t0,
    );

/// 押したときの記録
class _Harness {
  _Harness(this.container, this.store);

  final ProviderContainer container;
  final FakeOutboxStore store;

  /// handleOutboxFailedTap の Future が終わったか
  bool done = false;

  /// handleOutboxFailedTap が外に出した例外
  Object? error;

  /// onFix を呼んだ回数
  int fixCalls = 0;

  _FakeSender get sender => container.read(outboxSenderProvider) as _FakeSender;

  OutboxSnapshot get snapshot => container.read(outboxQueueProvider);
}

/// キューを [items] で読み込み、「開く」で handleOutboxFailedTap(item: [item]) を呼ぶ画面を置く。
/// [withFix] なら onFix を渡す（[fixGate] があれば、onFix はそれが終わるまで返らない）。
/// [showOpener] を false にすると、呼んだ Widget（タブの代わり）を外す
Future<_Harness> _pump(
  WidgetTester tester, {
  required OutboxItem item,
  List<OutboxItem>? items,
  bool withFix = true,
  Completer<void>? fixGate,
  ValueNotifier<bool>? showOpener,
}) async {
  final store = FakeOutboxStore()..files[_uid] = items ?? [item];
  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(_FakeAuth.new),
      outboxStoreProvider.overrideWithValue(store),
      recordPhotoStorageProvider
          .overrideWithValue(FakeRecordPhotoStorage(userId: _uid)),
      outboxSenderProvider.overrideWith((ref) => _FakeSender(ref)),
    ],
  );
  addTearDown(container.dispose);
  container.listen(outboxQueueProvider, (_, __) {});
  await container.read(authNotifierProvider.future);
  final loaded =
      await container.read(outboxQueueProvider.notifier).whenLoaded();
  expect(loaded.loaded, isTrue);

  final harness = _Harness(container, store);
  Future<void> onFix() async {
    harness.fixCalls++;
    if (fixGate != null) await fixGate.future;
  }

  final opener = Consumer(
    builder: (context, ref, _) => Center(
      child: TextButton(
        onPressed: () {
          harness.done = false;
          handleOutboxFailedTap(
            context,
            ref,
            item: item,
            onFix: withFix ? onFix : null,
          ).then(
            (_) => harness.done = true,
            onError: (Object e) {
              harness.error = e;
              harness.done = true;
            },
          );
        },
        child: const Text('開く'),
      ),
    ),
  );

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: showOpener ?? ValueNotifier(true),
            builder: (_, show, __) => show ? opener : const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  return harness;
}

/// 「開く」でダイアログを開き、[label] の操作を押す
Future<void> _choose(WidgetTester tester, String label) async {
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
  expect(find.text('送れませんでした'), findsOneWidget);
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  group('選んだ操作', () {
    testWidgets('直して送る: onFix を 1 回呼び、終わるまで待つ（キュー・送る係には触れない）', (tester) async {
      final fixGate = Completer<void>();
      final item = _item('u1');
      final h = await _pump(tester, item: item, fixGate: fixGate);

      await _choose(tester, _fix);
      expect(h.fixCalls, 1);
      expect(h.done, isFalse);

      fixGate.complete();
      await tester.pump();
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(h.snapshot.items, [item]);
      expect(h.store.saves, isEmpty);
      expect(h.sender.sendNowCalls, 0);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('もう一度送る（送れなかった削除）: 待ちに戻して保存してから sendNow を 1 回（待たない）',
        (tester) async {
      final item = _item('d1', operation: OutboxOperation.delete);
      final h = await _pump(tester, item: item);
      final statesAtSendNow = <OutboxState>[];
      h.sender.onSendNow = () => statesAtSendNow.add(
            h.container.read(outboxQueueProvider).items.single.state,
          );

      await _choose(tester, _retry);
      // sendNow の Future は終わらないが、待たずに終わる
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(h.sender.sendNowCalls, 1);
      expect(statesAtSendNow, [OutboxState.pending]);
      final reset = h.snapshot.items.single;
      expect(reset.id, item.id);
      expect(reset.state, OutboxState.pending);
      expect(reset.lastReason, isNull);
      expect(h.store.files[_uid]!.single.state, OutboxState.pending);
      expect(h.fixCalls, 0);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('消す: その項目だけをキューから消す（送る係は呼ばない）', (tester) async {
      final item = _item('c1', operation: OutboxOperation.create);
      final other = _item('w2', state: OutboxState.pending);
      final h = await _pump(tester, item: item, items: [item, other]);

      await _choose(tester, _discard);
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(h.snapshot.items, [other]);
      expect(h.store.files[_uid], [other]);
      expect(h.sender.sendNowCalls, 0);
      expect(h.fixCalls, 0);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('閉じる・ダイアログの外を押して閉じたら、何もしない', (tester) async {
      final item = _item('u1');
      final h = await _pump(tester, item: item);

      await _choose(tester, _close);
      expect(h.done, isTrue);

      // ダイアログの外（左上の隅）
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      expect(find.text('送れませんでした'), findsNothing);
      expect(h.done, isTrue);

      expect(h.error, isNull);
      expect(h.snapshot.items, [item]);
      expect(h.store.saves, isEmpty);
      expect(h.fixCalls, 0);
      expect(h.sender.sendNowCalls, 0);
    });
  });

  group('ダイアログの間に、呼んだ Widget（タブ）が消えたとき', () {
    testWidgets('もう一度送る・消すは行う（キュー・送る係はダイアログの前に読んである）', (tester) async {
      final showOpener = ValueNotifier(true);
      addTearDown(showOpener.dispose);
      final item = _item('d1', operation: OutboxOperation.delete);
      final h = await _pump(tester, item: item, showOpener: showOpener);

      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      showOpener.value = false;
      await tester.pumpAndSettle();
      expect(find.text('開く'), findsNothing);

      await tester.tap(find.text(_retry));
      await tester.pumpAndSettle();
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(h.snapshot.items.single.state, OutboxState.pending);
      expect(h.sender.sendNowCalls, 1);
    });

    testWidgets('直して送るは、onFix を呼ばない（シートを開く画面が無い）', (tester) async {
      final showOpener = ValueNotifier(true);
      addTearDown(showOpener.dispose);
      final item = _item('u1');
      final h = await _pump(tester, item: item, showOpener: showOpener);

      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      showOpener.value = false;
      await tester.pumpAndSettle();

      await tester.tap(find.text(_fix));
      await tester.pumpAndSettle();
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(h.fixCalls, 0);
      expect(h.snapshot.items, [item]);
    });
  });

  group('直して送る', () {
    testWidgets('onFix が無ければ「直して送る」を出さない（「消す」「閉じる」だけ）', (tester) async {
      final h = await _pump(tester, item: _item('u1'), withFix: false);
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      expect(find.text(_fix), findsNothing);
      expect(find.text(_retry), findsNothing);
      expect(find.text(_discard), findsOneWidget);
      expect(find.text(_close), findsOneWidget);

      await tester.tap(find.text(_close));
      await tester.pumpAndSettle();
      expect(h.done, isTrue);
      expect(h.fixCalls, 0);
    });

    testWidgets('onFix があっても、理由が「記録が見つからない」なら「直して送る」を出さない', (tester) async {
      await _pump(
        tester,
        item: _item('u1', reason: OutboxFailureReason.notFound),
      );
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      expect(find.text(_fix), findsNothing);
      expect(find.text(_discard), findsOneWidget);
    });

    testWidgets('削除の項目は onFix があっても「もう一度送る」（直して送るは出さない）', (tester) async {
      await _pump(tester, item: _item('d1', operation: OutboxOperation.delete));
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      expect(find.text(_retry), findsOneWidget);
      expect(find.text(_fix), findsNothing);
    });
  });

  group('端末に保存できないとき', () {
    testWidgets('もう一度送る: トースト「端末に保存できませんでした…」を出し、sendNow は呼ばない（例外は外に出さない）',
        (tester) async {
      final item = _item('d1', operation: OutboxOperation.delete);
      final h = await _pump(tester, item: item);
      h.store.errors['save'] = const OutboxStorageException('書けません');

      await _choose(tester, _retry);
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(find.text(recordOutboxStorageFailedText), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(recordOutboxStorageFailedText),
        ),
        findsOneWidget,
      );
      expect(h.sender.sendNowCalls, 0);
      expect(h.snapshot.items.single.state, OutboxState.failed);
    });

    testWidgets('消す: トーストを出し、項目は残す（例外は外に出さない）', (tester) async {
      final item = _item('u1');
      final h = await _pump(tester, item: item);
      h.store.errors['save'] = const OutboxStorageException('書けません');

      await _choose(tester, _discard);
      expect(h.done, isTrue);
      expect(h.error, isNull);
      expect(
        find.descendant(
          of: find.byType(SnackBar),
          matching: find.text(recordOutboxStorageFailedText),
        ),
        findsOneWidget,
      );
      expect(h.snapshot.items, [item]);
      expect(h.sender.sendNowCalls, 0);
    });
  });
}
