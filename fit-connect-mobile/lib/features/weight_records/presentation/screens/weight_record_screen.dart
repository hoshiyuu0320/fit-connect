import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/features/auth/models/client_model.dart';
import 'package:fit_connect_mobile/features/goals/providers/goal_provider.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_failed_actions.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_status_notice.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/weight_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/features/weight_records/presentation/widgets/weight_format.dart';
import 'package:fit_connect_mobile/features/weight_records/providers/weight_records_provider.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 記録画面「体重」タブ本体。
///
/// 上に「体重を記録」（記録のシートを開く）、その下に期間の切り替え。
/// 現在 / 目標 / 目標まで、開始時・前回からの差、期間の平均・最高・最低・変動幅、推移のグラフ、
/// 最近の記録を並べる。**達成率（％）や進捗バーは出さない**（「目標まで X kg」に置き換え）。
/// 増減の符号で色分けしない。
///
/// 体重の記録は、このタブの記録のシート（直接記録）・メッセージ（#体重）・ヘルスケア連携から入る。
/// 最近の記録のうち、直接記録した行（`source == 'manual'`）だけを押せ、押すと編集のシート
/// （値・ひとこと・日時を直す・削除する）が開く。メッセージ・ヘルスケアから入った行は押せない
/// （「メッセージから」「ヘルスケアから」と小さく出す）。
///
/// 送信キュー（フェーズ10.4）: 「体重を記録」のすぐ上に、体重の送信待ち・送れなかった件数の知らせ
/// （[OutboxStatusNotice]。無ければ高さ 0）。最近の記録には、送信待ちの作成の行（期間の中のもの）を日時の順に混ぜ、
/// 届いている行には送信待ちの編集・削除を重ね、ラベル（「送信待ち」など）を出す。送れなかったものは、期間・10 件の
/// 絞り込みによらず必ず出す（一覧に元の行が無い項目は先頭、ほかは日時の順。直す・消す行を残す）。
/// グラフ・集計・上の大きなカードには送信待ちを入れない（届いてから）。
class WeightRecordScreen extends ConsumerStatefulWidget {
  const WeightRecordScreen({super.key});

  @override
  ConsumerState<WeightRecordScreen> createState() => _WeightRecordScreenState();
}

class _WeightRecordScreenState extends ConsumerState<WeightRecordScreen> {
  PeriodFilter _selectedPeriod = PeriodFilter.week;

  /// 体重の記録のシート（作成）を開く。保存のあとの読み直しは service が行う
  void _openCreateSheet() => showWeightRecordSheet(context);

  /// [record]（直接記録した行・送信待ちの作成・編集の値を重ねた行）の編集のシートを開く
  void _openEditSheet(WeightRecord record) =>
      showWeightRecordSheet(context, editing: record);

  /// 送れなかった項目 [item] を押したとき（ダイアログ）。[record] は「直して送る」で開く行
  /// （一覧に元の行が無い項目は null で、「直して送る」を出さない）
  void _openFailed(OutboxItem item, WeightRecord? record) =>
      handleOutboxFailedTap(
        context,
        ref,
        item: item,
        onFix: record == null
            ? null
            : () => showWeightRecordSheet(context, editing: record),
      );

  @override
  Widget build(BuildContext context) {
    final recordsAsync = ref.watch(
      weightRecordsProvider(period: _selectedPeriod),
    );
    final latestAsync = ref.watch(latestWeightRecordProvider);
    final goalAsync = ref.watch(currentGoalProvider);
    final outbox = ref.watch(outboxQueueProvider);

    return _WeightScrollView(
      period: _selectedPeriod,
      onPeriodChanged: (p) => setState(() => _selectedPeriod = p),
      onAddRecord: _openCreateSheet,
      notice: const OutboxStatusNotice(
        kind: RecordKind.weight,
        padding: _noticePadding,
      ),
      child: _WeightContent(
        period: _selectedPeriod,
        recordsAsync: recordsAsync,
        latestAsync: latestAsync,
        goalAsync: goalAsync,
        outbox: outbox,
        periodStart: _periodStartOf(_selectedPeriod),
        now: DateTime.now(),
        onAddRecord: _openCreateSheet,
        onEditRecord: _openEditSheet,
        onFailed: _openFailed,
        // 失敗したカードだけを読み直す
        onRetryRecords: () =>
            ref.invalidate(weightRecordsProvider(period: _selectedPeriod)),
        onRetryProfile: () {
          ref.invalidate(latestWeightRecordProvider);
          ref.invalidate(currentGoalProvider);
        },
      ),
    );
  }
}

/// 送信キューの件数の知らせの外側の余白（知らせを出すときだけ付く。下の「体重を記録」との間）
const EdgeInsets _noticePadding = EdgeInsets.only(bottom: AppSpacing.md);

