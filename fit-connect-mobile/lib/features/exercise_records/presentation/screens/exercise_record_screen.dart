import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/completed_workout_card.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_kind.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_month_calendar.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_record_card.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_week_calendar.dart';
import 'package:fit_connect_mobile/features/exercise_records/providers/exercise_records_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_failed_actions.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_status_notice.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/exercise_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/features/workout/models/workout_assignment_model.dart';
import 'package:fit_connect_mobile/features/workout/presentation/workout_completion_message.dart';
import 'package:fit_connect_mobile/features/workout/providers/workout_provider.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

// ============================================
// 一覧の 1 件（運動の記録 / プランの完了）
// ============================================

/// 運動の記録のカードを押したときの動き（行 [entry] で決める。null を返すと押せない）
typedef _RecordTap = VoidCallback? Function(
  OutboxListEntry<ExerciseRecord> entry,
);

/// 一覧・合計・カレンダーで同じように扱うための 1 件。
/// 運動の記録（`exercise_records`。一覧では送信キューの作成の項目から作った行も）と、
/// 完了したプラン（`workout_assignments`）を並べて見せる。
sealed class _Activity {
  const _Activity();

  /// 一覧の行の key
  String get id;

  /// 並び替え（新しい順）に使う日時
  DateTime get at;

  /// 系統（筋トレ / 有酸素 / その他）。プランの完了は筋トレ
  ExerciseKind get kind;

  /// 消費カロリー（入力が無ければ null）
  double? get calories;

  /// 送れなかった行か（ラベル「送れませんでした」の運動の記録の行）。一覧では期間・種類の絞り込みによらず出す。
  /// プランの完了・届いている行のまま（[_RecordActivity.delivered]）は false
  bool get isFailed => false;

  /// 一覧のカード。[onTapOf] は運動の記録のカードを押したときの動き（null なら押せない）
  Widget buildCard({_RecordTap? onTapOf});
}

/// 運動の記録の 1 件。[entry] は送信キューを重ねた行（送信待ちの作成の項目から作った行も同じ形）。
/// 合計・カレンダーには、重ねる前の届いている行（[_RecordActivity.delivered]）を使う
class _RecordActivity extends _Activity {
  const _RecordActivity(this.entry);

  /// 届いている行 [record] のまま（送信キューを重ねない。押せるのは直接記録した記録だけ）
  _RecordActivity.delivered(ExerciseRecord record)
      : entry = OutboxListEntry(
          id: record.id,
          record: record,
          canEdit: record.source == 'manual',
        );

  final OutboxListEntry<ExerciseRecord> entry;

  ExerciseRecord get record => entry.record;

  /// 記録の id から作る（送信待ちの作成の行と、届いたあとの行で同じ key）
  @override
  String get id => 'record-${entry.id}';

  @override
  DateTime get at => record.recordedAt;

  @override
  ExerciseKind get kind => exerciseKindOf(record.exerciseType);

  @override
  double? get calories => record.calories;

  @override
  bool get isFailed => entry.isFailed;

  /// ラベルは送信キューの状態（[OutboxListEntry.label]）。押せるかは [onTapOf] が決める
  @override
  Widget buildCard({_RecordTap? onTapOf}) => ExerciseRecordCard(
        key: ValueKey(id),
        record: record,
        label: entry.label,
        onTap: onTapOf?.call(entry),
      );
}

class _PlanActivity extends _Activity {
  const _PlanActivity(this.assignment);

  final WorkoutAssignment assignment;

  @override
  String get id => 'plan-${assignment.id}';

  @override
  DateTime get at => completedWorkoutDate(assignment);

  @override
  ExerciseKind get kind => ExerciseKind.strength;

  @override
  double? get calories => assignment.calories?.toDouble();

  /// プランの完了は押せない（運動の記録ではないので、記録のシートでは直せない）
  @override
  Widget buildCard({_RecordTap? onTapOf}) =>
      CompletedWorkoutCard(key: ValueKey(id), assignment: assignment);
}

