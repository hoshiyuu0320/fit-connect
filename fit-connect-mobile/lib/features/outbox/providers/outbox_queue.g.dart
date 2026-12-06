// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'outbox_queue.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$outboxQueueHash() => r'7eea2f5f6a41c3f17970644c27a574526f2b69b4';

/// 送信キュー（ログインしているアカウントの項目。アプリで1つ。フェーズ10.4 設計 §4.1〜§4.3・§4.5・§4.7、計画 Task 4）。
/// 記録のタブ・保存の service・送る係が読む・書き換える。
///
/// アカウント:
/// - [authNotifierProvider] の値の id だけを watch する。サインイン・サインアウト（手動・自動とも）で id が変わると
///   作り直して読み直す。トークンの更新（tokenRefreshed）では AuthNotifier の値は変わらず、同じユーザーで
///   AuthNotifier が作り直されても id は同じなので、読み直さない
/// - ログインしていなければ [OutboxSnapshot.empty]。ファイルは消さない（自動のサインアウトでは残し、
///   同じアカウントで入り直したら読む。消すのは [clearAccount]）
/// - 購読が無い間はログインの変化で作り直さない（次に状態を読んだときに作り直す。riverpod の作り直しは購読があるときだけ）
///
/// 読み込み（作るたびに1回。読み込み前は uid だけの状態）: ファイルを読む → 送信中を待ちに戻して保存する →
/// 写真のフォルダを読み、どの項目も使っていないコピーを消す → 読み込み済みにする。
/// 写真のフォルダが分からないなど、読めなかったときは読み込み前のままにし、次に要るとき（書き換え・[whenLoaded]）に読み直す
///
/// 書き換え（[addPhoto] のコピー・[enqueue]・状態の変化・[complete]・[discard]・[clearAccount]）と読み込みは、
/// すべて1本の順番待ちで、前のものが終わってから行う（読み込みの掃除が、その間にコピーした写真を消さない）。
/// 書き換えは、読み込みが終わってから、ファイルに保存してから状態を変える。保存の失敗は状態を変えずに
/// [OutboxStorageException] を投げる。
///
/// 世代: 作り直し（アカウントが変わった）・破棄のたびに世代を変える。始めたときと世代が違う読み込み・書き換えは、
/// 結果を状態に入れない（前のアカウントの状態に混ぜない）。書き換えは、始めたときのアカウントのファイルにだけ書く
/// （前のアカウントの項目を新しいアカウントのファイルに書かない）。
///
/// 状態の変化（送る係が使う。決まった状態の項目だけを変え、ほかの状態・無い項目は何もしない）:
/// - [markSending]: 待ち → 送信中（attempts を 1 増やす）。送信中にした項目を返す（送る係はこの中身を送る。
///   送信中の項目にはまとめないので、送っている間に中身は変わらない）
/// - [markPending]・[markFailed]: 送信中 → 待ち・送れなかった
/// - [resetToPending]: 送れなかった → 待ち
///
/// Copied from [OutboxQueue].
@ProviderFor(OutboxQueue)
final outboxQueueProvider =
    NotifierProvider<OutboxQueue, OutboxSnapshot>.internal(
  OutboxQueue.new,
  name: r'outboxQueueProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$outboxQueueHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

typedef _$OutboxQueue = Notifier<OutboxSnapshot>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
