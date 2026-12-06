import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:intl/intl.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'exercise_entry_card.dart';
import 'exercise_kind.dart';

/// 運動の記録 1 件のカード。正本は `record-screens.js` の `ExRecord`（運動の記録の分）。
///
/// - 見出し: 系統のアイコン（筋トレ = dumbbell / 有酸素 = footprints）+ 系統名（右に日時「9月12日（土）18:20」）。
///   筋トレ・有酸素のどちらでもない種類（ヨガなど）は activity のアイコンに種類の名前
/// - 題名（17 / 500）と、任意のノート（16）、補足（「消費 320 kcal · メッセージから」）。
///   組み立ては [exerciseRecordTitle] / [exerciseRecordNote] / [exerciseRecordMeta]
/// - [onTap] を渡すと押せる（日時の右に矢印。読み上げは [exerciseRecordEditLabel]）。
///   押せるかは運動のタブが決める（直接記録した記録・送信待ちの作成と編集の行は編集のシート、
///   送れなかった行はダイアログ。削除を送信待ちの行・メッセージから入った記録は押せない）
/// - [label]（送信キューのラベル。フェーズ10.4）を渡すと、補足の行の先頭に文字とアイコンで出す
///   （[OutboxRowStatusLabel]。「メッセージから」と同じ補足の行）。読み上げの最後にもその文字を足す
///   （押せないカードは [exerciseRecordStatusLabel] を、ボタンにせずに読む）
class ExerciseRecordCard extends StatelessWidget {
  const ExerciseRecordCard({
    super.key,
    required this.record,
    this.label,
    this.onTap,
  });

  final ExerciseRecord record;

  /// 送信キューのラベル（送信待ち・変更を送信待ち・削除を送信待ち・送れませんでした）。
  /// null なら出さない（届いている行のまま）
  final OutboxRowLabel? label;

  /// 押したとき（編集のシート・送れなかったときのダイアログを開く）。null なら押せない
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final kind = exerciseKindOf(record.exerciseType);
    final label = this.label;
    return ExerciseEntryCard(
      icon: kind.icon,
      type: exerciseRecordKindLabel(record),
      time: recordDateTimeLabel(record.recordedAt),
      title: exerciseRecordTitle(record),
      note: exerciseRecordNote(record),
      meta: exerciseRecordMeta(record),
      status: label == null ? null : OutboxRowStatusLabel(label: label),
      onTap: onTap,
      semanticLabel: onTap != null
          ? exerciseRecordEditLabel(record, label: label)
          : (label == null ? null : exerciseRecordStatusLabel(record, label)),
    );
  }
}

/// 押せる（編集できる）カードの読み上げ。見出し・日時・題名・ノート・補足をまとめ、押すと編集できることを添える。
/// 例:「筋トレ、12月5日（金）19:30、スクワット 3セット、消費 200 kcal。編集する」
///
/// [label]（送信キューのラベル）を渡すと、最後にその文字を足す:
/// - 送信待ち・変更を送信待ち: 「…。送信待ち。編集する」（押すと編集のシート）
/// - 送れませんでした: 「…。送れませんでした」（押すとダイアログ。「編集する」は付けない）
/// - 削除を送信待ち: 「…。削除を送信待ち」（ふつうは押せない。[exerciseRecordStatusLabel] と同じ）
String exerciseRecordEditLabel(ExerciseRecord record, {OutboxRowLabel? label}) {
  final spoken = _exerciseRecordSpokenText(record);
  if (label == null) return '$spoken。編集する';
  return switch (label) {
    OutboxRowLabel.pending ||
    OutboxRowLabel.pendingUpdate =>
      '$spoken。${label.text}。編集する',
    OutboxRowLabel.pendingDelete ||
    OutboxRowLabel.failed =>
      exerciseRecordStatusLabel(record, label),
  };
}

/// 送信キューのラベル [label] のある、押せないカードの読み上げ（ボタンにしない。「編集する」は付けない）。
/// 例:「筋トレ、12月5日（金）19:30、スクワット 3セット、消費 200 kcal。削除を送信待ち」
String exerciseRecordStatusLabel(ExerciseRecord record, OutboxRowLabel label) =>
    '${_exerciseRecordSpokenText(record)}。${label.text}';

/// 読み上げの本体（見出し・日時・題名・ノート・補足を「、」でつなぐ）
String _exerciseRecordSpokenText(ExerciseRecord record) => [
      exerciseRecordKindLabel(record),
      recordDateTimeLabel(record.recordedAt),
      exerciseRecordTitle(record),
      exerciseRecordNote(record),
      exerciseRecordMeta(record),
    ].whereType<String>().join('、');

/// 見出しの種別。筋トレ・有酸素はまとめた名前、どちらでもない種類は種類の名前（ヨガなど）
String exerciseRecordKindLabel(ExerciseRecord record) {
  final kind = exerciseKindOf(record.exerciseType);
  return kind == ExerciseKind.other
      ? exerciseTypeLabel(record.exerciseType)
      : kind.label;
}