/// [activities] を日時の新しい順に並べる（安定した並べ替え。同じ日時は渡した順のまま）
List<_Activity> _newestFirst(List<_Activity> activities) {
  final indexed = activities.indexed.toList()
    ..sort((a, b) {
      final byDate = b.$2.at.compareTo(a.$2.at);
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
  return [for (final (_, activity) in indexed) activity];
}

/// 期間の合計（種類フィルタの影響を受けない、その期間のぜんぶ）
class _Totals {
  const _Totals({
    required this.total,
    required this.strength,
    required this.cardio,
    required this.calories,
    required this.calorieEntries,
  });

  factory _Totals.of(List<_Activity> activities) {
    var strength = 0;
    var cardio = 0;
    var calories = 0.0;
    var entries = 0;
    for (final activity in activities) {
      switch (activity.kind) {
        case ExerciseKind.strength:
          strength++;
        case ExerciseKind.cardio:
          cardio++;
        case ExerciseKind.other:
          break;
      }
      final kcal = activity.calories;
      if (kcal != null) {
        calories += kcal;
        entries++;
      }
    }
    return _Totals(
      total: activities.length,
      strength: strength,
      cardio: cardio,
      calories: calories,
      calorieEntries: entries,
    );
  }

  final int total;
  final int strength;
  final int cardio;

  /// 入力があった分の消費カロリーの合計
  final double calories;

  /// 消費カロリーの入力があった件数（0 なら「未記録」）
  final int calorieEntries;
}

/// 種類フィルタ（すべて / 筋トレ / 有酸素）
enum _KindFilter {
  all('すべて', null),
  strength('筋トレ', ExerciseKind.strength),
  cardio('有酸素', ExerciseKind.cardio);

  const _KindFilter(this.label, this.kind);

  final String label;
  final ExerciseKind? kind;
}

/// ワークアウトの完了報告（メッセージ）から作られた運動の記録か。
/// 元のメッセージ（[ExerciseRecord.sourceMessage]）で見分ける。手で付けた記録は元のメッセージが無いので false
bool _isFromWorkoutCompletion(ExerciseRecord record) {
  final message = record.sourceMessage;
  return message != null &&
      isWorkoutCompletionMessage(tags: message.tags, content: message.content);
}

// ============================================
// 画面
// ============================================

/// 記録タブの「運動」。正本は `record-screens.js` の `ExerciseTab`。
///
/// 上から: 「運動を記録」（記録のシートを開く）→ 期間の切り替え（今週 / 今月 / 全期間）→
/// 種類フィルタ（すべて / 筋トレ / 有酸素）→ 今週（または今月）のカレンダー → 合計 → 「記録一覧」→ 運動のカード。
///
/// - 運動の種類（9 種）は、筋トレ系・有酸素系にまとめて絞り込む（対応は [ExerciseKind]）。
///   どちらにも入らない種類（ヨガなど）は「すべて」のときだけ出る（送れなかった行は除く。下の送信キュー）
/// - 一覧・合計・カレンダーには、運動の記録に加えて完了したプランも含める（正本どおり）
/// - ただし、ワークアウトの完了報告（メッセージ）から作られた運動の記録は出さない・数えない。
///   完了するとアプリが割り当てを completed にしたうえで完了報告を送り、サーバーがそれを運動の記録にもするので、
///   同じ 1 回がプランの完了と「その他」の 2 件になってしまうため（見分け方は [isWorkoutCompletionMessage]）
/// - 合計は種類フィルタの影響を受けない（その期間のぜんぶ）。消費カロリーは入力があった分だけの合計で、
///   1 件も無ければ「未記録」
/// - 運動の記録は、このタブの記録のシート（直接記録）・メッセージ（#運動）から入る。直接記録した記録
///   （`source == 'manual'`）のカードだけを押せ、押すと編集のシート（値・日時を直す・削除する）が開く。
///   メッセージから入った記録（「メッセージから」と小さく出す）とプランの完了は押せない
/// - 送信キュー（フェーズ10.4 計画 Task 13）: 「運動を記録」のすぐ上に件数の知らせ（[OutboxStatusNotice]）。
///   一覧だけに送信キューを重ねる（[exerciseOutboxOverlay]）:
///   - 届いている行は送信待ちの値とラベルを重ねる（補足の行の先頭に「変更を送信待ち」など）
///   - 送信待ち（待ち・送信中）の作成の行は、一覧と同じ期間・種類の絞り込みに入るものを、日時の新しい順に混ぜる
///     （同じ日時は送信待ちの行を先に）。key は記録の id から作る（届いても同じ key）
///   - 送れなかった行（作成の行と、送れなかった変更・削除を重ねた届いている行）は、期間・種類の絞り込みによらず
///     出す。件数の知らせ（「送れなかった記録が N 件あります」）に数えた項目の、直す・消す行が見えなくならないように
///     （既定の「今週」は月曜から。日曜に送れなかった作成も月曜に出す）。並びはほかの行と同じ日時の新しい順
///   - 元の行が無い、送れなかった項目は、期間・種類によらず一覧の先頭（[OutboxFailedRow]）
///   - 送信待ちの作成・編集の行は押すと編集のシート、削除を送信待ちの行は押せない、送れなかった行は
///     ダイアログ（[handleOutboxFailedTap]）
///   - 読み込みに失敗しても送信待ちの行は出す（失敗の表示の上）。記録が無くても、送信待ちの行があれば
///     空の状態の代わりに行を出す
///   - 合計・カレンダーには入れない（届いてから数える）
/// - 枠（見出し・サブタブ）は記録タブ側。ここは 1 ページぶんの本文
class ExerciseRecordScreen extends ConsumerStatefulWidget {
  const ExerciseRecordScreen({super.key});

  @override
  ConsumerState<ExerciseRecordScreen> createState() =>
      _ExerciseRecordScreenState();
}

class _ExerciseRecordScreenState extends ConsumerState<ExerciseRecordScreen> {
  PeriodFilter _selectedPeriod = PeriodFilter.week;
  _KindFilter _selectedKind = _KindFilter.all;
  late DateTime _currentMonth;

  /// 期間の選択肢（正本の並び）
  static const List<PeriodFilter> _periods = [
    PeriodFilter.week,
    PeriodFilter.month,
    PeriodFilter.all,
  ];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _currentMonth = DateTime(now.year, now.month, 1);
  }

  void _previousMonth() {
    setState(() {
      _currentMonth = DateTime(_currentMonth.year, _currentMonth.month - 1, 1);
    });
  }

  void _nextMonth() {
    final now = DateTime.now();
    final next = DateTime(_currentMonth.year, _currentMonth.month + 1, 1);
    if (!next.isAfter(DateTime(now.year, now.month, 1))) {
      setState(() => _currentMonth = next);
    }
  }

  void _retry() {
    ref.invalidate(exerciseRecordsProvider);
    ref.invalidate(completedWorkoutAssignmentsProvider);
  }

  /// 運動の記録のシート（作成）を開く。保存のあとの読み直しは service が行う
  void _openCreateSheet() => showExerciseRecordSheet(context);

  /// [record]（直接記録した記録・送信待ちの値を重ねた記録）の編集のシートを開く
  void _openEditSheet(ExerciseRecord record) =>
      showExerciseRecordSheet(context, editing: record);

  /// 運動の記録の行 [entry] を押したときの動き（null なら押せない）。
  ///
  /// - 送れなかった行: ダイアログ（「直して送る」は、送信待ちの値を重ねた記録で同じ編集のシートを開く）
  /// - 直接記録した行・送信待ちの作成と編集の行: 編集のシート
  /// - 削除を送信待ちの行・メッセージから入った行: 押せない
  VoidCallback? _onTapOf(OutboxListEntry<ExerciseRecord> entry) {
    final item = entry.item;
    if (entry.isFailed && item != null) {
      return () => handleOutboxFailedTap(
            context,
            ref,
            item: item,
            onFix: () =>
                showExerciseRecordSheet(context, editing: entry.record),
          );
    }
    if (entry.canEdit) return () => _openEditSheet(entry.record);
    return null;
  }

  /// 一覧に元の行が無い、送れなかった項目 [item] の行（押すとダイアログ。直す元の行が無いので
  /// 「直して送る」は出さない）
  Widget _failedWithoutRowCard(OutboxItem item) => FcRowsCard(
        key: ValueKey('outbox-${item.id}'),
        children: [
          OutboxFailedRow(
            item: item,
            onTap: () => handleOutboxFailedTap(context, ref, item: item),
          ),
        ],
      );

  /// [at] が一覧の期間（provider が読む範囲と同じ）に入るか。送信待ち（待ち・送信中）の作成の行を、
  /// 届いている行と同じ期間で絞る（今週は今週の月曜から、今月は選んだ月の初めから終わりまで、全期間はすべて）。
  /// 送れなかった作成の行は絞らない（期間の外でも出す）
  bool _inListPeriod(DateTime at) => switch (_selectedPeriod) {
        PeriodFilter.month => !at.isBefore(_currentMonth) &&
            !at.isAfter(recordMonthEndOf(_currentMonth)),
        PeriodFilter.all => true,
        final period => !at.isBefore(period.getStartDate()),
      };

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = recordDayOf(now);
    final isMonth = _selectedPeriod == PeriodFilter.month;
    final monthEnd = recordMonthEndOf(_currentMonth);

    // 種類の絞り込みは画面側で行う（系統は複数の exercise_type にまたがるため、
    // 取得は常に全種類）。
    final recordsAsync = isMonth
        ? ref.watch(exerciseRecordsProvider(
            startDate: _currentMonth,
            endDate: monthEnd,
          ))
        : ref.watch(exerciseRecordsProvider(period: _selectedPeriod));
    final workoutsAsync = isMonth
        ? ref.watch(completedWorkoutAssignmentsProvider(
            startDate: _currentMonth,
            endDate: monthEnd,
          ))
        : ref.watch(
            completedWorkoutAssignmentsProvider(period: _selectedPeriod));

    final ready = recordsAsync.hasValue && workoutsAsync.hasValue;
    final failed = !ready &&
        ((recordsAsync.hasError && !recordsAsync.hasValue) ||
            (workoutsAsync.hasError && !workoutsAsync.hasValue));

    // 一覧に出す届いている運動の記録。完了報告から作られた運動の記録は、プランの完了（割り当て）と
    // 同じ 1 回なので除く。読み込み前・失敗したときは空（送信キューの作成の項目は、すべて送信待ちの行になる）
    final List<ExerciseRecord> delivered = ready
        ? recordsAsync.requireValue
            .where((record) => !_isFromWorkoutCompletion(record))
            .toList()
        : const [];
    final List<_Activity> plans = ready
        ? workoutsAsync.requireValue.map(_PlanActivity.new).toList()
        : const [];

    // 合計・カレンダーは、届いている行とプランの完了だけから作る（送信待ちは入れない。届いてから数える）
    final List<_Activity>? activities =
        ready ? [...delivered.map(_RecordActivity.delivered), ...plans] : null;

    final kind = _selectedKind.kind;
    bool matchesKind(_Activity activity) =>
        kind == null || activity.kind == kind;
    final shown = activities?.where(matchesKind).toList();

    // 一覧には送信キューを重ねる。届いている行には送信待ちの値・ラベルを重ね、送信待ちの作成の行は
    // 一覧の期間に入るもの（送れなかった作成の行は期間によらずすべて）を、日時の新しい順に混ぜる
    // （同じ日時は送信待ちの行を先に）。読み込みに失敗したら作成の項目から作った行だけ、読み込み中は null（スケルトン）
    final overlay = exerciseOutboxOverlay(
      ref.watch(outboxQueueProvider),
      records: delivered,
    );
    final pending = [
      for (final entry in overlay.leading)
        if (entry.isFailed || _inListPeriod(entry.record.recordedAt))
          _RecordActivity(entry),
    ];
    // 一覧の種類の絞り込み。送れなかった行は種類によらず残す（直す・消す行が見えなくならないように）。
    // カレンダー（[shown]）は [matchesKind] のまま
    bool listedByKind(_Activity activity) =>
        activity.isFailed || matchesKind(activity);
    final List<_Activity>? listed = ready
        ? _newestFirst([
            ...pending,
            for (final record in delivered)
              _RecordActivity(overlay.decorate(record)),
            ...plans,
          ])
        : (failed ? pending : null);

    final header = <Widget>[
      _RecordEntryWithNotice(
        notice: const OutboxStatusNotice(
          kind: RecordKind.exercise,
          padding: _RecordEntryWithNotice.noticePadding,
        ),
        onPressed: _openCreateSheet,
      ),
      FcSegmentedControl<PeriodFilter>(
        items: [
          for (final period in _periods)
            FcSegmentedItem(value: period, label: period.label),
        ],
        selected: _selectedPeriod,
        onChanged: (period) => setState(() => _selectedPeriod = period),
      ),
      FcChips<_KindFilter>.single(
        items: [
          for (final filter in _KindFilter.values)
            FcChipItem(value: filter, label: filter.label),
        ],
        selected: _selectedKind,
        onSelected: (filter) => setState(() => _selectedKind = filter),
      ),
      if (_selectedPeriod == PeriodFilter.week)
        ExerciseWeekCalendar(
          today: today,
          kindsByDay: activities == null ? null : _kindsByDay(activities),
          filter: kind,
          hasError: failed,
          onRetry: _retry,
        ),
      if (isMonth)
        ExerciseMonthCalendar(
          month: _currentMonth,
          recordedDays:
              shown == null ? null : {for (final a in shown) recordDayOf(a.at)},
          hasError: failed,
          onRetry: _retry,
          onPreviousMonth: _previousMonth,
          onNextMonth: (_currentMonth.year == now.year &&
                  _currentMonth.month == now.month)
              ? null
              : _nextMonth,
        ),
      if (!failed)
        _ExerciseTotalsCard(
          totals: activities == null ? null : _Totals.of(activities),
          rangeLabel: _rangeLabel(now),
        ),
      if (!failed) const FcSectionTitle('記録一覧'),
    ];

    return _ExerciseRecordList(
      header: header,
      body: _buildBody(
        failed: failed,
        listed: listed?.where(listedByKind).toList(),
        failedWithoutRow: overlay.failedWithoutRow,
        hasAny: listed?.isNotEmpty ?? false,
      ),
    );
  }

  /// 合計の説明に使う期間（「9/7〜9/13」「9月」「全期間」）
  String _rangeLabel(DateTime now) {
    switch (_selectedPeriod) {
      case PeriodFilter.week:
        return recordWeekRangeLabel(recordWeekStartOf(now));
      case PeriodFilter.month:
        return '${_currentMonth.month}月';
      case PeriodFilter.today:
      case PeriodFilter.threeMonths:
      case PeriodFilter.all:
        return '全期間';
    }
  }

  /// 日付 → その日にあった系統（週の印用）
  Map<DateTime, Set<ExerciseKind>> _kindsByDay(List<_Activity> activities) {
    final result = <DateTime, Set<ExerciseKind>>{};
    for (final activity in activities) {
      result.putIfAbsent(recordDayOf(activity.at), () => {}).add(activity.kind);
    }
    return result;
  }

  /// 記録一覧の中身。
  ///
  /// - 読み込み中（[listed] が null）: スケルトン
  /// - 先頭に、元の行が無い、送れなかった項目（[failedWithoutRow]。期間・種類によらない）
  /// - 続けて [listed]（種類で絞った一覧。送れなかった行は種類によらず残す。読み込みに失敗したときは
  ///   作成の項目から作った行〈送信待ち・送れなかった〉だけ）
  /// - 読み込みに失敗したら、最後に失敗の表示。行が 1 つも無ければ空の状態（[hasAny] は種類で絞る前の
  ///   一覧に行があるか。あれば絞り込みのせいだと伝える）
  _ListBody _buildBody({
    required bool failed,
    required List<_Activity>? listed,
    required List<OutboxItem> failedWithoutRow,
    required bool hasAny,
  }) {
    if (listed == null) {
      return _ListBody(
        count: 2,
        builder: (context, index) => const _ExerciseCardSkeleton(),
      );
    }
    final trailing = <Widget>[
      if (failed)
        FcStateMessage.error(
          title: '読み込めませんでした',
          message: '通信を確認して、もう一度お試しください。',
          actionLabel: '再試行',
          onAction: _retry,
        )
      else if (listed.isEmpty && failedWithoutRow.isEmpty)
        // 絞り込みで空になったときは、元の記録はあることを伝える
        hasAny
            ? const FcStateMessage.empty(
                title: 'この種類の記録はありません',
                message: '「すべて」に切り替えると、ほかの種類の記録も見られます。',
              )
            : FcStateMessage.empty(
                title: 'まだ記録がありません',
                message: '運動を記録すると、ここに記録が並びます。',
                actionLabel: '記録する',
                actionIcon: LucideIcons.plus,
                onAction: _openCreateSheet,
              ),
    ];
    final failedCount = failedWithoutRow.length;
    return _ListBody(
      count: failedCount + listed.length + trailing.length,
      builder: (context, index) {
        if (index < failedCount) {
          return _failedWithoutRowCard(failedWithoutRow[index]);
        }
        final position = index - failedCount;
        if (position < listed.length) {
          return listed[position].buildCard(onTapOf: _onTapOf);
        }
        return trailing[position - listed.length];
      },
    );
  }
}

