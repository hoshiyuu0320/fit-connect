import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:fit_connect_mobile/features/messages/presentation/widgets/chat_input.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/shared/data/record_write.dart';

// ============================================
// 記録のシートの書き込みの知らせ（フェーズ10.2 設計 §4.8、フェーズ10.4 設計 §4.6）
//
// - 失敗はシートの中（主ボタンのすぐ上の `FcInlineNotice.error`）に [recordWriteFailureText] の文言で出す。
//   入力はそのまま残す
// - 成功はシートを閉じたあと、シートを開いたページの messenger で [showRecordToast]（短いトースト）。
//   届いたら [RecordWriteAction.successText]、送信待ちにしたら [RecordWriteAction.queuedText]
//   （保存の結果は [RecordSubmitOutcome]）
// ============================================

/// 記録のシートの作成・編集・削除の結果（RecordWriteService が返す。拒否などの失敗は例外）
enum RecordSubmitOutcome {
  /// 届いた（待つ長さのうちに書けた。送るものが無かった〈変えていない・送信待ちの作成と削除が消し合った〉も）
  delivered,

  /// 送信待ちにした（通信の失敗・待つ長さを過ぎた。端末のキューに残り、つながったら送る）
  queued,
}

/// 記録のシートの書き込みの操作（知らせの文言を選ぶ）
enum RecordWriteAction {
  /// 記録する（記録の表へ直接書く）
  create,

  /// 「トレーナーにも送る」がオンのときの送信（タグ付きのメッセージ）
  send,

  /// 直接記録の編集を保存する
  update,

  /// 直接記録を削除する
  delete;

  /// 成功のトーストの文言
  String get successText => switch (this) {
        RecordWriteAction.create => '記録しました',
        RecordWriteAction.send => '送りました',
        RecordWriteAction.update => '保存しました',
        RecordWriteAction.delete => '削除しました',
      };

  /// 送信待ちにしたとき（[RecordSubmitOutcome.queued]）のトーストの文言。
  /// 送る（[send]）は PR1 では送信キューに通さないので使わない（記録すると同じ文言を返す）
  String get queuedText => switch (this) {
        RecordWriteAction.create ||
        RecordWriteAction.send =>
          '送信待ちにしました。つながったら送ります',
        RecordWriteAction.update => '変更を送信待ちにしました。つながったら送ります',
        RecordWriteAction.delete => '削除を送信待ちにしました。つながったら送ります',
      };
}

/// 書き込みのガード（5.14）が、日時が書ける範囲の外として拒んだとき。端末の時計のずれが考えられる
const String recordRecordedAtOutOfRangeText =
    '日時を確かめてください。端末の時計がずれていると記録できません。';

/// 送信キューを端末に保存できなかったとき（[OutboxStorageException]。送っていない。計画上の判断 4）
const String recordOutboxStorageFailedText = '端末に保存できませんでした。もう一度お試しください。';

/// 食事の写真が 1 枚でも上がらなかったとき（記録はしない）。送るときは `ChatInput.photoFailedMessage`
const String recordPhotoFailedText =
    '写真を保存できませんでした。入力と写真はそのまま残しています。通信の状態を確認して、もう一度お試しください。';

/// 更新で対象の行が見つからない（`.single()` が 0 行。別の端末で消したなど）ときの PostgREST のコード
const String _rowNotFoundCode = 'PGRST116';

/// 書き込みの失敗 [error] を、シートの中に出す文言にする（[action] は失敗した操作）。
///
/// - 送る（[RecordWriteAction.send]）: 理由によらず `ChatInput.sendFailedMessage`
///   （メッセージの送信は記録の日時のガードの外。8.9 と同じ文言）
/// - 記録する・保存する・削除する:
///   - 送信キューを端末に保存できなかった（[OutboxStorageException]）→ [recordOutboxStorageFailedText]
///   - ガードの拒否で、日時が範囲の外（`RECORDS_RECORDED_AT_OUT_OF_RANGE`）→ 日時を確かめる文言
///   - ほかの拒否（42501）と、更新で行が見つからない（PGRST116）→ 短い文言
///     （「記録できませんでした。」など。同じ内容で送り直しても通らない）
///   - それ以外（通信の失敗・時間切れ・その他）→ 入力を残したことと、もう一度試すことを伝える長い文言
String recordWriteFailureText(
  Object error, {
  required RecordWriteAction action,
}) {
  if (action == RecordWriteAction.send) return ChatInput.sendFailedMessage;
  if (error is OutboxStorageException) return recordOutboxStorageFailedText;

  final rejection = recordWriteRejectionOf(error);
  if (rejection != null && rejection.isRecordedAtOutOfRange) {
    return recordRecordedAtOutOfRangeText;
  }
  final cannotRetry = rejection != null ||
      (error is PostgrestException && error.code == _rowNotFoundCode);
  if (cannotRetry) {
    return switch (action) {
      RecordWriteAction.create => '記録できませんでした。',
      RecordWriteAction.update => '保存できませんでした。',
      RecordWriteAction.delete => '削除できませんでした。',
      RecordWriteAction.send => ChatInput.sendFailedMessage,
    };
  }
  return switch (action) {
    RecordWriteAction.create =>
      '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。',
    RecordWriteAction.update =>
      '保存できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。',
    RecordWriteAction.delete => '削除できませんでした。通信の状態を確認して、もう一度お試しください。',
    RecordWriteAction.send => ChatInput.sendFailedMessage,
  };
}

/// 食事の写真が上がらなかったときの文言。送る（[RecordWriteAction.send]）ときはチャットと同じ
/// `ChatInput.photoFailedMessage`、ほかは [recordPhotoFailedText]
String recordPhotoFailureText(RecordWriteAction action) =>
    action == RecordWriteAction.send
        ? ChatInput.photoFailedMessage
        : recordPhotoFailedText;

/// 成功のトーストを見せている時間（3 秒。読み上げの利用者が読み切れる長さ）
const Duration recordToastDuration = Duration(seconds: 3);

/// 書き込みが成功したことを短いトーストで知らせる（[text] は [RecordWriteAction.successText]。
/// 送信待ちにしたときは [RecordWriteAction.queuedText]）。
///
/// [messenger] は、シートを開くページの `ScaffoldMessenger.of(context)` を **開く前に** 取っておいたもの
/// （シートを閉じたあとはシートの context が使えない。シートの中で出すと、シートの下に隠れる）。
/// 見た目（浮かせる・面の色・文字）はテーマの `snackBarTheme`。出ているほかの SnackBar は下げる
void showRecordToast(ScaffoldMessengerState messenger, String text) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: recordToastDuration),
    );
}