/// 題名。例:「ランニング 5.0 km · 30分」
///
/// - 種目まで決まっている種類（ランニングなど）: 種類の名前 + 距離 + 「 · 」+ 時間
/// - 大まかな種類（筋トレ・有酸素・その他）: メモに意味のある文字があればそのメモ
///   （例:「プランク 1分 × 3セット」）、なければ種類の名前 + 距離 + 時間
String exerciseRecordTitle(ExerciseRecord record) {
  final specific = exerciseTypeIsSpecific(record.exerciseType);
  final meaningfulMemo = exerciseMemoIsMeaningful(
    record.memo,
    exerciseType: record.exerciseType,
  );

  if (!specific && meaningfulMemo) {
    return record.memo!.trim();
  }

  final head = StringBuffer(exerciseTypeLabel(record.exerciseType));
  if (record.distance != null) {
    head.write(' ${record.distance!.toStringAsFixed(1)} km');
  }
  return [
    head.toString(),
    if (record.duration != null) '${record.duration}分',
  ].join(' · ');
}

/// ノート。種目まで決まっている種類で、メモに意味のある文字があるときだけ。
/// （大まかな種類ではメモが題名になる。数値と単位だけのメモは題名・補足と二重になるので出さない）
String? exerciseRecordNote(ExerciseRecord record) {
  if (!exerciseTypeIsSpecific(record.exerciseType)) return null;
  if (!exerciseMemoIsMeaningful(
    record.memo,
    exerciseType: record.exerciseType,
  )) {
    return null;
  }
  return record.memo!.trim();
}

/// 補足。例:「消費 320 kcal · メッセージから」。どちらも無ければ null
String? exerciseRecordMeta(ExerciseRecord record) {
  final parts = <String>[
    if (record.calories != null)
      '消費 ${NumberFormat('#,###').format(record.calories!.round())} kcal',
    if (record.source == 'message') 'メッセージから',
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

// ============================================
// Previews
// ============================================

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
    home: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ),
  );
}

ExerciseRecord _record(
  String id,
  String type,
  DateTime at, {
  String? memo,
  int? duration,
  double? distance,
  double? calories,
  String source = 'message',
}) =>
    ExerciseRecord(
      id: id,
      clientId: 'client-1',
      exerciseType: type,
      memo: memo,
      duration: duration,
      distance: distance,
      calories: calories,
      recordedAt: at,
      source: source,
      createdAt: at,
      updatedAt: at,
    );

Widget _previewRecords() {
  final now = DateTime.now();
  return Column(
    children: [
      ExerciseRecordCard(
        record: _record('1', 'running', now,
            duration: 30, distance: 5, calories: 320),
      ),
      const SizedBox(height: 16),
      ExerciseRecordCard(
        record: _record('2', 'strength_training', now, memo: 'プランク 1分 × 3セット'),
      ),
      const SizedBox(height: 16),
      // 直接記録（manual）は押せる（日時の右に矢印）
      ExerciseRecordCard(
        record: _record('3', 'yoga', now,
            duration: 45, memo: '朝のストレッチを中心に', source: 'manual'),
        onTap: () {},
      ),
    ],
  );
}

@Preview(name: 'ExerciseRecordCard - 通常')
Widget previewExerciseRecordCard() =>
    _previewApp(Brightness.light, 1, _previewRecords());

@Preview(name: 'ExerciseRecordCard - ダーク')
Widget previewExerciseRecordCardDark() =>
    _previewApp(Brightness.dark, 1, _previewRecords());

@Preview(name: 'ExerciseRecordCard - 文字拡大 1.35')
Widget previewExerciseRecordCardLargeText() =>
    _previewApp(Brightness.light, 1.35, _previewRecords());

/// 送信キューのラベルのあるカード（フェーズ10.4）。送信待ち・変更を送信待ちは押せる（編集のシート）、
/// 削除を送信待ちは押せない（矢印なし）、送れませんでしたは押せる（ダイアログ）
Widget _previewOutboxRecords() {
  final now = DateTime.now();
  ExerciseRecord manual(String id, String type, {String? memo}) => _record(
        id,
        type,
        now,
        memo: memo,
        duration: 30,
        calories: 200,
        source: 'manual',
      );
  final cards = [
    (
      manual('pending', 'strength_training', memo: 'スクワット 3セット'),
      OutboxRowLabel.pending
    ),
    (manual('update', 'running', memo: '公園を一周'), OutboxRowLabel.pendingUpdate),
    (manual('delete', 'cardio', memo: 'ウォーキング'), OutboxRowLabel.pendingDelete),
    (manual('failed', 'yoga', memo: '朝のストレッチを中心に'), OutboxRowLabel.failed),
  ];
  return Column(
    children: [
      for (final (index, (record, label)) in cards.indexed) ...[
        if (index > 0) const SizedBox(height: AppSpacing.cardGap),
        ExerciseRecordCard(
          record: record,
          label: label,
          onTap: label == OutboxRowLabel.pendingDelete ? null : () {},
        ),
      ],
    ],
  );
}

@Preview(name: 'ExerciseRecordCard - 送信キューのラベル（ライト）')
Widget previewExerciseRecordCardOutbox() =>
    _previewApp(Brightness.light, 1, _previewOutboxRecords());

@Preview(name: 'ExerciseRecordCard - 送信キューのラベル（ダーク）')
Widget previewExerciseRecordCardOutboxDark() =>
    _previewApp(Brightness.dark, 1, _previewOutboxRecords());

@Preview(name: 'ExerciseRecordCard - 送信キューのラベル（文字 2.0）')
Widget previewExerciseRecordCardOutboxExtraLargeText() =>
    _previewApp(Brightness.light, 2.0, _previewOutboxRecords());