/// 「運動を記録」と、そのすぐ上の送信キューの件数の知らせ（[notice]。何も無ければ高さ 0）。
/// 一覧の 1 項目にまとめる（知らせが無いときに、項目の間の余白が増えて見た目が変わらないように）
class _RecordEntryWithNotice extends StatelessWidget {
  const _RecordEntryWithNotice({required this.notice, required this.onPressed});

  /// 知らせを出すときだけ付ける、下の「運動を記録」との間
  static const EdgeInsets noticePadding =
      EdgeInsets.only(bottom: AppSpacing.md);

  final Widget notice;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        notice,
        RecordEntryButton(kind: RecordKind.exercise, onPressed: onPressed),
      ],
    );
  }
}

/// 記録一覧の中身（件数と、i 番目の作り方）。長い一覧でも見える分だけ作る
class _ListBody {
  const _ListBody({required this.count, required this.builder});

  factory _ListBody.single(Widget child) =>
      _ListBody(count: 1, builder: (_, __) => child);

  final int count;
  final IndexedWidgetBuilder builder;
}

/// 1 ページぶんの本文。左右余白は画面幅に応じて 20 / 16、上 16、下はナビ（+余白）のぶん
/// （`MediaQuery.padding.bottom` に加算済み）。カード・見出しの間は 16
class _ExerciseRecordList extends StatelessWidget {
  const _ExerciseRecordList({required this.header, required this.body});