/// 期間 [period] の始まり。一覧の provider（repository）が読む範囲と同じで、`recorded_at` がこれ以降の行。
/// 全期間は null（始まりなし）
DateTime? _periodStartOf(PeriodFilter period) =>
    period == PeriodFilter.all ? null : period.getStartDate();

/// 「体重を記録」＋ 期間セグメント ＋ 本文を縦に並べるスクロール領域。
///
/// 左右の余白は自分で持つ。下はナビぶん（`MediaQuery.padding.bottom`）を空ける。
/// 「体重を記録」のすぐ上に [notice]（送信キューの件数の知らせ）を置く。
class _WeightScrollView extends StatelessWidget {
  const _WeightScrollView({
    required this.period,
    required this.onPeriodChanged,
    required this.onAddRecord,
    this.notice,
    required this.child,
  });

  final PeriodFilter period;
  final ValueChanged<PeriodFilter> onPeriodChanged;

  /// 「体重を記録」を押したとき（記録のシートを開く）
  final VoidCallback onAddRecord;

  /// 「体重を記録」のすぐ上に置く、送信キューの件数の知らせ（[OutboxStatusNotice]。何も無ければ高さ 0）
  final Widget? notice;
  final Widget child;

  /// 選べる期間（今日は除く。今週 / 今月 / 3ヶ月 / 全期間）
  static final List<PeriodFilter> periods =
      PeriodFilter.values.where((p) => p != PeriodFilter.today).toList();

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    final notice = this.notice;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        horizontal,
        0,
        horizontal,
        MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (notice != null) notice,
        RecordEntryButton(kind: RecordKind.weight, onPressed: onAddRecord),
        const SizedBox(height: AppSpacing.cardGap),
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: '期間',
          child: FcSegmentedControl<PeriodFilter>(
            items: [
              for (final p in periods)
                FcSegmentedItem<PeriodFilter>(value: p, label: p.label),
            ],
            selected: period,
            onChanged: onPeriodChanged,
          ),
        ),
        const SizedBox(height: AppSpacing.cardGap),
        child,
      ],
    );
  }
}

bool _failed(AsyncValue<Object?> value) => value.hasError;

bool _pending(AsyncValue<Object?> value) =>
    !value.hasValue && !value.hasError;

/// 体重タブの本文。記録がまったく無ければ空の状態（送信待ちの行があれば、空の状態の代わりに最近の記録）。
///
/// 読み込みと失敗は**カードごと**に扱う（失敗したカードだけ「読み込めませんでした」と再試行を出し、
/// ほかのカードは出し続ける）:
/// - 上の大きなカード: 最新の体重・目標が必要。読めなければカードごとエラー。
///   期間の記録だけ読めないときは、現在・目標・目標まで・開始時からは出し、前回から・期間の集計は「—」
/// - 「体重の推移」と「最近の記録」: 期間の記録が必要。読めなければ推移のカードがエラー。
///   最近の記録は、そのときも送信待ちの行（作成の行・元の行が無い項目）だけは出す（届いている行が無いだけ）
///
/// 送信キュー（[outbox]）は最近の記録にだけ重ねる（[_RecentEntries]）。上のカード・推移・集計は届いた行だけ
class _WeightContent extends StatelessWidget {
  const _WeightContent({
    required this.period,
    required this.recordsAsync,
    required this.latestAsync,
    required this.goalAsync,
    this.outbox = OutboxSnapshot.empty,
    this.periodStart,
    required this.now,
    this.onAddRecord,
    this.onEditRecord,
    required this.onFailed,
    this.onRetryRecords,
    this.onRetryProfile,
  });

  final PeriodFilter period;

  /// 期間内の記録（新しい順）
  final AsyncValue<List<WeightRecord>> recordsAsync;

  /// いちばん新しい記録（期間に関係なく）
  final AsyncValue<WeightRecord?> latestAsync;
  final AsyncValue<Client?> goalAsync;

  /// 送信キュー（ログインしているアカウントの項目）。最近の記録に送信待ちの行・ラベルを重ねる
  final OutboxSnapshot outbox;

  /// 期間の始まり（[_periodStartOf]。全期間は null）。送信待ちの作成の行は、日時がこれより前なら出さない
  /// （送れなかった作成の行は期間によらず出す）
  final DateTime? periodStart;
  final DateTime now;

  /// 記録がまだ無いときの「記録する」（記録のシートを開く）。null なら出さない
  final VoidCallback? onAddRecord;

  /// 最近の記録の、編集できる行（直接記録した行・送信待ちの作成・編集の行）を押したとき（編集のシートを開く）。
  /// null なら行を押せない
  final ValueChanged<WeightRecord>? onEditRecord;

