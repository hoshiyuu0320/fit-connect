import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/outbox/services/outbox_sender.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart'
    show showRecordToast;
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 「今すぐ送る」の回が終わっても、その種類の送信待ちが残っていたときのトースト
const String outboxStillQueuedText = 'まだ送れていません。つながったら送ります';

/// 記録のタブ（体重・食事・運動）の「〜を記録」のボタンのすぐ上に置く、送信キューの件数の知らせ
/// （フェーズ10.4 計画 Task 6。計画上の判断 9・13）。
///
/// [kind] の項目だけを数える（送信中は送信待ちに数える）。見た目は [OutboxStatusNoticeView]。
/// 「今すぐ送る」は送る係の `sendNow`（間隔を最初に戻して送ってみて、その回が終わるまで待つ）。
/// 終わってもその種類の送信待ちが残っていれば、トースト「まだ送れていません。つながったら送ります」
class OutboxStatusNotice extends ConsumerStatefulWidget {
  const OutboxStatusNotice({
    super.key,
    required this.kind,
    this.padding = EdgeInsets.zero,
  });

  final RecordKind kind;

  /// 知らせを出すときだけ付ける外側の余白（何も出さないときは高さ 0 のまま。下のボタンとの間などに使う）
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<OutboxStatusNotice> createState() => _OutboxStatusNoticeState();
}

class _OutboxStatusNoticeState extends ConsumerState<OutboxStatusNotice> {
  /// 「今すぐ送る」の回が走っているか（終わるまで二重に押せない）
  bool _sending = false;

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final counts = ref.watch(
      outboxQueueProvider.select(
        (snapshot) => (
          pending: snapshot.pendingCountOf(kind),
          failed: snapshot.failedCountOf(kind),
        ),
      ),
    );
    return OutboxStatusNoticeView(
      pendingCount: counts.pending,
      failedCount: counts.failed,
      sending: _sending,
      onSendNow: _sendNow,
      padding: widget.padding,
    );
  }

  Future<void> _sendNow() async {
    if (_sending) return;
    // トーストはタブのページの messenger に出す（待っている間にこの部品が消えても取れるように先に取る）
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _sending = true);
    try {
      await ref.read(outboxSenderProvider).sendNow();
    } catch (e) {
      // 送る係は例外を投げない約束だが、知らせの部品は壊さない
      debugPrint('[OutboxStatusNotice] 今すぐ送れませんでした: $e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
    if (!mounted || messenger == null) return;
    if (ref.read(outboxQueueProvider).pendingCountOf(widget.kind) > 0) {
      showRecordToast(messenger, outboxStillQueuedText);
    }
  }
}

/// 送信キューの件数の知らせの見た目（provider を読まない。プレビュー・テストでも使う）。
///
/// - 送れなかったものがあれば `FcInlineNotice.warning`「送れなかった記録が N 件あります」（操作なし。
///   注意を引く。出たとき・件数が変わったときに読み上げられる live region）
/// - 送信待ちがあれば `FcInlineNotice.info`「送信待ち N 件」（ふつうのこととして穏やかに）と操作「今すぐ送る」
///   （[onSendNow]）。[sending] の間は押せず（読み上げの操作も止める）、下端に進み具合の帯を出す
/// - 両方あれば、送れなかった知らせを上に、間を 8 空けて並べる。どちらも無ければ何も出さない（高さ 0）
/// - 文字の拡大では折り返して縦に伸びる（行数・高さを固定しない。操作は本文の下へ回る。FcInlineNotice）
class OutboxStatusNoticeView extends StatelessWidget {
  const OutboxStatusNoticeView({
    super.key,
    required this.pendingCount,
    required this.failedCount,
    this.sending = false,
    this.onSendNow,
    this.padding = EdgeInsets.zero,
  });

  /// 送信待ち（待ち＋送信中）の件数
  final int pendingCount;

  /// 送れなかった件数
  final int failedCount;

  /// 「今すぐ送る」の回が走っているか
  final bool sending;

  /// 「今すぐ送る」。null なら操作を出さない
  final VoidCallback? onSendNow;

  /// 知らせを出すときだけ付ける外側の余白
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final showPending = pendingCount > 0;
    final showFailed = failedCount > 0;
    if (!showPending && !showFailed) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showFailed)
            // key: 送信待ちの知らせが出入りしても、作り直さない（読み上げ直さない）
            FcInlineNotice.warning(
              key: const ValueKey('outbox-failed-notice'),
              message: '送れなかった記録が $failedCount 件あります',
              actionIcon: null,
            ),
          if (showFailed && showPending) const SizedBox(height: AppSpacing.sm),
          if (showPending)
            _PendingNotice(
              key: const ValueKey('outbox-pending-notice'),
              count: pendingCount,
              sending: sending,
              onSendNow: onSendNow,
            ),
        ],
      ),
    );
  }
}

/// 送信待ちの知らせ（「今すぐ送る」の回が走っている間は押せず、下端に進み具合の帯）
class _PendingNotice extends StatelessWidget {
  const _PendingNotice({
    super.key,
    required this.count,
    required this.sending,
    required this.onSendNow,
  });

  final int count;
  final bool sending;
  final VoidCallback? onSendNow;

  @override
  Widget build(BuildContext context) {
    // 回が終わるまで、押す・読み上げの操作を止める（形は変えないので、知らせが動かず読み上げの位置も保つ）
    return IgnorePointer(
      ignoring: sending,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          FcInlineNotice.info(
            message: '送信待ち $count 件',
            actionLabel: '今すぐ送る',
            onAction: onSendNow,
          ),
          if (sending)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.input),
                child: const Align(
                  alignment: Alignment.bottomCenter,
                  child: LinearProgressIndicator(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ============================================
// Previews
// ============================================

class _PreviewNotice extends StatelessWidget {
  const _PreviewNotice({
    required this.pendingCount,
    required this.failedCount,
    this.sending = false,
  });

  final int pendingCount;
  final int failedCount;
  final bool sending;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.of(context).background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.pageHorizontal),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutboxStatusNoticeView(
                pendingCount: pendingCount,
                failedCount: failedCount,
                sending: sending,
                onSendNow: () {},
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
              ),
              // タブの「〜を記録」のボタンの位置
              FcButton.block(label: '体重を記録', onPressed: () {}),
            ],
          ),
        ),
      ),
    );
  }
}

@Preview(name: 'OutboxStatusNotice - 送信待ちだけ')
Widget previewOutboxStatusNoticePending() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewNotice(pendingCount: 2, failedCount: 0),
  );
}

@Preview(name: 'OutboxStatusNotice - 両方')
Widget previewOutboxStatusNoticeBoth() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewNotice(pendingCount: 2, failedCount: 1),
  );
}

@Preview(name: 'OutboxStatusNotice - 今すぐ送るの回が走っている')
Widget previewOutboxStatusNoticeSending() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewNotice(pendingCount: 2, failedCount: 0, sending: true),
  );
}

@Preview(name: 'OutboxStatusNotice - 両方・ダーク・文字 2.0')
Widget previewOutboxStatusNoticeBothDarkLarge() {
  return const FcPreviewApp(
    brightness: Brightness.dark,
    textScale: 2.0,
    home: _PreviewNotice(pendingCount: 2, failedCount: 1),
  );
}