  final List<Widget> header;
  final _ListBody body;

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    final bottom = MediaQuery.paddingOf(context).bottom;

    return ListView.separated(
      padding:
          EdgeInsets.fromLTRB(horizontal, AppSpacing.lg, horizontal, bottom),
      itemCount: header.length + body.count,
      separatorBuilder: (_, __) => const SizedBox(height: AppSpacing.cardGap),
      itemBuilder: (context, index) => index < header.length
          ? header[index]
          : body.builder(context, index - header.length),
    );
  }
}

/// 合計カード。合計 / 筋トレ / 有酸素 / 消費カロリー。
/// 正本は `record-screens.js` の `ExerciseTab` の `StatList` のカード（余白は上 4・下 2）。
///
/// 入力が無い値は「未記録」（0 と区別する）。[totals] が null のあいだは読込中。
class _ExerciseTotalsCard extends StatelessWidget {
  const _ExerciseTotalsCard({required this.totals, required this.rangeLabel});

  final _Totals? totals;

  /// 説明に入れる期間（「9/7〜9/13」「9月」「全期間」）
  final String rangeLabel;

  @override
  Widget build(BuildContext context) {
    final totals = this.totals;
    if (totals == null) {
      return Semantics(
        label: '読み込み中',
        child: const FcCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FcSkeleton.line(width: 120),
              SizedBox(height: AppSpacing.lg),
              FcSkeleton.line(width: 80),
              SizedBox(height: AppSpacing.lg),
              FcSkeleton.line(width: 80),
              SizedBox(height: AppSpacing.lg),
              FcSkeleton.line(width: 140),
            ],
          ),
        ),
      );
    }

    final number = NumberFormat('#,###');
    return FcCard(
      paddingOverride: const EdgeInsets.fromLTRB(20, 4, 20, 2),
      child: FcStatList(
        items: [
          FcStatItem(
            label: '合計',
            description: '$rangeLabelの運動記録',
            value: '${totals.total}回',
          ),
          FcStatItem(
            icon: LucideIcons.dumbbell,
            label: '筋トレ',
            value: '${totals.strength}回',
          ),
          FcStatItem(
            icon: LucideIcons.footprints,
            label: '有酸素',
            value: '${totals.cardio}回',
          ),
          FcStatItem(
            label: '消費カロリー',
            description: totals.calorieEntries > 0
                ? '入力があった${totals.calorieEntries}件の合計'
                : null,
            value: totals.calorieEntries > 0
                ? '${number.format(totals.calories.round())} kcal'
                : null,
          ),
        ],
      ),
    );
  }
}

