import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException;

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/chat_input.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';

/// 記録のシートの書き込みの知らせ（失敗の文言・成功の文言・トースト）のテスト
void main() {
  /// 5.14 のガードの拒否（42501 + 固定のコード）
  PostgrestException rejected(String code) => PostgrestException(
        message: code,
        code: '42501',
        details: 'Forbidden',
      );

  final outOfRange = rejected('RECORDS_RECORDED_AT_OUT_OF_RANGE');
  final columnLocked = rejected('RECORDS_COLUMN_LOCKED');

  /// RLS の拒否（42501 だが、固定のコードではない文）
  final rlsRejected = PostgrestException(
    message:
        'new row violates row-level security policy for table "weight_records"',
    code: '42501',
  );

  /// 更新で行が見つからない（`.single()` が 0 行）
  final rowNotFound = PostgrestException(
    message: 'JSON object requested, multiple (or no) rows returned',
    code: 'PGRST116',
    details: 'The result contains 0 rows',
  );

  final timeout = TimeoutException('記録の書き込み', const Duration(seconds: 20));
  const socket = SocketException('Failed host lookup');
  final serverError = PostgrestException(message: 'boom', code: '500');

  const longCreate = '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
  const longUpdate = '保存できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
  const longDelete = '削除できませんでした。通信の状態を確認して、もう一度お試しください。';
  const dateText = '日時を確かめてください。端末の時計がずれていると記録できません。';

  group('recordWriteFailureText', () {
    test('日時の範囲の外の拒否: 記録・保存・削除は日時を確かめる文言', () {
      for (final action in [
        RecordWriteAction.create,
        RecordWriteAction.update,
        RecordWriteAction.delete,
      ]) {
        expect(
          recordWriteFailureText(outOfRange, action: action),
          dateText,
          reason: action.name,
        );
      }
      expect(recordRecordedAtOutOfRangeText, dateText);
    });

    test('ほかの拒否（固定のコード・RLS）: 短い文言（送り直しても通らない）', () {
      for (final error in [columnLocked, rlsRejected]) {
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.create),
          '記録できませんでした。',
        );
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.update),
          '保存できませんでした。',
        );
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.delete),
          '削除できませんでした。',
        );
      }
    });

    test('更新で行が見つからない（PGRST116）: ほかの拒否と同じ短い文言', () {
      expect(
        recordWriteFailureText(rowNotFound, action: RecordWriteAction.update),
        '保存できませんでした。',
      );
      expect(
        recordWriteFailureText(rowNotFound, action: RecordWriteAction.create),
        '記録できませんでした。',
      );
      expect(
        recordWriteFailureText(rowNotFound, action: RecordWriteAction.delete),
        '削除できませんでした。',
      );
    });

    for (final (name, error) in [
      ('時間切れ', timeout as Object),
      ('通信の失敗（SocketException）', socket),
      ('通信の失敗（AuthRetryableFetchException）', AuthRetryableFetchException()),
      ('サーバーの失敗（拒否でない PostgrestException）', serverError),
      ('そのほかの例外', StateError('x')),
    ]) {
      test('$name: 入力を残したことともう一度試すことを伝える長い文言', () {
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.create),
          longCreate,
        );
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.update),
          longUpdate,
        );
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.delete),
          longDelete,
        );
      });
    }

    test(
        '送信キューを端末に保存できなかった（OutboxStorageException）: 記録・保存・削除は「端末に保存できませんでした。…」',
        () {
      const error = OutboxStorageException(
        'キューを保存できませんでした',
        cause: FileSystemException('No space left on device'),
      );
      const text = '端末に保存できませんでした。もう一度お試しください。';
      expect(recordOutboxStorageFailedText, text);
      for (final action in [
        RecordWriteAction.create,
        RecordWriteAction.update,
        RecordWriteAction.delete,
      ]) {
        expect(
          recordWriteFailureText(error, action: action),
          text,
          reason: action.name,
        );
      }
      // 送る（トレーナーにも送る）は PR1 ではキューに通さない。文言は理由によらずチャットと同じ
      expect(
        recordWriteFailureText(error, action: RecordWriteAction.send),
        ChatInput.sendFailedMessage,
      );
    });

    test('送る: 理由によらず ChatInput.sendFailedMessage（8.9 と同じ）', () {
      for (final error in [
        outOfRange,
        columnLocked,
        rlsRejected,
        rowNotFound,
        timeout,
        socket,
        serverError,
      ]) {
        expect(
          recordWriteFailureText(error, action: RecordWriteAction.send),
          ChatInput.sendFailedMessage,
          reason: '$error',
        );
      }
    });
  });

  group('写真の失敗の文言', () {
    test('記録する・保存するときは「写真を保存できませんでした。…」、送るときは ChatInput.photoFailedMessage',
        () {
      const text = '写真を保存できませんでした。入力と写真はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
      expect(recordPhotoFailedText, text);
      expect(recordPhotoFailureText(RecordWriteAction.create), text);
      expect(recordPhotoFailureText(RecordWriteAction.update), text);
      expect(
        recordPhotoFailureText(RecordWriteAction.send),
        ChatInput.photoFailedMessage,
      );
    });
  });

  group('成功の文言', () {
    test('記録しました・送りました・保存しました・削除しました', () {
      expect(RecordWriteAction.create.successText, '記録しました');
      expect(RecordWriteAction.send.successText, '送りました');
      expect(RecordWriteAction.update.successText, '保存しました');
      expect(RecordWriteAction.delete.successText, '削除しました');
    });
  });

  group('送信待ちの文言', () {
    test('記録する・保存する・削除するときの「送信待ちにしました」（送るは使わない。記録すると同じ）', () {
      expect(
        RecordWriteAction.create.queuedText,
        '送信待ちにしました。つながったら送ります',
      );
      expect(
        RecordWriteAction.update.queuedText,
        '変更を送信待ちにしました。つながったら送ります',
      );
      expect(
        RecordWriteAction.delete.queuedText,
        '削除を送信待ちにしました。つながったら送ります',
      );
      expect(
        RecordWriteAction.send.queuedText,
        RecordWriteAction.create.queuedText,
      );
    });

    test('保存の結果は、届いた・送信待ちの 2 つ', () {
      expect(RecordSubmitOutcome.values, [
        RecordSubmitOutcome.delivered,
        RecordSubmitOutcome.queued,
      ]);
    });
  });

  group('showRecordToast', () {
    Future<ScaffoldMessengerState> pumpPage(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(body: SizedBox.expand()),
        ),
      );
      return tester.state<ScaffoldMessengerState>(
        find.byType(ScaffoldMessenger),
      );
    }

    testWidgets('ページの messenger に短いトーストを出す（テーマの浮かせる SnackBar）', (tester) async {
      final messenger = await pumpPage(tester);

      showRecordToast(messenger, RecordWriteAction.create.successText);
      await tester.pumpAndSettle();

      expect(find.text('記録しました'), findsOneWidget);
      final snackBar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(snackBar.duration, recordToastDuration);
      expect(snackBar.behavior, isNull, reason: '見た目はテーマ（floating）に任せる');
      expect(
        AppTheme.lightTheme.snackBarTheme.behavior,
        SnackBarBehavior.floating,
      );

      // 3 秒で消える
      await tester.pump(recordToastDuration);
      await tester.pumpAndSettle();
      expect(find.text('記録しました'), findsNothing);
    });

    testWidgets('出ているほかの SnackBar は下げて、すぐ出す', (tester) async {
      final messenger = await pumpPage(tester);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('同期しました'),
          duration: Duration(minutes: 1),
        ),
      );
      await tester.pumpAndSettle();

      showRecordToast(messenger, RecordWriteAction.delete.successText);
      await tester.pumpAndSettle();

      expect(find.text('同期しました'), findsNothing);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('シートを閉じたあとでも、開く前に取った messenger で出せる', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await showModalBottomSheet<void>(
                      context: context,
                      builder: (sheetContext) => TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('保存'),
                      ),
                    );
                    showRecordToast(messenger, '保存しました');
                  },
                  child: const Text('開く'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('保存しました'), findsOneWidget);
    });
  });
}
