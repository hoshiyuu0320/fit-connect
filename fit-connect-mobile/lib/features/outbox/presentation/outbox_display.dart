import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/outbox/domain/outbox_outcome.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';

// ============================================
// 記録のタブに送信キューを重ねる（フェーズ10.4 計画 Task 6。計画上の判断 5〜9・12）
//
// 記録のタブ（体重・食事・運動）が、届いている行（DB の行）と送信キューの項目を合わせて一覧にするための純関数。
// Flutter の画面には触れない（行の見た目はタブ、ラベルの見た目は OutboxRowStatusLabel）。
//
// - 同じ記録（kind と recordId）の項目を、キューの並びのまま 1 つの組にする
// - 先頭の行（leading）: 作成の項目（待ち・送信中・送れなかった）から作る行。届いている行（records）に同じ id が
//   あるものは出さない（届いた行と送信待ちの行は id が同じ。計画上の判断 12）。日時の新しい順
// - 届いている行（decorate）: その記録の組の作成・編集の値を、キューの並びの順に重ねる（削除は値を変えない）。
//   ラベルは組で決める（下の _labelOf）
// - 日時は端末の時刻（toLocal）にして出す。作成の行の日時は recordedAt、無ければ押した時刻（pressedAt）
//
// 計画に足した判断:
// - 届いている行に作成の項目が重なっているとき（前の試行は届いたが、結果が分からないまま送り直し待ち）も、
//   作成の値を重ね「送信待ち」にする（2 回目の送信で、作成の値に UPDATE されるため）
// - 一覧に行が無い、送れなかった項目（ほかの端末で消された記録の編集〈notFound〉など。値の元の行が無いので行を作れない）は
//   [OutboxOverlay.failedWithoutRow] で返す（タブが「送れませんでした」の行として出し、押すとダイアログ）
// ============================================

/// 行のラベル（文言の表の「行のラベル」）
enum OutboxRowLabel {
  /// 送信待ちの作成（待ち・送信中）
  pending('送信待ち'),

  /// 送信待ちの編集（待ち・送信中）
  pendingUpdate('変更を送信待ち'),

  /// 送信待ちの削除（待ち・送信中。行は押せない）
  pendingDelete('削除を送信待ち'),

  /// 送れなかった（作成・編集・削除とも。押すとダイアログ）
  failed('送れませんでした');

  const OutboxRowLabel(this.text);

  /// 画面に出す文字（読み上げにも使う）
  final String text;
}

/// 送れなかった理由のコード [reason]（`OutboxFailureReason`）を、ダイアログの本文にする（文言の表の「理由」）。
/// 知らないコード・null は「この内容では送れませんでした。」
String outboxFailureReasonText(String? reason) => switch (reason) {
      OutboxFailureReason.recordedAtOutOfRange =>
        '日時が記録できる範囲（31日前から今まで）の外です。端末の時計がずれていないか確かめてください。',
      OutboxFailureReason.notFound => '記録が見つかりませんでした。ほかの端末で削除された可能性があります。',
      OutboxFailureReason.photoMissing => '写真が見つかりませんでした。写真を選び直してください。',
      OutboxFailureReason.photoRejected => '写真を保存できませんでした。',
      _ => 'この内容では送れませんでした。',
    };

/// 一覧の 1 行（届いている行か、送信キューの作成の項目から作った行）
class OutboxListEntry<T> {
  /// [localPhotos] は変更できない複製にする
  OutboxListEntry({
    required this.id,
    required this.record,
    this.label,
    this.item,
    Map<String, File> localPhotos = const {},
    required this.canEdit,
  }) : localPhotos = Map.unmodifiable(localPhotos);

  /// 行を見分ける id（記録の id）。届いた行と送信待ちの作成の行で同じなので、タブは `ValueKey(entry.id)` を
  /// 行の key にする（並びが変わっても、届いても、行の状態が混ざらない）
  final String id;

  /// 出す値（送信待ちの値を重ねたもの）。編集のシートにもこのまま渡す（`editing: entry.record`）
  final T record;

  /// ラベル。null なら届いている行のまま（重なっている項目が無い）
  final OutboxRowLabel? label;

  /// 重なっている項目（送れなかった組では、その送れなかった項目。ほかは組の最後の項目）。ラベルが無ければ null
  final OutboxItem? item;

  /// 上げる先のパス → 端末のコピー（食事だけ。`record.images` のうち、まだ端末にしかない写真）。変更できない
  final Map<String, File> localPhotos;

