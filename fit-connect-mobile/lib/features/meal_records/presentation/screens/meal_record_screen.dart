import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_card.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_month_calendar.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_summary_card.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_week_calendar.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_month_card.dart';
import 'package:fit_connect_mobile/features/meal_records/providers/meal_records_provider.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_failed_actions.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_failed_row.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_status_notice.dart';
import 'package:fit_connect_mobile/features/outbox/providers/outbox_queue.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/meal_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_entry_button.dart';
import 'package:fit_connect_mobile/shared/models/period_filter.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

/// 記録タブの「食事」。正本は `record-screens.js` の `MealsTab`。
///
/// 上から: 送信キューの件数の知らせ（あるときだけ）→「食事を記録」（記録のシートを開く）→
/// 期間の切り替え（今日 / 今週 / 今月 / 全期間）→ 今日の食事 → 今週の記録 → 月カード → 「記録一覧」→ 食事カード。
///
/// - 3 枚のカード（今日の食事・今週・月）は期間の選択に関わらず常に出す（正本の構成）。
///   選んだ期間で変わるのは「記録一覧」
/// - 月カードの前の月・次の月で月を移すと、「今月」を選んでいるときの一覧もその月になる
/// - 食事の写真は押すと全画面で見られる。AI が推定した栄養には「推定」と書く
/// - 食事の記録は、このタブの記録のシート（直接記録）とメッセージ（#食事）から入る。直接記録した行
///   （`source == 'manual'`）のカードだけ押せ、押すと編集のシート（区分・内容・写真・日時を直す・削除する）。
///   メッセージから入った行は押せない（「メッセージから」と小さく出す）
/// - 記録が無いときは「記録する」（記録のシートを開く）
/// - 枠（見出し・サブタブ）は記録タブ側。ここは 1 ページぶんの本文
///
/// 送信キュー（フェーズ10.4 計画 Task 12。重ね方は [mealOutboxOverlay]）:
/// - 件数の知らせ（[OutboxStatusNotice]）は「食事を記録」のすぐ上。何も無ければ高さ 0（今の見た目のまま）
/// - 送信キューの作成の行は、届いている行と日時の新しい順に混ぜる（同じ日時は送信キューの行を先に）。
///   送信待ち（待ち・送信中）の作成は、一覧と同じ期間（provider が読む範囲。今月は月カードで選んだ月）に
///   入るものだけ（届いた行と同じ見え方）。送れなかった作成は期間によらず出す（既定の期間は「今日」なので、
///   前の日に送れなかった作成が件数の知らせにだけ数えられ、直す・消す行が無い、にしない）。
///   届いている行には、その記録の編集・削除の項目を重ねる（送信待ちの値・ラベル）
/// - 一覧に元の行が無い、送れなかった項目は、期間によらず一覧の先頭に「送れませんでした」の行（[OutboxFailedRow]）
/// - 押すと: 送信待ちの作成・編集の行は編集のシート（重ねた値と、まだ端末にしかない写真で開く）。削除を送信待ちの行は
///   押せない。送れなかった行はダイアログ（[handleOutboxFailedTap]。元の行がある行は「直して送る」で編集のシート）
/// - 一覧の読み込みに失敗しても、送信キューの行は出す（読み込みの失敗の知らせはその後ろ）。届いた記録が無くても
///   送信キューの行があれば、空の状態の代わりに行を出す。読み込み中はスケルトンだけ
/// - 今日の食事・今週・月のカードは届いた記録だけ（送信待ちを入れない）
class MealRecordScreen extends ConsumerStatefulWidget {
  const MealRecordScreen({super.key});

  @override
  ConsumerState<MealRecordScreen> createState() => _MealRecordScreenState();
}

class _MealRecordScreenState extends ConsumerState<MealRecordScreen> {
  PeriodFilter _selectedPeriod = PeriodFilter.today;
  late DateTime _currentMonth;