  /// 最近の記録の、送れなかった行を押したとき（ダイアログ）。record は「直して送る」で開く行
  /// （一覧に元の行が無い項目は null）
  final void Function(OutboxItem item, WeightRecord? record) onFailed;

  /// 期間の記録の「再試行」
  final VoidCallback? onRetryRecords;

  /// 最新の体重・目標の「再試行」
  final VoidCallback? onRetryProfile;

  /// 「9月の記録 7件から計算」の「9月」にあたる言葉
  String get _periodWord {
    switch (period) {
      case PeriodFilter.today:
        return '今日';
      case PeriodFilter.week:
        return '今週';
      case PeriodFilter.month:
        return '${now.month}月';
      case PeriodFilter.threeMonths:
        return '直近3ヶ月';
      case PeriodFilter.all:
        return '全期間';
    }
  }

  @override
  Widget build(BuildContext context) {
    final recordsFailed = _failed(recordsAsync);
    final records = recordsFailed ? null : recordsAsync.valueOrNull;
    final goalFailed = _failed(goalAsync);

    // 最近の記録: 届いている行に送信キューを重ねる（期間の記録が読めていなければ、送信待ちの行だけ）
    final recent = _RecentEntries.of(
      outbox,
      records: records ?? const <WeightRecord>[],
      periodStart: periodStart,
    );

    // 最新の体重も期間の記録も読めていて、どちらも無い
    if (!recordsFailed &&
        !_failed(latestAsync) &&
        records != null &&
        latestAsync.hasValue &&
        latestAsync.requireValue == null &&
        records.isEmpty) {
      // 送信待ちの行があれば、空の状態の代わりにその行を出す（上のカード・推移は届いてから）
      if (recent.isNotEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _recentSection(recent),
        );
      }
      return FcStateMessage.empty(
        title: 'まだ記録がありません',
        message: '体重を記録すると、ここに推移が表示されます。',
        actionLabel: onAddRecord == null ? null : '記録する',
        actionIcon: LucideIcons.plus,
        onAction: onAddRecord,
      );
    }

    // 上の大きなカード
    final Widget summary;
    if (_failed(latestAsync) || goalFailed) {
      summary = _CardError(
        message: '現在の体重と目標を読み込めませんでした。通信の状態を確認して、もう一度お試しください。',
        onRetry: onRetryProfile,
      );
    } else if (_pending(latestAsync) ||
        _pending(goalAsync) ||
        _pending(recordsAsync)) {
      summary = const _SummarySkeleton();
    } else {
      summary = _SummaryCard(
        records: records,
        latest: latestAsync.requireValue,
        goal: goalAsync.requireValue,
        periodWord: _periodWord,
      );
    }

    // 体重の推移のカード
    final Widget trend;
    if (recordsFailed) {
      trend = _CardError(
        message: '体重の推移と最近の記録を読み込めませんでした。通信の状態を確認して、もう一度お試しください。',
        onRetry: onRetryRecords,
      );
    } else if (_pending(recordsAsync) || _pending(goalAsync)) {
      trend = const _TrendSkeleton();
    } else {
      trend = _TrendCard(
        records: records!,
        // 目標が読めなかったときは、目標線なしで推移だけ出す
        target: goalFailed ? null : goalAsync.requireValue?.targetWeight,
        periodWord: _periodWord,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        summary,
        const SizedBox(height: AppSpacing.cardGap),
        trend,
        // 読み込み中（まだ一度も読めていない）は出さない。読めなかったときも、送信待ちの行は出す
        if (!_pending(recordsAsync) && recent.isNotEmpty)
          ..._recentSection(recent),
      ],
    );
  }

  /// 「最近の記録」の見出しと行
  List<Widget> _recentSection(_RecentEntries recent) => [
        const FcSectionTitle('最近の記録'),
        const SizedBox(height: AppSpacing.cardGap),
        _RecentRecords(
          entries: recent,
          onEdit: onEditRecord,
          onFailed: onFailed,
        ),
      ];
}

/// カードひとつぶんの読み込み失敗（失敗した理由の文字は出さない）
class _CardError extends StatelessWidget {
  const _CardError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return FcStateMessage.error(
      title: '読み込めませんでした',
      message: message,
      actionLabel: onRetry == null ? null : '再試行',
      onAction: onRetry,
    );
  }
}

/// 数値を横に並べる格子（正本の `grid-template-columns: repeat(auto-fit, minmax(Npx, 1fr))`）。
///
/// 収まる列数だけ等幅で並べ、足りなければ次の行へ積み直す。
/// 文字拡大のときは最小幅も拡大に合わせて広げる（収まらない文字を縮めず、行を増やして逃がす）。
class _AutoFitGrid extends StatelessWidget {
  const _AutoFitGrid({
    required this.minItemWidth,
    required this.gap,
    required this.children,
  });