/// 読込中の運動カード（見出し・題名・補足の配置を保つ）
class _ExerciseCardSkeleton extends StatelessWidget {
  const _ExerciseCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '読み込み中',
      child: const FcCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            FcSkeleton.line(width: 96),
            SizedBox(height: AppSpacing.md),
            FcSkeleton.line(width: 200, height: 17),
            SizedBox(height: AppSpacing.sm),
            FcSkeleton.line(width: 160),
          ],
        ),
      ),
    );
  }
}

// ============================================
// Previews
// ============================================

// ExerciseRecordScreen は Riverpod のプロバイダーを使うので、プレビューは同じ部品を
// 静的なデータで並べたもの（`_ExerciseRecordList` は画面と共通）。
// 一覧は、メッセージから入った記録（押せない）と直接記録した記録（押せる。日時の右に矢印）を混ぜる。
// 送信キューのあるプレビュー（outbox）は、「運動を記録」の上に件数の知らせ、一覧の先頭に元の行が無い
// 送れなかった項目、一覧に送信キューの 4 つのラベルの行（削除を送信待ちは押せない）を出す。

Widget _previewApp(Brightness brightness, double textScale, Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: c!,
    ),
    home: Scaffold(body: SafeArea(child: child)),
  );
}

/// プレビューのカードを押したときの動き（画面と同じく、送れなかった行・編集できる行だけ押せる）
VoidCallback? _previewTapOf(OutboxListEntry<ExerciseRecord> entry) =>
    entry.isFailed || entry.canEdit ? () {} : null;