  /// 期間の選択肢（正本の並び）
  static const List<PeriodFilter> _periods = [
    PeriodFilter.today,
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

  /// 食事の記録のシート（作成）を開く。保存のあとの読み直しは service が行う
  void _openCreateSheet() => showMealRecordSheet(context);

  /// 一覧の行 [entry] の編集のシートを開く（送信待ちの値を重ねた行と、まだ端末にしかない写真で開く）
  Future<void> _openEditSheet(OutboxListEntry<MealRecord> entry) =>
      showMealRecordSheet(
        context,
        editing: entry.record,
        localPhotos: entry.localPhotos,
      );

  /// 一覧の行 [entry] を押したとき。押せない行（メッセージから入った行・削除を送信待ちの行）は null
  VoidCallback? _onTapOf(OutboxListEntry<MealRecord> entry) {
    final item = entry.item;
    if (entry.isFailed && item != null) {
      return () => handleOutboxFailedTap(
            context,
            ref,
            item: item,
            onFix: () => _openEditSheet(entry),
          );
    }
    if (entry.canEdit) return () => _openEditSheet(entry);
    return null;
  }

  /// 一覧に出す期間に [recordedAt] が入るか（一覧の provider が読む範囲と同じ: 今月は月カードで選んだ月の
  /// 初めから終わりまで、全期間はすべて、ほかはその期間の初めから）
  bool _inListPeriod(DateTime recordedAt) => switch (_selectedPeriod) {
        PeriodFilter.month => !recordedAt.isBefore(_currentMonth) &&
            !recordedAt.isAfter(recordMonthEndOf(_currentMonth)),
        PeriodFilter.all => true,
        final period => !recordedAt.isBefore(period.getStartDate()),
      };

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();

    // 一覧: 選んだ期間（今月は月カードで選んだ月）
    final recordsAsync = _selectedPeriod == PeriodFilter.month
        ? ref.watch(mealRecordsProvider(
            startDate: _currentMonth,
            endDate: recordMonthEndOf(_currentMonth),
          ))
        : ref.watch(mealRecordsProvider(period: _selectedPeriod));
    // 今日の食事: 期間の選択とは別に、いつも今日の分
    final todayAsync =
        ref.watch(mealRecordsProvider(period: PeriodFilter.today));
    // 送信キュー（一覧にだけ重ねる。今日の食事・今週・月のカードには入れない）
    final outbox = ref.watch(outboxQueueProvider);

    final header = <Widget>[
      _MealEntryHeader(
        notice: const OutboxStatusNotice(
          kind: RecordKind.meal,
          padding: _noticePadding,
        ),
        onRecord: _openCreateSheet,
      ),
      FcSegmentedControl<PeriodFilter>(
        items: [
          for (final period in _periods)
            FcSegmentedItem(value: period, label: period.label),
        ],
        selected: _selectedPeriod,
        onChanged: (period) => setState(() => _selectedPeriod = period),
      ),
      MealSummaryCard(
        date: now,
        slots: MealSummaryCard.slotsFrom(todayAsync.valueOrNull ?? const []),
        loading: !todayAsync.hasValue && !todayAsync.hasError,
        hasError: todayAsync.hasError && !todayAsync.hasValue,
        onRetry: () => ref.invalidate(mealRecordsProvider),
      ),
      const MealWeekCalendar(),
      MealMonthCalendar(
        initialMonth: _currentMonth,
        onMonthChanged: (month) => setState(() => _currentMonth = month),
      ),
      const FcSectionTitle('記録一覧'),
    ];

    return _MealRecordList(
      header: header,
      body: _buildBody(recordsAsync, outbox),
    );
  }

