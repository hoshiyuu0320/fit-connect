import 'dart:async';
import 'dart:io';

import 'package:fit_connect_mobile/features/exercise_records/data/exercise_repository.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/data/meal_repository.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/weight_records/data/weight_repository.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';

import '../../quick_record/fakes.dart';

// 送る係（OutboxSender）のテスト用の偽物（Supabase・ストレージには出ない）。
//
// - FakeRecordWrites: 体重・食事・運動の repository の書き込み（作成・直せる列の更新・削除）を、呼ばれた順に残す。
//   失敗させられる（failNext は次の 1 回、failAlways は消すまで毎回）・Completer（holds）で返さないでおける
// - EventRecordPhotoStorage: 写真の保存の偽物（FakeRecordPhotoStorage）に、決めたパスへ上げた順を events に残す
// - FakeTimers: 間隔のタイマーを作る関数の代わり（掛けた長さを残し、テストから鳴らす）

/// 記録の書き込み 1 回（[method] は 'createWeight'・'updateMeal'・'deleteExercise' など。
/// [args] は作成の引数〈clientId・weight など〉、更新は直す列、削除は空）
typedef RecordWrite = ({
  String method,
  String recordId,
  Map<String, Object?> args,
});

/// 記録の書き込みを残すだけの repository 3 つ（[weight]・[meal]・[exercise]）
class FakeRecordWrites {
  FakeRecordWrites(this.events);

  /// 起きたこと（書き込みは `'<method>:<recordId>'`。写真のアップロードと同じリストに、起きた順に残す）
  final List<String> events;

  /// 呼ばれた書き込み（呼ばれた順。失敗した試行も含む）
  final writes = <RecordWrite>[];

  /// method → 次の呼び出しから 1 回ずつ投げる例外（先頭から使う）
  final _nextErrors = <String, List<Object>>{};

  /// method → 投げる例外（消すまで毎回。[_nextErrors] が先）
  final failAlways = <String, Object>{};

  /// method → Completer。入れておくと、その書き込みはこれが終わるまで返らない（[holds] を待ったあとに例外を見る）
  final holds = <String, Completer<void>>{};

  /// 書き込みの途中で呼ぶ関数（呼ばれたことを残したあと・[holds] を待つ前）
  void Function(RecordWrite write)? onWrite;

  late final WeightRepository weight = _FakeWeightRepository(this);
  late final MealRepository meal = _FakeMealRepository(this);
  late final ExerciseRepository exercise = _FakeExerciseRepository(this);

  /// [method] の次の呼び出し 1 回を [error] で失敗させる（何度も足せる。足した順に使う）
  void failNext(String method, Object error) =>
      _nextErrors.putIfAbsent(method, () => <Object>[]).add(error);

  /// [method] の書き込み（呼ばれた順）
  List<RecordWrite> callsOf(String method) => [
        for (final write in writes)
          if (write.method == method) write
      ];

  /// 呼ばれた method（呼ばれた順）
  List<String> get methods => [for (final write in writes) write.method];

  Future<void> _call(
    String method,
    String recordId,
    Map<String, Object?> args,
  ) async {
    final write = (method: method, recordId: recordId, args: args);
    writes.add(write);
    events.add('$method:$recordId');
    onWrite?.call(write);
    final gate = holds[method];
    if (gate != null) await gate.future;
    final queued = _nextErrors[method];
    if (queued != null && queued.isNotEmpty) throw queued.removeAt(0);
    final error = failAlways[method];
    if (error != null) throw error;
  }
}

final _rowTime = DateTime.utc(2026, 12, 5, 22);

class _FakeWeightRepository implements WeightRepository {
  _FakeWeightRepository(this._writes);

  final FakeRecordWrites _writes;

  WeightRecord _row(String id, {String clientId = 'client'}) => WeightRecord(
        id: id,
        clientId: clientId,
        weight: 60,
        recordedAt: _rowTime,
        source: 'manual',
        createdAt: _rowTime,
        updatedAt: _rowTime,
      );

  @override
  Future<WeightRecord> createWeightRecord({
    required String id,
    required String clientId,
    required double weight,
    String? notes,
    DateTime? recordedAt,
  }) async {
    await _writes._call('createWeight', id, {
      'clientId': clientId,
      'weight': weight,
      'notes': notes,
      'recordedAt': recordedAt,
    });
    return _row(id, clientId: clientId);
  }

  @override
  Future<WeightRecord> updateWeightRecordColumns(
    String id,
    Map<String, Object?> changes,
  ) async {
    await _writes._call('updateWeight', id, Map.of(changes));
    return _row(id);
  }