  final double minItemWidth;
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
        final minWidth = minItemWidth * scale;
        final fit = ((constraints.maxWidth + gap) / (minWidth + gap)).floor();
        final columns = math.max(1, math.min(children.length, fit));

        final rows = <Widget>[];
        for (var start = 0; start < children.length; start += columns) {
          final slice = children.skip(start).take(columns).toList();
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var c = 0; c < columns; c++) ...[
                  if (c > 0) SizedBox(width: gap),
                  Expanded(
                    child: c < slice.length ? slice[c] : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) SizedBox(height: gap),
              rows[i],
            ],
          ],
        );
      },
    );
  }
}

/// 平均・最高・最低・変動幅の 1 つ（ラベル caption ＋ 値 17 / 500 ＋ 単位 caption）
class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;

  /// kg の値（小数 1 桁）。null は「—」（記録がない）
  final String? value;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final valueStyle = AppTextStyles.exerciseName(context).copyWith(
      fontFeatures: AppTextStyles.tabularFigures,
      color: value == null ? colors.textSecondary : colors.textPrimary,
    );
    final unitStyle = AppTextStyles.caption(context);

    return Semantics(
      container: true,
      label: '$label ${value == null ? '記録なし' : '$value kg'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: AppTextStyles.caption(context)),
          Text.rich(
            TextSpan(
              style: valueStyle,
              children: [
                TextSpan(text: value ?? '—'),
                if (value != null) ...[
                  const WidgetSpan(child: SizedBox(width: 2)),
                  TextSpan(text: 'kg', style: unitStyle),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 上の大きなカード（現在 / 目標 / 目標まで → 開始時・前回から → 平均・最高・最低・変動幅）
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.records,
    required this.latest,
    required this.goal,
    required this.periodWord,
  });

  /// 期間内の記録（新しい順）。**null は読み込めなかった**（空リストの「記録なし」とは別）
  final List<WeightRecord>? records;
  final WeightRecord? latest;
  final Client? goal;
  final String periodWord;

  @override
  Widget build(BuildContext context) {
    final records = this.records;
    final current = latest?.weight;
    final target = goal?.targetWeight;

    // 開始時の体重: 目標に設定された開始時の体重。無ければ期間内の最古の記録（現行どおり）
    final oldest = (records == null || records.isEmpty) ? null : records.last.weight;
    final initial = goal?.initialWeight ?? oldest;
    final fromStart =
        (current != null && initial != null) ? current - initial : null;
    final fromPrevious = (records != null && records.length >= 2)
        ? records[0].weight - records[1].weight
        : null;

    // 目標まで（減量・増量の両方）。届いた・超えたときは静かに文言だけで伝える（色や演出は付けない）
    String remainingLabel = '目標まで';
    String remainingValue = '—';
    String? remainingUnit;
    String? remainingCaption;
    if (current != null && target != null) {
      final isLossGoal = (initial ?? current) > target;
      final reached = isLossGoal ? current <= target : current >= target;
      final diff = (current - target).abs();
      remainingValue = formatKg(diff);
      remainingUnit = 'kg';
      if (reached) {
        remainingCaption = '目標に届きました';
        if (diff != 0) remainingLabel = '目標との差';
      }
    }

    // 期間の平均・最高・最低・変動幅（記録から計算。weightStatsProvider と同じ集計）
    String? average;
    String? highest;
    String? lowest;
    String? spread;
    if (records != null && records.isNotEmpty) {
      final weights = records.map((r) => r.weight).toList();
      final sum = weights.reduce((a, b) => a + b);
      final maxWeight = weights.reduce(math.max);
      final minWeight = weights.reduce(math.min);
      average = formatKg(sum / weights.length);
      highest = formatKg(maxWeight);
      lowest = formatKg(minWeight);
      spread = formatKg(maxWeight - minWeight);
    }

    return FcCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AutoFitGrid(
            minItemWidth: 88,
            gap: AppSpacing.md,
            children: [
              FcStat(
                label: '現在',
                value: current == null ? '—' : formatKg(current),
                unit: current == null ? null : 'kg',
              ),
              FcStat(
                label: '目標',
                value: target == null ? '未設定' : formatKg(target),
                unit: target == null ? null : 'kg',
              ),
              FcStat(
                label: remainingLabel,
                value: remainingValue,
                unit: remainingUnit,
                caption: remainingCaption,
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.lg),
            child: FcSeparator(),
          ),
          _AutoFitGrid(
            minItemWidth: 120,
            gap: AppSpacing.md,
            children: [
              FcStat(
                label: '開始時から',
                value: fromStart == null ? '—' : formatSignedKg(fromStart),
                unit: fromStart == null ? null : 'kg',
                size: FcNumSize.compact,
              ),
              FcStat(
                label: '前回から',
                value: fromPrevious == null ? '—' : formatSignedKg(fromPrevious),
                unit: fromPrevious == null ? null : 'kg',
                size: FcNumSize.compact,
              ),
            ],
          ),
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.md),
            child: FcSeparator(),
          ),
          _AutoFitGrid(
            minItemWidth: 64,
            gap: AppSpacing.sm,
            children: [
              _MiniStat(label: '平均', value: average),
              _MiniStat(label: '最高', value: highest),
              _MiniStat(label: '最低', value: lowest),
              _MiniStat(label: '変動幅', value: spread),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              records == null
                  ? 'この期間の記録を読み込めませんでした'
                  : records.isEmpty
                      ? 'この期間の記録はありません'
                      : '$periodWordの記録 ${records.length}件から計算',
              style: AppTextStyles.caption(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// 「体重の推移」のカード（折れ線グラフ。目標があれば破線とラベル）
class _TrendCard extends StatelessWidget {
  const _TrendCard({
    required this.records,
    required this.target,
    required this.periodWord,
  });

  final List<WeightRecord> records;
  final double? target;
  final String periodWord;

  @override
  Widget build(BuildContext context) {
    // 古い順に並べる
    final chronological = records.reversed.toList();
    final labels = chartLabelIndices(chronological.length);
    final points = [
      for (var i = 0; i < chronological.length; i++)
        FcChartPoint(
          chronological[i].weight,
          label: labels.contains(i)
              ? formatMonthDay(chronological[i].recordedAt)
              : null,
        ),
    ];

    return FcCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              '体重の推移',
              style: AppTextStyles.body(context)
                  .copyWith(fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (points.isEmpty)
            Text(
              'この期間の体重の記録はありません。',
              style: AppTextStyles.supplement(context),
            )
          else
            FcLineChart(
              data: points,
              goal: target,
              goalLabel: target == null ? null : '目標 ${formatKg(target!)} kg',
              height: 170,
              semanticLabel:
                  '$periodWordの体重の推移、${formatKg(chronological.first.weight)} kgから${formatKg(chronological.last.weight)} kg',
            ),
        ],
      ),
    );
  }
}

/// 最近の記録に出す行の数（これより後ろの送れなかった行と、一覧に元の行が無い送れなかった項目は、数えずに出す）
const int _recentLimit = 10;

/// 最近の記録に出すもの: 届いている行（期間の記録）に、送信キューの体重の項目を重ねたもの
/// （[weightOutboxOverlay]。重ね方・ラベルの決め方は outbox_display.dart）。
///
/// 送れなかったものは、期間・件数の絞り込みによらず必ず出す（件数の知らせ「送れなかった記録が N 件あります」に
/// 数えたものに、直す・消す行を残す）:
/// - [failedWithoutRow]: 一覧に元の行が無い、送れなかった項目。期間によらず先頭に出す
/// - [rows]: 作成の行（送信待ちは期間の中のものだけ。送れなかった作成は期間によらず）と届いている行
///   （送信待ち・送れなかった編集・削除を重ねたもの）を、日時の新しい順に混ぜたもの。並べ替えは安定で、
///   同じ日時は作成の行を先に。新しい [_recentLimit] 件と、それより後ろの送れなかった行（日時の順のまま続ける）
class _RecentEntries {
  const _RecentEntries._({required this.failedWithoutRow, required this.rows});

  /// [records] は一覧に出す届いている行（期間の記録。読めていなければ空）。重ねるときと decorate で同じものを使う。
  /// 送信待ちの作成の行は、日時が [periodStart] より前なら出さない（一覧の provider が読む範囲と同じ = 届いた行と
  /// 同じ見え方。null は全期間）。送れなかった作成の行は、期間によらず出す
  factory _RecentEntries.of(
    OutboxSnapshot outbox, {
    required List<WeightRecord> records,
    required DateTime? periodStart,
  }) {
    final overlay = weightOutboxOverlay(outbox, records: records);
    final merged = [
      for (final entry in overlay.leading)
        if (entry.isFailed ||
            periodStart == null ||
            !entry.record.recordedAt.isBefore(periodStart))
          entry,
      for (final record in records) overlay.decorate(record),
    ];
    // 日時の新しい順（List.sort は安定でないので、同じ日時は元の並び = 作成の行が先）
    final order = List<int>.generate(merged.length, (i) => i)
      ..sort((a, b) {
        final byDate =
            merged[b].record.recordedAt.compareTo(merged[a].record.recordedAt);
        return byDate != 0 ? byDate : a.compareTo(b);
      });
    return _RecentEntries._(
      failedWithoutRow: overlay.failedWithoutRow,
      rows: [
        // 新しい 10 件と、それより後ろの送れなかった行（10 件の数には入れない）
        for (final (position, i) in order.indexed)
          if (position < _recentLimit || merged[i].isFailed) merged[i],
      ],
    );
  }

  /// 一覧に元の行が無い、送れなかった項目（キューの並び）
  final List<OutboxItem> failedWithoutRow;

  /// 作成の行と届いている行（日時の新しい順。新しい [_recentLimit] 件と、それより後ろの送れなかった行）
  final List<OutboxListEntry<WeightRecord>> rows;

  bool get isNotEmpty => failedWithoutRow.isNotEmpty || rows.isNotEmpty;
}

/// 最近の記録。一覧に元の行が無い、送れなかった項目（[OutboxFailedRow]）を先頭に、そのあとに作成の行と
/// 届いている行を日時の新しい順に混ぜた 10 件と、それより後ろの送れなかった行（[_RecentEntries]）。
/// 行 = 日時 ＋ 送信キューのラベル・出どころ・ひとこと / 右に値。
///
/// - ラベル（「送信待ち」「変更を送信待ち」「削除を送信待ち」「送れませんでした」）は補足の行の先頭に、
///   文字とアイコンで出し（[OutboxRowStatusLabel]。色だけで伝えない）、読み上げの最後にも足す
/// - 押して編集できる行（右に矢印。押すと [onEdit] で編集のシート）: 直接記録した行（`source == 'manual'`）と、
///   送信待ちの作成・編集の行。読み上げは「12月5日（金）7:30、61.1 kg、ひとこと。送信待ち。編集する」
///   （ラベルの無い行は「…、ひとこと。編集する」）
/// - 送れなかった行（右に矢印。押すと [onFailed] でダイアログ）。読み上げは「…。送れませんでした」
///   （「編集する」は付けない）
/// - 押せない行（矢印なし。読み上げでもボタンにしない）: 削除を送信待ちの行（読み上げは「…。削除を送信待ち」）と、
///   メッセージ・ヘルスケアから入った行（出どころ「メッセージから」「ヘルスケアから」を小さく出す）。
///   直接記録の行には出どころを出さない
/// - 行の key は記録の id（元の行が無い項目は項目の id）。届いても・並びが変わっても、行の状態が混ざらない
class _RecentRecords extends StatelessWidget {
  const _RecentRecords({
    required this.entries,
    this.onEdit,
    required this.onFailed,
  });

  final _RecentEntries entries;

  /// 編集できる行を押したとき。null なら行を押せない
  final ValueChanged<WeightRecord>? onEdit;

  /// 送れなかった行を押したとき（record は「直して送る」で開く行。元の行が無い項目は null）
  final void Function(OutboxItem item, WeightRecord? record) onFailed;

  /// 出どころの小さなラベル（直接記録 `manual` は出さない）
  static String? _sourceLabel(String source) {
    switch (source) {
      case 'message':
        return 'メッセージから';
      case 'healthkit':
        return 'ヘルスケアから';
      default:
        return null;
    }
  }

  static String? _note(WeightRecord record) {
    final note = record.notes?.trim();
    return note == null || note.isEmpty ? null : note;
  }

  /// 送信待ちの作成の行・届いている行
  Widget _entryRow(OutboxListEntry<WeightRecord> entry) {
    final record = entry.record;
    final label = entry.label;
    final title = formatJpDateTime(record.recordedAt);
    final value = '${formatKg(record.weight)} kg';
    final caption = [
      _sourceLabel(record.source),
      _note(record),
    ].whereType<String>().join(' · ').nullIfEmpty;

    // 読み上げ: 日時・値・補足、ラベルがあればそのあとに
    final spoken = [title, value, if (caption != null) caption].join('、');
    final spokenWithLabel = label == null ? spoken : '$spoken。${label.text}';

    final onEdit = this.onEdit;
    final VoidCallback? onTap;
    final String? semanticLabel;
    if (entry.isFailed) {
      final item = entry.item!;
      onTap = () => onFailed(item, record);
      semanticLabel = spokenWithLabel;
    } else if (entry.canEdit && onEdit != null) {
      onTap = () => onEdit(record);
      semanticLabel = '$spokenWithLabel。編集する';
    } else {
      onTap = null;
      // ラベルの無い行は、行が日時・補足・値から読み上げを作る（今のまま）
      semanticLabel = label == null ? null : spokenWithLabel;
    }

    return FcListRow(
      key: ValueKey(entry.id),
      density: FcRowDensity.record,
      title: title,
      status: label == null ? null : OutboxRowStatusLabel(label: label),
      caption: caption,
      trailing: FcRowValue.text(value),
      onTap: onTap,
      semanticLabel: semanticLabel,
    );
  }

  @override
  Widget build(BuildContext context) {
    return FcRowsCard(
      children: [
        for (final item in entries.failedWithoutRow)
          OutboxFailedRow(
            key: ValueKey(item.id),
            item: item,
            onTap: () => onFailed(item, null),
          ),
        for (final entry in entries.rows) _entryRow(entry),
      ],
    );
  }
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}

/// 読み込み中の上の大きなカード（配置を保つ）
class _SummarySkeleton extends StatelessWidget {
  const _SummarySkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '読み込み中',
      child: const FcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: _StatSkeleton()),
                SizedBox(width: AppSpacing.md),
                Expanded(child: _StatSkeleton()),
                SizedBox(width: AppSpacing.md),
                Expanded(child: _StatSkeleton()),
              ],
            ),
            SizedBox(height: AppSpacing.xxl),
            FcSkeleton.line(width: 180),
            SizedBox(height: AppSpacing.md),
            FcSkeleton.line(width: 220),
          ],
        ),
      ),
    );
  }
}