  _ListBody _buildBody(
    AsyncValue<List<MealRecord>> recordsAsync,
    OutboxSnapshot outbox,
  ) {
    // 読み込み中（届いた行も失敗もまだ無い）は、送信キューの行も出さずにスケルトン
    if (!recordsAsync.hasValue && !recordsAsync.hasError) {
      return _ListBody(
        count: 2,
        builder: (_, __) => const _MealCardSkeleton(),
      );
    }

    // 届いている行（読み込みに失敗したら無し）に、送信キューを重ねる。records と decorate は同じ行
    final rows = recordsAsync.valueOrNull ?? const <MealRecord>[];
    final overlay = mealOutboxOverlay(outbox, records: rows);
    final failedWithoutRow = overlay.failedWithoutRow;
    // 送信キューの作成の行: 送信待ち（待ち・送信中）は一覧の期間に入るものだけ。送れなかった作成は
    // 期間によらず出す（件数の知らせにだけ数えられて、直す・消す行が無い、にしない）
    final entries = _mergeByRecordedAt(
      pending: [
        for (final entry in overlay.leading)
          if (entry.isFailed || _inListPeriod(entry.record.recordedAt)) entry,
      ],
      delivered: [for (final row in rows) overlay.decorate(row)],
    );
    // 読み込みの失敗の知らせ（送信キューの行の後ろ。届いている行の代わり）
    final Widget? loadError = recordsAsync.hasValue
        ? null
        : FcStateMessage.error(
            title: '読み込めませんでした',
            message: '通信を確認して、もう一度お試しください。',
            actionLabel: '再試行',
            onAction: () => ref.invalidate(mealRecordsProvider),
          );

    if (loadError == null && failedWithoutRow.isEmpty && entries.isEmpty) {
      return _ListBody.single(
        _MealEmptyMessage(onAddRecord: _openCreateSheet),
      );
    }
    return _ListBody(
      count: failedWithoutRow.length +
          entries.length +
          (loadError == null ? 0 : 1),
      // 押したときの BuildContext は、行のものではなくこの画面のもの（行が作り直されても、ダイアログのあとに続けられる）
      builder: (_, index) {
        if (index < failedWithoutRow.length) {
          final item = failedWithoutRow[index];
          return _failedWithoutRowCard(
            item,
            onTap: () => handleOutboxFailedTap(context, ref, item: item),
          );
        }
        final entryIndex = index - failedWithoutRow.length;
        if (entryIndex < entries.length) {
          final entry = entries[entryIndex];
          return _mealCardOf(entry, onTap: _onTapOf(entry));
        }
        return loadError!;
      },
    );
  }
}

/// 件数の知らせと「食事を記録」の間（知らせを出すときだけ付く）
const EdgeInsets _noticePadding = EdgeInsets.only(bottom: AppSpacing.md);

/// 送信キューの作成の行 [pending]（送信待ち・送れなかった）と届いている行 [delivered]（どちらも新しい順）を、
/// 日時の新しい順に混ぜる。同じ日時は送信キューの行を先に、同じ側の中は元の並びのまま（安定した並べ替え）
List<OutboxListEntry<MealRecord>> _mergeByRecordedAt({
  required List<OutboxListEntry<MealRecord>> pending,
  required List<OutboxListEntry<MealRecord>> delivered,
}) {
  final keyed = [
    for (final (index, entry) in pending.indexed)
      (entry: entry, side: 0, order: index),
    for (final (index, entry) in delivered.indexed)
      (entry: entry, side: 1, order: index),
  ];
  keyed.sort((a, b) {
    final byDate =
        b.entry.record.recordedAt.compareTo(a.entry.record.recordedAt);
    if (byDate != 0) return byDate;
    final bySide = a.side.compareTo(b.side);
    return bySide != 0 ? bySide : a.order.compareTo(b.order);
  });
  return [for (final row in keyed) row.entry];
}

