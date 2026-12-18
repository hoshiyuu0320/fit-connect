import 'package:pocket_buddy/shared/utils/date_time_converter.dart';

/// トレーナーの日付単位の例外（休み）。テーブル trainer_schedule_exceptions の1行。
///
/// - [startTime] / [endTime] がどちらも null → その日は終日休み
/// - どちらも値あり → その日のその時間帯だけ休み（"HH:mm:ss"。終わりは "24:00:00" を取り得る）
///
/// build_runner を回さずに済むよう、fromJson / toJson は手書きにしている。
class TrainerScheduleException {
  final String id;
  final String trainerId;

  /// 対象日 "YYYY-MM-DD"（date 型。タイムゾーン変換しないよう文字列のまま持つ）
  final String exceptionDate;
  final String? startTime;
  final String? endTime;

  /// 現状は 'off' のみ
  final String kind;
  final DateTime createdAt;
  final DateTime updatedAt;

  const TrainerScheduleException({
    required this.id,
    required this.trainerId,
    required this.exceptionDate,
    this.startTime,
    this.endTime,
    required this.kind,
    required this.createdAt,
    required this.updatedAt,
  });

  static const String kindOff = 'off';

  /// 終日の例外か（開始・終了がどちらも null）
  bool get isAllDay => startTime == null && endTime == null;

  bool get isOff => kind == kindOff;

  factory TrainerScheduleException.fromJson(Map<String, dynamic> json) {
    const converter = DateTimeConverter();
    return TrainerScheduleException(
      id: json['id'] as String,
      trainerId: json['trainer_id'] as String,
      exceptionDate: json['exception_date'] as String,
      startTime: json['start_time'] as String?,
      endTime: json['end_time'] as String?,
      kind: json['kind'] as String? ?? kindOff,
      createdAt: converter.fromJson(json['created_at'] as String),
      updatedAt: converter.fromJson(json['updated_at'] as String),
    );
  }

  Map<String, dynamic> toJson() {
    const converter = DateTimeConverter();
    return <String, dynamic>{
      'id': id,
      'trainer_id': trainerId,
      'exception_date': exceptionDate,
      'start_time': startTime,
      'end_time': endTime,
      'kind': kind,
      'created_at': converter.toJson(createdAt),
      'updated_at': converter.toJson(updatedAt),
    };
  }
}