/// 読み込み中の「体重の推移」カード（配置を保つ）
class _TrendSkeleton extends StatelessWidget {
  const _TrendSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: '読み込み中',
      child: const FcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FcSkeleton.line(width: 96),
            SizedBox(height: AppSpacing.md),
            FcSkeleton(height: 170, radius: AppRadius.input),
          ],
        ),
      ),
    );
  }
}

class _StatSkeleton extends StatelessWidget {
  const _StatSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FcSkeleton(width: 40, height: 12),
        SizedBox(height: AppSpacing.sm),
        FcSkeleton(width: 64, height: 26, radius: 8),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Previews
// ---------------------------------------------------------------------------

/// 正本 `record-screens.js` のサンプル（9/13 時点・今月）。
/// 直接記録（manual。押せて右に矢印）・メッセージ・ヘルスケアの行を混ぜる
List<WeightRecord> _sampleRecords() {
  const rows = <(int, int, int, double, String, String?)>[
    (13, 7, 30, 62.4, 'manual', '朝イチ'),
    (11, 7, 25, 62.3, 'message', null),
    (9, 7, 40, 62.2, 'manual', null),
    (7, 7, 35, 62.1, 'message', null),
    (5, 7, 30, 61.7, 'healthkit', null),
    (3, 7, 20, 61.8, 'message', null),
    (1, 7, 15, 61.6, 'message', null),
  ];
  return [
    for (final (day, hour, minute, weight, source, note) in rows)
      WeightRecord(
        id: 'sample-$day',
        clientId: 'client-1',
        weight: weight,
        notes: note,
        recordedAt: DateTime(2026, 9, day, hour, minute),
        source: source,
        createdAt: DateTime(2026, 9, day, hour, minute),
        updatedAt: DateTime(2026, 9, day, hour, minute),
      ),
  ];
}

Client _sampleGoal() => Client(
      clientId: 'client-1',
      name: '佐藤',
      trainerId: 'trainer-1',
      initialWeight: 61.0,
      targetWeight: 65.0,
      createdAt: DateTime(2026, 8, 1),
    );

/// 送信キューのサンプル（体重の項目。[_sampleRecords] の行に重ねる）。
///
/// 送信待ちの作成（9/13 21:10。押した時刻）・直接記録の行（9/9）の変更・直接記録の行（9/13）の削除・
/// 送れなかった作成（9/12。選んだ日時）・一覧に元の行が無い、送れなかった変更（ほかの端末で消された記録）。
/// [createOnly] なら送信待ちの作成だけ（記録が 1 件も無いときの見本）
OutboxSnapshot _sampleOutbox({bool createOnly = false}) {
  final pressedAt = DateTime(2026, 9, 13, 21, 10);
  OutboxItem item(
    String id, {
    required OutboxOperation operation,
    required String recordId,
    Map<String, Object?> values = const {},
    DateTime? recordedAt,
    String? failedReason,
  }) =>
      OutboxItem(
        id: id,
        uid: 'preview-user',
        clientId: 'client-1',
        kind: RecordKind.weight,
        operation: operation,
        recordId: recordId,
        values: values,
        recordedAt: recordedAt,
        pressedAt: pressedAt,
        state: failedReason == null ? OutboxState.pending : OutboxState.failed,
        attempts: failedReason == null ? 0 : 1,
        lastReason: failedReason,
        queuedAt: pressedAt,
      );

  final create = item(
    'outbox-create',
    operation: OutboxOperation.create,
    recordId: 'queued-1',
    values: const {'weight': 62.5, 'notes': '夜'},
  );
  return OutboxSnapshot(
    uid: 'preview-user',
    loaded: true,
    items: createOnly
        ? [create]
        : [
            create,
            item(
              'outbox-update',
              operation: OutboxOperation.update,
              recordId: 'sample-9',
              values: const {'weight': 62.0},
            ),
            item(
              'outbox-delete',
              operation: OutboxOperation.delete,
              recordId: 'sample-13',
            ),
            item(
              'outbox-failed',
              operation: OutboxOperation.create,
              recordId: 'queued-2',
              values: const {'weight': 61.9},
              recordedAt: DateTime(2026, 9, 12, 7, 30),
              failedReason: OutboxFailureReason.rejected,
            ),
            item(
              'outbox-missing',
              operation: OutboxOperation.update,
              recordId: 'deleted-elsewhere',
              values: const {'weight': 61.8},
              failedReason: OutboxFailureReason.notFound,
            ),
          ],
  );
}

class _PreviewWeight extends StatelessWidget {
  const _PreviewWeight({
    this.empty = false,
    this.loading = false,
    this.recordsFailed = false,
    this.outbox = OutboxSnapshot.empty,
  });