/// 一覧の行 [entry] の食事カード（送信キューのラベル・まだ端末にしかない写真を重ねる）。[onTap] が null なら押せない。
/// key は記録の id（届いた行と送信待ちの作成の行で同じ。並びが変わっても、届いても、行の状態が混ざらない）
MealCard _mealCardOf(
  OutboxListEntry<MealRecord> entry, {
  required VoidCallback? onTap,
}) =>
    MealCard(
      key: ValueKey(entry.id),
      record: entry.record,
      statusLabel: entry.label,
      localPhotos: entry.localPhotos,
      onEdit: onTap,
    );

/// 一覧に元の行が無い、送れなかった項目 [item] の行（[OutboxFailedRow]）。食事の一覧は 1 件 1 枚のカードなので、
/// 1 行のカードにする。key は項目の id
Widget _failedWithoutRowCard(OutboxItem item, {required VoidCallback onTap}) =>
    FcRowsCard(
      key: ValueKey(item.id),
      children: [OutboxFailedRow(item: item, onTap: onTap)],
    );

/// 「食事を記録」と、そのすぐ上の送信キューの件数の知らせ [notice]。知らせは何も無ければ高さ 0 なので、
/// そのときの見た目は「食事を記録」だけのときと同じ（知らせとの間は知らせの外側の余白 [_noticePadding]）
class _MealEntryHeader extends StatelessWidget {
  const _MealEntryHeader({required this.notice, required this.onRecord});

  final Widget notice;
  final VoidCallback onRecord;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        notice,
        RecordEntryButton(kind: RecordKind.meal, onPressed: onRecord),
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
class _MealRecordList extends StatelessWidget {
  const _MealRecordList({required this.header, required this.body});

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

/// 記録がないとき。「記録する」で記録のシートを開く
class _MealEmptyMessage extends StatelessWidget {
  const _MealEmptyMessage({this.onAddRecord});

  /// 「記録する」（記録のシートを開く）。null なら出さない
  final VoidCallback? onAddRecord;