/// 送信キューのラベルの行（[label] が null なら届いている行のまま）
_RecordActivity _previewOutboxRow(
        ExerciseRecord record, OutboxRowLabel? label) =>
    _RecordActivity(
      OutboxListEntry(
        id: record.id,
        record: record,
        label: label,
        canEdit: label == null
            ? record.source == 'manual'
            : label == OutboxRowLabel.pending ||
                label == OutboxRowLabel.pendingUpdate,
      ),
    );

/// 送信キューのある一覧（新しい順）: 送信待ちの作成・メッセージからの記録・変更を送信待ち・削除を送信待ち・
/// 送れなかった行
List<_Activity> _previewOutboxActivities(DateTime today, DateTime now) {
  DateTime at(int daysAgo, int hour, int minute) =>
      DateTime(today.year, today.month, today.day - daysAgo, hour, minute);
  ExerciseRecord record(
    String id,
    String type,
    DateTime recordedAt, {
    String? memo,
    int? duration,
    double? distance,
    double? calories,
    String source = 'manual',
  }) =>
      ExerciseRecord(
        id: id,
        clientId: 'client-1',
        exerciseType: type,
        memo: memo,
        duration: duration,
        distance: distance,
        calories: calories,
        recordedAt: recordedAt,
        source: source,
        createdAt: now,
        updatedAt: now,
      );
  return [
    _previewOutboxRow(
      record('pending', 'strength_training', at(0, 7, 10),
          memo: 'スクワット 3セット', duration: 20, calories: 200),
      OutboxRowLabel.pending,
    ),
    _previewOutboxRow(
      record('message', 'running', at(1, 18, 20),
          duration: 30, distance: 5, calories: 320, source: 'message'),
      null,
    ),
    _previewOutboxRow(
      record('update', 'cycling', at(2, 19, 0), duration: 40, calories: 300),
      OutboxRowLabel.pendingUpdate,
    ),
    _previewOutboxRow(
      record('delete', 'strength_training', at(3, 20, 0), memo: 'ベンチプレス 3セット'),
      OutboxRowLabel.pendingDelete,
    ),
    _previewOutboxRow(
      record('failed', 'yoga', at(4, 6, 30), duration: 45, memo: '朝のストレッチを中心に'),
      OutboxRowLabel.failed,
    ),
  ];
}