  /// 押すと編集のシートを開けるか（送信待ちの作成・編集の行と、ラベルの無い直接記録〈`source == 'manual'`〉の行）
  final bool canEdit;

  /// 送れなかった行か（押すと `showOutboxFailedDialog`）
  bool get isFailed => label == OutboxRowLabel.failed;

  @override
  String toString() =>
      'OutboxListEntry($id, label: ${label?.name}, canEdit: $canEdit)';
}

/// 記録のタブの一覧に、送信キューを重ねたもの（[weightOutboxOverlay]・[mealOutboxOverlay]・[exerciseOutboxOverlay]）。
///
/// タブは [leading] を先頭に、届いている行は [decorate] して出し、[failedWithoutRow] を「送れませんでした」の行として出す。
/// 作るときに渡す records と、[decorate] する行は同じものにする（records に無い行を decorate すると、
/// その行の作成の項目が [leading] にも出る）
class OutboxOverlay<T> {
  OutboxOverlay._(
    this._adapter, {
    required RecordKind kind,
    required OutboxSnapshot snapshot,
    required Iterable<T> records,
  }) : _snapshot = snapshot {
    for (final item in snapshot.items) {
      if (item.kind != kind) continue;
      _groups.putIfAbsent(item.recordId, () => <OutboxItem>[]).add(item);
    }

    final shownIds = {for (final record in records) _adapter.idOf(record)};
    final created = <({OutboxListEntry<T> entry, int order})>[];
    final unplaced = <String>{};
    for (final MapEntry(key: recordId, value: group) in _groups.entries) {
      if (shownIds.contains(recordId)) continue;
      final entry = _leadingEntry(recordId, group);
      if (entry == null) {
        unplaced.add(recordId);
      } else {
        created.add((entry: entry, order: created.length));
      }
    }
    // 日時の新しい順。同じ日時は、キューの後ろ（あとで足した）ほうを先に
    created.sort((a, b) {
      final byDate = _adapter
          .recordedAtOf(b.entry.record)
          .compareTo(_adapter.recordedAtOf(a.entry.record));
      return byDate != 0 ? byDate : b.order.compareTo(a.order);
    });
    leading = List.unmodifiable([for (final row in created) row.entry]);
    failedWithoutRow = List.unmodifiable([
      for (final item in snapshot.items)
        if (item.kind == kind &&
            item.state == OutboxState.failed &&
            unplaced.contains(item.recordId))
          item,
    ]);
  }

  final _RecordAdapter<T> _adapter;
  final OutboxSnapshot _snapshot;

  /// 記録の id → その記録の項目（キューの並び）
  final Map<String, List<OutboxItem>> _groups = {};

  /// 一覧の先頭に出す行: この種類の作成の項目（待ち・送信中・送れなかった）から作った行のうち、
  /// 届いている行（作るときに渡した records）に同じ id が無いもの。日時の新しい順。変更できない
  late final List<OutboxListEntry<T>> leading;

  /// 一覧に行が無い、送れなかった項目（キューの並び。変更できない）。届いている行（records）に無い記録の編集・削除
  /// （ほかの端末で消された記録の編集〈notFound〉・一覧の期間の外の記録など）と、値が読めず行を作れない作成。
  /// タブは「送れませんでした」の行として出し、押すと `showOutboxFailedDialog(..., canFix: false)`
  /// （直す元の行が無いので「直して送る」は出さない）
  late final List<OutboxItem> failedWithoutRow;

  /// 届いている行 [record] に、その記録の項目を重ねた行。項目が無ければ、ラベルの無い行
  /// （押せるのは直接記録〈`source == 'manual'`〉だけ）
  OutboxListEntry<T> decorate(T record) {
    final id = _adapter.idOf(record);
    final group = _groups[id];
    if (group == null) {
      return OutboxListEntry<T>(
        id: id,
        record: record,
        canEdit: _adapter.sourceOf(record) == _manualSource,
      );
    }
    return _entryFor(id, record, group);
  }