  @override
  Future<void> deleteWeightRecord(String id) =>
      _writes._call('deleteWeight', id, const {});

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeMealRepository implements MealRepository {
  _FakeMealRepository(this._writes);

  final FakeRecordWrites _writes;

  MealRecord _row(String id, {String clientId = 'client'}) => MealRecord(
        id: id,
        clientId: clientId,
        mealType: 'dinner',
        recordedAt: _rowTime,
        source: 'manual',
        createdAt: _rowTime,
        updatedAt: _rowTime,
      );

  @override
  Future<MealRecord> createMealRecord({
    required String id,
    required String clientId,
    required String mealType,
    String? notes,
    List<String>? images,
    Map<String, dynamic>? estimateColumns,
    DateTime? recordedAt,
  }) async {
    await _writes._call('createMeal', id, {
      'clientId': clientId,
      'mealType': mealType,
      'notes': notes,
      'images': images == null ? null : List.of(images),
      'estimateColumns':
          estimateColumns == null ? null : Map.of(estimateColumns),
      'recordedAt': recordedAt,
    });
    return _row(id, clientId: clientId);
  }

  @override
  Future<MealRecord> updateMealRecordColumns(
    String id,
    Map<String, Object?> changes,
  ) async {
    await _writes._call('updateMeal', id, Map.of(changes));
    return _row(id);
  }

  @override
  Future<void> deleteMealRecord(String id) =>
      _writes._call('deleteMeal', id, const {});

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _FakeExerciseRepository implements ExerciseRepository {
  _FakeExerciseRepository(this._writes);

  final FakeRecordWrites _writes;

  ExerciseRecord _row(String id, {String clientId = 'client'}) =>
      ExerciseRecord(
        id: id,
        clientId: clientId,
        exerciseType: 'running',
        recordedAt: _rowTime,
        source: 'manual',
        createdAt: _rowTime,
        updatedAt: _rowTime,
      );

  @override
  Future<ExerciseRecord> createExerciseRecord({
    required String id,
    required String clientId,
    required String exerciseType,
    String? memo,
    int? duration,
    double? calories,
    DateTime? recordedAt,
  }) async {
    await _writes._call('createExercise', id, {
      'clientId': clientId,
      'exerciseType': exerciseType,
      'memo': memo,
      'duration': duration,
      'calories': calories,
      'recordedAt': recordedAt,
    });
    return _row(id, clientId: clientId);
  }

  @override
  Future<ExerciseRecord> updateExerciseRecordColumns(
    String id,
    Map<String, Object?> changes,
  ) async {
    await _writes._call('updateExercise', id, Map.of(changes));
    return _row(id);
  }

  @override
  Future<void> deleteExerciseRecord(String id) =>
      _writes._call('deleteExercise', id, const {});

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// 決めたパスへ上げた順を [events] にも残す写真の保存（`'upload:<path>'`。失敗した試行も含む）
class EventRecordPhotoStorage extends FakeRecordPhotoStorage {
  EventRecordPhotoStorage(this.events, {super.userId});

  final List<String> events;

  @override
  Future<void> uploadToPath(File file, String path) {
    events.add('upload:$path');
    return super.uploadToPath(file, path);
  }
}

/// 間隔のタイマーを作る関数の代わり（[create] を OutboxSender の createTimer に渡す）
class FakeTimers {
  /// 作ったタイマー（作った順。止めたもの・鳴らしたものも含む）
  final timers = <FakeTimer>[];

  Timer create(Duration duration, void Function() callback) {
    final timer = FakeTimer(duration, callback);
    timers.add(timer);
    return timer;
  }

  /// 作ったタイマーの長さ（作った順）
  List<Duration> get durations => [for (final timer in timers) timer.duration];

  /// まだ鳴っていない・止められていないタイマー
  List<FakeTimer> get active => [
        for (final timer in timers)
          if (timer.isActive) timer,
      ];
}

/// テストから鳴らすタイマー
class FakeTimer implements Timer {
  FakeTimer(this.duration, this._callback);

  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  /// 鳴る前に止められたか
  bool cancelled = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => _active ? 0 : 1;

  @override
  void cancel() {
    if (_active) cancelled = true;
    _active = false;
  }

  /// 鳴らす（止められた・鳴ったタイマーは StateError）
  void fire() {
    if (!_active) throw StateError('止められた・鳴ったタイマーです（$duration）');
    _active = false;
    _callback();
  }
}