  final bool empty;
  final bool loading;

  /// 期間の記録だけ読み込めなかった（ほかのカードは出し続ける）
  final bool recordsFailed;

  /// 送信キュー（件数の知らせと、最近の記録の送信待ちの行）
  final OutboxSnapshot outbox;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final records = empty ? <WeightRecord>[] : _sampleRecords();
    final AsyncValue<List<WeightRecord>> recordsAsync = loading
        ? const AsyncValue.loading()
        : recordsFailed
            ? AsyncValue.error(Exception('preview'), StackTrace.empty)
            : AsyncValue.data(records);
    final AsyncValue<WeightRecord?> latestAsync = loading
        ? const AsyncValue.loading()
        : AsyncValue.data(records.isEmpty ? null : records.first);
    final AsyncValue<Client?> goalAsync = loading
        ? const AsyncValue.loading()
        : AsyncValue.data(empty ? null : _sampleGoal());

    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        child: _WeightScrollView(
          period: PeriodFilter.month,
          onPeriodChanged: (_) {},
          onAddRecord: () {},
          notice: OutboxStatusNoticeView(
            pendingCount: outbox.pendingCountOf(RecordKind.weight),
            failedCount: outbox.failedCountOf(RecordKind.weight),
            onSendNow: () {},
            padding: _noticePadding,
          ),
          child: _WeightContent(
            period: PeriodFilter.month,
            recordsAsync: recordsAsync,
            latestAsync: latestAsync,
            goalAsync: goalAsync,
            outbox: outbox,
            periodStart: DateTime(2026, 9, 1),
            now: DateTime(2026, 9, 13),
            onAddRecord: () {},
            onEditRecord: (_) {},
            onFailed: (_, __) {},
            onRetryRecords: () {},
            onRetryProfile: () {},
          ),
        ),
      ),
    );
  }
}