  /// 組 [group] の作成の項目から作る、先頭の行。作成の項目が無い・値が読めなければ null
  OutboxListEntry<T>? _leadingEntry(String recordId, List<OutboxItem> group) {
    final createIndex =
        group.indexWhere((item) => item.operation == OutboxOperation.create);
    if (createIndex < 0) return null;
    final T? base;
    try {
      base = _adapter.fromCreate(group[createIndex]);
    } catch (e) {
      debugPrint('[outbox] 送信待ちの作成から行を作れませんでした: $e');
      return null;
    }
    if (base == null) {
      debugPrint('[outbox] 送信待ちの作成の値が読めないので、行を出しません: '
          '${group[createIndex]}');
      return null;
    }
    return _entryFor(recordId, base, group, from: createIndex);
  }

  /// [record] に、組 [group] の [from] から後ろの作成・編集の値・日時・写真を重ねた行（ラベルは組で決める）
  OutboxListEntry<T> _entryFor(
    String id,
    T record,
    List<OutboxItem> group, {
    int from = 0,
  }) {
    var current = record;
    OutboxItem? photoSource;
    for (final item in group.skip(from)) {
      if (item.operation == OutboxOperation.delete) continue;
      current = _adapter.apply(current, item);
      if (item.photos != null) photoSource = item;
    }

    var localPhotos = const <String, File>{};
    final photos = photoSource?.photos;
    if (photoSource != null && photos != null && _adapter.hasPhotos) {
      final uid = photoSource.uid;
      current = _adapter.withImages(
        current,
        photos.isEmpty
            ? null
            : [for (final photo in photos) photo.uploadPathFor(uid)],
      );
      localPhotos = {
        for (final photo in photos.whereType<OutboxLocalPhoto>())
          if (_snapshot.photoFile(photo.photoId) case final file?)
            photo.uploadPathFor(uid): file,
      };
    }

    final label = _labelOf(group);
    return OutboxListEntry<T>(
      id: id,
      record: current,
      label: label,
      item: _failedItemOf(group) ?? group.last,
      localPhotos: localPhotos,
      canEdit: label == OutboxRowLabel.pending ||
          label == OutboxRowLabel.pendingUpdate,
    );
  }

  /// 組のラベル: 送れなかった項目があれば「送れませんでした」、最後が削除なら「削除を送信待ち」、
  /// 作成があれば「送信待ち」、ほかは「変更を送信待ち」（送信中は送信待ちに数える）
  static OutboxRowLabel _labelOf(List<OutboxItem> group) {
    if (_failedItemOf(group) != null) return OutboxRowLabel.failed;
    if (group.last.operation == OutboxOperation.delete) {
      return OutboxRowLabel.pendingDelete;
    }
    if (group.any((item) => item.operation == OutboxOperation.create)) {
      return OutboxRowLabel.pending;
    }
    return OutboxRowLabel.pendingUpdate;
  }

  static OutboxItem? _failedItemOf(List<OutboxItem> group) {
    for (final item in group) {
      if (item.state == OutboxState.failed) return item;
    }
    return null;
  }
}

/// 体重のタブ。[records] は一覧に出す届いている行（[OutboxOverlay.decorate] する行）
OutboxOverlay<WeightRecord> weightOutboxOverlay(
  OutboxSnapshot snapshot, {
  required Iterable<WeightRecord> records,
}) =>
    OutboxOverlay._(
      const _WeightAdapter(),
      kind: RecordKind.weight,
      snapshot: snapshot,
      records: records,
    );

/// 食事のタブ。[records] は一覧に出す届いている行（[OutboxOverlay.decorate] する行）。
/// 行の `images` は写真の上げる先の並び、[OutboxListEntry.localPhotos] はまだ端末にしかない写真
OutboxOverlay<MealRecord> mealOutboxOverlay(
  OutboxSnapshot snapshot, {
  required Iterable<MealRecord> records,
}) =>
    OutboxOverlay._(
      const _MealAdapter(),
      kind: RecordKind.meal,
      snapshot: snapshot,
      records: records,
    );

/// 運動のタブ。[records] は一覧に出す届いている行（[OutboxOverlay.decorate] する行）
OutboxOverlay<ExerciseRecord> exerciseOutboxOverlay(
  OutboxSnapshot snapshot, {
  required Iterable<ExerciseRecord> records,
}) =>
    OutboxOverlay._(
      const _ExerciseAdapter(),
      kind: RecordKind.exercise,
      snapshot: snapshot,
      records: records,
    );

// ============================================
// 種類ごとの行の作り方・重ね方
// ============================================

/// 直接記録の出どころ
const String _manualSource = 'manual';

/// 種類ごとの行の扱い（作成の項目から作る・項目の値を重ねる）
abstract class _RecordAdapter<T> {
  const _RecordAdapter();