  @override
  Widget build(BuildContext context) {
    return FcStateMessage.empty(
      title: 'まだ記録がありません',
      message: '食事を記録すると、ここに記録が並びます。',
      actionLabel: onAddRecord == null ? null : '記録する',
      actionIcon: LucideIcons.plus,
      onAction: onAddRecord,
    );
  }
}

/// 読込中の食事カード（文字の部分 3 行の配置を保つ。写真の有無は読み込むまで分からないので写真欄は出さない）
class _MealCardSkeleton extends StatelessWidget {
  const _MealCardSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '読み込み中',
      child: const FcCard(
        padding: FcCardPadding.none,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              FcSkeleton.line(width: 96),
              SizedBox(height: AppSpacing.sm),
              FcSkeleton.line(),
              SizedBox(height: AppSpacing.sm),
              FcSkeleton.line(width: 200),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================
// Previews
// ============================================

// MealRecordScreen は Riverpod のプロバイダーを使うので、プレビューは同じ部品を
// 静的なデータで並べたもの（`_MealRecordList`・`_MealEntryHeader`・`_mealCardOf`・
// `_failedWithoutRowCard` は画面と共通）。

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

/// [outbox] なら、件数の知らせ（送信待ち 3 件・送れなかった 2 件）と、送信キューの行（元の行が無い送れなかった項目・
/// 送信待ちの作成〈まだ端末にしかない写真つき〉・削除を送信待ち・変更を送信待ち・送れなかった）を出す
Widget _previewScreen({
  required Brightness brightness,
  double textScale = 1,
  bool empty = false,
  bool loading = false,
  bool outbox = false,
}) {
  final now = DateTime.now();
  final today = recordDayOf(now);
  DateTime at(int hour, int minute, {int daysAgo = 0}) =>
      DateTime(now.year, now.month, now.day - daysAgo, hour, minute);

  MealRecord meal(
    String id,
    String type,
    DateTime recordedAt,
    String notes, {
    double? calories,
    double? protein,
    double? fat,
    double? carbs,
    List<String>? images,
    String source = 'message',
  }) =>
      MealRecord(
        id: id,
        clientId: 'client-1',
        mealType: type,
        notes: notes,
        images: images,
        calories: calories,
        proteinG: protein,
        fatG: fat,
        carbsG: carbs,
        estimatedByAi: calories != null,
        recordedAt: recordedAt,
        source: source,
        createdAt: recordedAt,
        updatedAt: recordedAt,
      );

  // 直接記録（押せる・右に矢印）とメッセージの行（「メッセージから」）を混ぜる
  final records = [
    meal('1', 'lunch', at(12, 30), '鶏むね肉のグリル定食',
        calories: 640, protein: 38, fat: 18, carbs: 82, source: 'manual'),
    meal('2', 'breakfast', at(8, 10), 'ごはん・卵・ヨーグルト',
        calories: 520, protein: 27, fat: 14, carbs: 70),
  ];

  // 送信キューの行。送信待ちの作成の写真はまだ端末にしかない（プレビューにはそのファイルが無いので、
  // 「写真を表示できません」の面で出る。大きさ・角丸はストレージの写真と同じ）
  const pendingPhotoPath = 'preview-user/pending-photo.jpg';
  OutboxListEntry<MealRecord> outboxEntry(
    MealRecord record,
    OutboxRowLabel label, {
    Map<String, File> localPhotos = const {},
  }) =>
      OutboxListEntry(
        id: record.id,
        record: record,
        label: label,
        localPhotos: localPhotos,
        canEdit: label == OutboxRowLabel.pending ||
            label == OutboxRowLabel.pendingUpdate,
      );
  final outboxEntries = [
    outboxEntry(
      meal('pending', 'dinner', at(19, 0), '鮭の塩焼き・ごはん・味噌汁',
          images: const [pendingPhotoPath], source: 'manual'),
      OutboxRowLabel.pending,
      localPhotos: {pendingPhotoPath: File('preview/pending-photo.jpg')},
    ),
    outboxEntry(
      meal('snack', 'snack', at(15, 0), 'ヨーグルト', source: 'manual'),
      OutboxRowLabel.pendingDelete,
    ),
    outboxEntry(
      meal('1', 'lunch', at(12, 30), '鶏むね肉のグリル定食（ごはん少なめ）',
          calories: 590, protein: 38, fat: 18, carbs: 70, source: 'manual'),
      OutboxRowLabel.pendingUpdate,
    ),
    outboxEntry(
      meal('2', 'breakfast', at(8, 10), 'ごはん・卵・ヨーグルト', source: 'manual'),
      OutboxRowLabel.failed,
    ),
  ];
  final failedWithoutRow = OutboxItem(
    id: 'preview-failed',
    uid: 'preview-user',
    clientId: 'client-1',
    kind: RecordKind.meal,
    operation: OutboxOperation.update,
    recordId: 'preview-missing',
    values: const {'notes': '鮭の定食'},
    pressedAt: now,
    state: OutboxState.failed,
    attempts: 1,
    lastReason: OutboxFailureReason.notFound,
    queuedAt: now,
  );

  // 今日の食事は届いた記録だけ（送信待ちの作成を入れない）
  final todayRecords = empty || loading
      ? <MealRecord>[]
      : outbox
          ? [
              for (final entry in outboxEntries)
                if (entry.label != OutboxRowLabel.pending) entry.record,
            ]
          : records;

  final weekStart = recordWeekStartOf(today);
  final counts = <DateTime, int>{
    if (!empty && !loading)
      for (var i = 0; i < 7; i++)
        if (!DateTime(weekStart.year, weekStart.month, weekStart.day + i)
            .isAfter(today))
          DateTime(weekStart.year, weekStart.month, weekStart.day + i):
              (i % 3) + 1,
  };
  final month = DateTime(today.year, today.month, 1);
  final recordedDays = <DateTime>{
    if (!empty && !loading)
      for (var day = 1; day <= today.day; day++)
        if (day % 3 != 0) DateTime(month.year, month.month, day),
  };

  final header = <Widget>[
    _MealEntryHeader(
      notice: outbox
          ? OutboxStatusNoticeView(
              pendingCount: 3,
              failedCount: 2,
              onSendNow: () {},
              padding: _noticePadding,
            )
          : const SizedBox.shrink(),
      onRecord: () {},
    ),
    FcSegmentedControl<PeriodFilter>(
      items: const [
        FcSegmentedItem(value: PeriodFilter.today, label: '今日'),
        FcSegmentedItem(value: PeriodFilter.week, label: '今週'),
        FcSegmentedItem(value: PeriodFilter.month, label: '今月'),
        FcSegmentedItem(value: PeriodFilter.all, label: '全期間'),
      ],
      selected: PeriodFilter.week,
      onChanged: (_) {},
    ),
    MealSummaryCard(
      date: now,
      slots: MealSummaryCard.slotsFrom(todayRecords),
      loading: loading,
    ),
    MealWeekCard(today: today, counts: loading ? null : counts),
    RecordMonthCard(
      month: month,
      recordedDays: loading ? null : recordedDays,
      onPreviousMonth: () {},
    ),
    const FcSectionTitle('記録一覧'),
  ];

  final _ListBody body;
  if (loading) {
    body = _ListBody(count: 2, builder: (_, __) => const _MealCardSkeleton());
  } else if (empty) {
    body = _ListBody.single(_MealEmptyMessage(onAddRecord: () {}));
  } else if (outbox) {
    body = _ListBody(
      count: 1 + outboxEntries.length,
      builder: (_, i) {
        if (i == 0) {
          return _failedWithoutRowCard(failedWithoutRow, onTap: () {});
        }
        final entry = outboxEntries[i - 1];
        return _mealCardOf(
          entry,
          onTap: entry.canEdit || entry.isFailed ? () {} : null,
        );
      },
    );
  } else {
    // 押せるのは直接記録の行だけ（画面と同じ。メッセージから入った行は押せず、矢印も出ない）
    body = _ListBody(
      count: records.length,
      builder: (_, i) => MealCard(
        record: records[i],
        onEdit: records[i].source == 'manual' ? () {} : null,
      ),
    );
  }

  return _previewApp(
    brightness,
    textScale,
    _MealRecordList(header: header, body: body),
  );
}

@Preview(name: 'MealRecordScreen - 通常')
Widget previewMealRecordScreen() =>
    _previewScreen(brightness: Brightness.light);

@Preview(name: 'MealRecordScreen - ダーク')
Widget previewMealRecordScreenDark() =>
    _previewScreen(brightness: Brightness.dark);

@Preview(name: 'MealRecordScreen - 記録なし')
Widget previewMealRecordScreenEmpty() =>
    _previewScreen(brightness: Brightness.light, empty: true);

@Preview(name: 'MealRecordScreen - 読込中')
Widget previewMealRecordScreenLoading() =>
    _previewScreen(brightness: Brightness.light, loading: true);

@Preview(name: 'MealRecordScreen - 文字拡大 1.35')
Widget previewMealRecordScreenLargeText() =>
    _previewScreen(brightness: Brightness.light, textScale: 1.35);

@Preview(name: 'MealRecordScreen - 送信待ち・送れなかった行と件数の知らせ')
Widget previewMealRecordScreenOutbox() =>
    _previewScreen(brightness: Brightness.light, outbox: true);

@Preview(name: 'MealRecordScreen - 送信待ち・送れなかった行と件数の知らせ（ダーク）')
Widget previewMealRecordScreenOutboxDark() =>
    _previewScreen(brightness: Brightness.dark, outbox: true);

@Preview(name: 'MealRecordScreen - 送信待ち・送れなかった行と件数の知らせ（文字 2.0）')
Widget previewMealRecordScreenOutboxLargeText() => _previewScreen(
      brightness: Brightness.light,
      textScale: 2.0,
      outbox: true,
    );