@Preview(name: 'WeightRecordScreen - 通常')
Widget previewWeightRecordScreenNormal() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewWeight(),
  );
}

@Preview(name: 'WeightRecordScreen - 記録なし')
Widget previewWeightRecordScreenEmpty() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewWeight(empty: true),
  );
}

@Preview(name: 'WeightRecordScreen - 読込中')
Widget previewWeightRecordScreenLoading() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewWeight(loading: true),
  );
}

@Preview(name: 'WeightRecordScreen - 推移だけ読み込めない')
Widget previewWeightRecordScreenRecordsFailed() {
  return const FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewWeight(recordsFailed: true),
  );
}

@Preview(name: 'WeightRecordScreen - ダーク・文字特大')
Widget previewWeightRecordScreenDarkLarge() {
  return const FcPreviewApp(
    brightness: Brightness.dark,
    textScale: 1.35,
    home: _PreviewWeight(),
  );
}

@Preview(name: 'WeightRecordScreen - 送信待ちの行（4つのラベル）と件数の知らせ')
Widget previewWeightRecordScreenOutbox() {
  return FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewWeight(outbox: _sampleOutbox()),
  );
}

@Preview(name: 'WeightRecordScreen - 送信待ちの行と件数の知らせ・ダーク')
Widget previewWeightRecordScreenOutboxDark() {
  return FcPreviewApp(
    brightness: Brightness.dark,
    home: _PreviewWeight(outbox: _sampleOutbox()),
  );
}

@Preview(name: 'WeightRecordScreen - 送信待ちの行と件数の知らせ・文字 2.0')
Widget previewWeightRecordScreenOutboxLargeText() {
  return FcPreviewApp(
    brightness: Brightness.light,
    textScale: 2.0,
    home: _PreviewWeight(outbox: _sampleOutbox()),
  );
}

@Preview(name: 'WeightRecordScreen - 記録なし・送信待ちの作成だけ')
Widget previewWeightRecordScreenEmptyWithOutbox() {
  return FcPreviewApp(
    brightness: Brightness.light,
    home: _PreviewWeight(empty: true, outbox: _sampleOutbox(createOnly: true)),
  );
}