  String idOf(T record);

  String sourceOf(T record);

  DateTime recordedAtOf(T record);

  /// 作成の項目 [create] の行のもと（id・client_id・出どころ・日時・作成時刻と、必須の列）。値は [apply] で重ねる。
  /// 必須の列が読めなければ null
  T? fromCreate(OutboxItem create);

  /// [record] に、項目 [item] の values（知っている列だけ。型の違う値は無視）と日時（null ならそのまま）を重ねる
  T apply(T record, OutboxItem item);

  /// 写真の列（images）を送信キューで扱う種類か（食事だけ）
  bool get hasPhotos => false;

  /// [record] の写真の列を [images] にする（[hasPhotos] の種類だけ）
  T withImages(T record, List<String>? images) => record;
}

/// 作成の項目の、行の日時（端末の時刻。選んだ日時、無ければ押した時刻）
DateTime _createdRecordedAt(OutboxItem create) =>
    (create.recordedAt ?? create.pressedAt).toLocal();

class _WeightAdapter extends _RecordAdapter<WeightRecord> {
  const _WeightAdapter();

  @override
  String idOf(WeightRecord record) => record.id;

  @override
  String sourceOf(WeightRecord record) => record.source;

  @override
  DateTime recordedAtOf(WeightRecord record) => record.recordedAt;

  @override
  WeightRecord? fromCreate(OutboxItem create) {
    final weight = create.values['weight'];
    if (weight is! num || !weight.isFinite) return null;
    final pressedAt = create.pressedAt.toLocal();
    return WeightRecord(
      id: create.recordId,
      clientId: create.clientId,
      weight: weight.toDouble(),
      recordedAt: _createdRecordedAt(create),
      source: _manualSource,
      createdAt: pressedAt,
      updatedAt: pressedAt,
    );
  }

  @override
  WeightRecord apply(WeightRecord record, OutboxItem item) {
    final values = item.values;
    return WeightRecord(
      id: record.id,
      clientId: record.clientId,
      weight: _doubleOr(values, 'weight', record.weight),
      notes: _nullableStringOr(values, 'notes', record.notes),
      recordedAt: item.recordedAt?.toLocal() ?? record.recordedAt,
      source: record.source,
      messageId: record.messageId,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
    );
  }
}

class _MealAdapter extends _RecordAdapter<MealRecord> {
  const _MealAdapter();

  @override
  String idOf(MealRecord record) => record.id;

  @override
  String sourceOf(MealRecord record) => record.source;

  @override
  DateTime recordedAtOf(MealRecord record) => record.recordedAt;

  @override
  bool get hasPhotos => true;

  @override
  MealRecord? fromCreate(OutboxItem create) {
    final mealType = create.values['meal_type'];
    if (mealType is! String || mealType.isEmpty) return null;
    final pressedAt = create.pressedAt.toLocal();
    return MealRecord(
      id: create.recordId,
      clientId: create.clientId,
      mealType: mealType,
      recordedAt: _createdRecordedAt(create),
      source: _manualSource,
      createdAt: pressedAt,
      updatedAt: pressedAt,
    );
  }

  @override
  MealRecord apply(MealRecord record, OutboxItem item) => _copy(
        record,
        values: item.values,
        recordedAt: item.recordedAt?.toLocal(),
      );

  @override
  MealRecord withImages(MealRecord record, List<String>? images) =>
      _copy(record, images: images, replaceImages: true);

  /// [record] に [values]（知っている列だけ）・[recordedAt]（null ならそのまま）・[images]（[replaceImages] のときだけ）
  /// を重ねる（null にする列もあるので copyWith は使わない）
  static MealRecord _copy(
    MealRecord record, {
    Map<String, Object?> values = const {},
    DateTime? recordedAt,
    List<String>? images,
    bool replaceImages = false,
  }) =>
      MealRecord(
        id: record.id,
        clientId: record.clientId,
        mealType: _stringOr(values, 'meal_type', record.mealType),
        notes: _nullableStringOr(values, 'notes', record.notes),
        images: replaceImages ? images : record.images,
        calories: _nullableDoubleOr(values, 'calories', record.calories),
        proteinG: _nullableDoubleOr(values, 'protein_g', record.proteinG),
        fatG: _nullableDoubleOr(values, 'fat_g', record.fatG),
        carbsG: _nullableDoubleOr(values, 'carbs_g', record.carbsG),
        estimatedByAi: _boolOr(values, 'estimated_by_ai', record.estimatedByAi),
        aiFoods: _foodsOr(values, 'ai_foods', record.aiFoods),
        aiSource: _nullableStringOr(values, 'ai_source', record.aiSource),
        recordedAt: recordedAt ?? record.recordedAt,
        source: record.source,
        messageId: record.messageId,
        createdAt: record.createdAt,
        updatedAt: record.updatedAt,
      );
}