/// 一覧に元の行が無い、送れなかった項目（ほかの端末で消された記録の変更）
OutboxItem _previewFailedWithoutRow(DateTime now) => OutboxItem(
      id: 'preview-failed-without-row',
      uid: 'preview-user',
      clientId: 'client-1',
      kind: RecordKind.exercise,
      operation: OutboxOperation.update,
      recordId: 'preview-missing',
      values: const {'memo': 'ベンチプレス 3セット'},
      pressedAt: now,
      state: OutboxState.failed,
      attempts: 1,
      queuedAt: now,
    );

Widget _previewScreen({
  required Brightness brightness,
  double textScale = 1,
  bool empty = false,
  bool loading = false,
  bool outbox = false,
}) {
  final now = DateTime.now();
  final today = recordDayOf(now);
  final weekStart = recordWeekStartOf(today);
  DateTime day(int i) =>
      DateTime(weekStart.year, weekStart.month, weekStart.day + i);

  final header = <Widget>[
    _RecordEntryWithNotice(
      // 送信待ち 3 件（作成・変更・削除）と送れなかった 2 件（一覧の行・元の行が無い項目）
      notice: outbox
          ? OutboxStatusNoticeView(
              pendingCount: 3,
              failedCount: 2,
              onSendNow: () {},
              padding: _RecordEntryWithNotice.noticePadding,
            )
          : const SizedBox.shrink(),
      onPressed: () {},
    ),
    FcSegmentedControl<PeriodFilter>(
      items: const [
        FcSegmentedItem(value: PeriodFilter.week, label: '今週'),
        FcSegmentedItem(value: PeriodFilter.month, label: '今月'),
        FcSegmentedItem(value: PeriodFilter.all, label: '全期間'),
      ],
      selected: PeriodFilter.week,
      onChanged: (_) {},
    ),
    FcChips<_KindFilter>.single(
      items: [
        for (final filter in _KindFilter.values)
          FcChipItem(value: filter, label: filter.label),
      ],
      selected: _KindFilter.all,
      onSelected: (_) {},
    ),
    ExerciseWeekCalendar(
      today: today,
      kindsByDay: loading
          ? null
          : empty
              ? const {}
              : {
                  day(0): {ExerciseKind.strength},
                  day(2): {ExerciseKind.strength},
                  day(5): {ExerciseKind.cardio},
                },
    ),
    _ExerciseTotalsCard(
      totals: loading
          ? null
          : empty
              ? const _Totals(
                  total: 0,
                  strength: 0,
                  cardio: 0,
                  calories: 0,
                  calorieEntries: 0,
                )
              : const _Totals(
                  total: 3,
                  strength: 2,
                  cardio: 1,
                  calories: 520,
                  calorieEntries: 2,
                ),
      rangeLabel: recordWeekRangeLabel(weekStart),
    ),
    const FcSectionTitle('記録一覧'),
  ];

  final _ListBody body;
  if (loading) {
    body =
        _ListBody(count: 2, builder: (_, __) => const _ExerciseCardSkeleton());
  } else if (empty) {
    body = _ListBody.single(
      FcStateMessage.empty(
        title: 'まだ記録がありません',
        message: '運動を記録すると、ここに記録が並びます。',
        actionLabel: '記録する',
        actionIcon: LucideIcons.plus,
        onAction: () {},
      ),
    );
  } else if (outbox) {
    final failedItems = [_previewFailedWithoutRow(now)];
    final activities = _previewOutboxActivities(today, now);
    body = _ListBody(
      count: failedItems.length + activities.length,
      builder: (_, i) => i < failedItems.length
          ? FcRowsCard(
              children: [OutboxFailedRow(item: failedItems[i], onTap: () {})],
            )
          : activities[i - failedItems.length].buildCard(
              onTapOf: _previewTapOf,
            ),
    );
  } else {
    final records = [
      ExerciseRecord(
        id: '1',
        clientId: 'client-1',
        exerciseType: 'running',
        duration: 30,
        distance: 5,
        calories: 320,
        recordedAt: DateTime(day(5).year, day(5).month, day(5).day, 18, 20),
        source: 'message',
        createdAt: now,
        updatedAt: now,
      ),
      // 直接記録（押せる）
      ExerciseRecord(
        id: '3',
        clientId: 'client-1',
        exerciseType: 'strength_training',
        memo: 'スクワット 3セット',
        duration: 20,
        calories: 200,
        recordedAt: DateTime(day(2).year, day(2).month, day(2).day, 20),
        source: 'manual',
        createdAt: now,
        updatedAt: now,
      ),
      ExerciseRecord(
        id: '2',
        clientId: 'client-1',
        exerciseType: 'strength_training',
        memo: 'プランク 1分 × 3セット',
        recordedAt: DateTime(day(0).year, day(0).month, day(0).day, 21),
        source: 'message',
        createdAt: now,
        updatedAt: now,
      ),
    ];
    body = _ListBody(
      count: records.length,
      builder: (_, i) => _RecordActivity.delivered(records[i])
          .buildCard(onTapOf: _previewTapOf),
    );
  }

  return _previewApp(
    brightness,
    textScale,
    _ExerciseRecordList(header: header, body: body),
  );
}

@Preview(name: 'ExerciseRecordScreen - 通常')
Widget previewExerciseRecordScreen() =>
    _previewScreen(brightness: Brightness.light);

@Preview(name: 'ExerciseRecordScreen - ダーク')
Widget previewExerciseRecordScreenDark() =>
    _previewScreen(brightness: Brightness.dark);

@Preview(name: 'ExerciseRecordScreen - 記録なし')
Widget previewExerciseRecordScreenEmpty() =>
    _previewScreen(brightness: Brightness.light, empty: true);

@Preview(name: 'ExerciseRecordScreen - 読込中')
Widget previewExerciseRecordScreenLoading() =>
    _previewScreen(brightness: Brightness.light, loading: true);

@Preview(name: 'ExerciseRecordScreen - 文字拡大 1.35')
Widget previewExerciseRecordScreenLargeText() =>
    _previewScreen(brightness: Brightness.light, textScale: 1.35);

@Preview(name: 'ExerciseRecordScreen - 送信待ち・送れなかった行（ライト）')
Widget previewExerciseRecordScreenOutbox() =>
    _previewScreen(brightness: Brightness.light, outbox: true);

@Preview(name: 'ExerciseRecordScreen - 送信待ち・送れなかった行（ダーク）')
Widget previewExerciseRecordScreenOutboxDark() =>
    _previewScreen(brightness: Brightness.dark, outbox: true);

@Preview(name: 'ExerciseRecordScreen - 送信待ち・送れなかった行（文字 2.0）')
Widget previewExerciseRecordScreenOutboxExtraLargeText() =>
    _previewScreen(brightness: Brightness.light, textScale: 2.0, outbox: true);