class _ExerciseAdapter extends _RecordAdapter<ExerciseRecord> {
  const _ExerciseAdapter();

  @override
  String idOf(ExerciseRecord record) => record.id;

  @override
  String sourceOf(ExerciseRecord record) => record.source;

  @override
  DateTime recordedAtOf(ExerciseRecord record) => record.recordedAt;

  @override
  ExerciseRecord? fromCreate(OutboxItem create) {
    final exerciseType = create.values['exercise_type'];
    if (exerciseType is! String || exerciseType.isEmpty) return null;
    final pressedAt = create.pressedAt.toLocal();
    return ExerciseRecord(
      id: create.recordId,
      clientId: create.clientId,
      exerciseType: exerciseType,
      recordedAt: _createdRecordedAt(create),
      source: _manualSource,
      createdAt: pressedAt,
      updatedAt: pressedAt,
    );
  }

  @override
  ExerciseRecord apply(ExerciseRecord record, OutboxItem item) {
    final values = item.values;
    return ExerciseRecord(
      id: record.id,
      clientId: record.clientId,
      exerciseType: _stringOr(values, 'exercise_type', record.exerciseType),
      memo: _nullableStringOr(values, 'memo', record.memo),
      images: record.images,
      duration: _nullableIntOr(values, 'duration', record.duration),
      distance: _nullableDoubleOr(values, 'distance', record.distance),
      calories: _nullableDoubleOr(values, 'calories', record.calories),
      recordedAt: item.recordedAt?.toLocal() ?? record.recordedAt,
      source: record.source,
      messageId: record.messageId,
      createdAt: record.createdAt,
      updatedAt: record.updatedAt,
      sourceMessage: record.sourceMessage,
    );
  }
}

// ============================================
// values の読み取り（キーが無い・型が違う値は元の値のまま。null は空にする）
// ============================================

/// 空にできない文字列の列
String _stringOr(Map<String, Object?> values, String key, String fallback) {
  final value = values[key];
  return value is String && value.isNotEmpty ? value : fallback;
}

/// 空にできる文字列の列
String? _nullableStringOr(
  Map<String, Object?> values,
  String key,
  String? fallback,
) {
  if (!values.containsKey(key)) return fallback;
  final value = values[key];
  if (value == null) return null;
  return value is String ? value : fallback;
}

/// 空にできない数の列
double _doubleOr(Map<String, Object?> values, String key, double fallback) {
  final value = values[key];
  return value is num && value.isFinite ? value.toDouble() : fallback;
}

/// 空にできる数の列
double? _nullableDoubleOr(
  Map<String, Object?> values,
  String key,
  double? fallback,
) {
  if (!values.containsKey(key)) return fallback;
  final value = values[key];
  if (value == null) return null;
  return value is num && value.isFinite ? value.toDouble() : fallback;
}

/// 空にできる整数の列
int? _nullableIntOr(Map<String, Object?> values, String key, int? fallback) {
  if (!values.containsKey(key)) return fallback;
  final value = values[key];
  if (value == null) return null;
  return value is num && value.isFinite ? value.toInt() : fallback;
}

/// 真偽の列（null は false。モデルの既定）
bool _boolOr(Map<String, Object?> values, String key, bool fallback) {
  if (!values.containsKey(key)) return fallback;
  final value = values[key];
  if (value == null) return false;
  return value is bool ? value : fallback;
}

/// 推定の食品の列（`ai_foods`。食品の Map の並び）
List<EstimatedFood>? _foodsOr(
  Map<String, Object?> values,
  String key,
  List<EstimatedFood>? fallback,
) {
  if (!values.containsKey(key)) return fallback;
  final value = values[key];
  if (value == null) return null;
  if (value is! List) return fallback;
  try {
    return [
      for (final food in value)
        EstimatedFood.fromJson(Map<String, dynamic>.from(food as Map)),
    ];
  } catch (e) {
    debugPrint('[outbox] 送信待ちの推定の食品を読めませんでした: $e');
    return fallback;
  }
}
