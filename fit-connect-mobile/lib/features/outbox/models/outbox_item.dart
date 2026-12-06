import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;

import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

// ============================================
// オフラインの送信キュー（Outbox）の項目（フェーズ10.4 設計 §4.1・§4.5）
//
// 記録のシートで付けた記録の作成・編集・削除を、送る前に端末のファイル（OutboxStore）へ書く単位。
// 項目は不変で、状態を変えるときは copyWith で作り直す。ファイルの JSON は toJson・fromJson
// （値は JSON にできるものだけ。日時は UTC の ISO 8601〈末尾 Z〉）。
// 読めない JSON（知らない operation・kind・state、必須の欄が無い・型が違う）は FormatException
// ============================================

/// 項目の操作（記録の作成・編集・削除）
enum OutboxOperation { create, update, delete }

/// 項目の状態。届いた項目はキューから消すので、届いたという状態は無い
enum OutboxState {
  /// 待ち（次の回に送る）
  pending,

  /// 送信中（アプリが途中で終わったら、次の読み込みで待ちに戻す）
  sending,

  /// 送れなかった（拒否など。自動では送り直さない）
  failed,
}

// ============================================
// 写真（食事）
// ============================================

/// 項目の写真（食事）。
///
/// - [OutboxPhoto.stored]: もうストレージにある写真（元の記録の写真・AI の推定に使った写真）
/// - [OutboxPhoto.local]: 端末のコピー（`outbox/<uid>/photos/<photoId>.jpg`）。上げる先の `<uid>/<photoId>.jpg` は、
///   キューに入れるときに決まり、送り直しても変わらない（写真が増えない）
sealed class OutboxPhoto {
  const OutboxPhoto._();

  /// もうストレージにある写真（[storedPath] はバケット相対パス）
  const factory OutboxPhoto.stored(String storedPath) = OutboxStoredPhoto;

  /// 端末のコピー（[photoId] はコピーのファイル名で、上げる先のファイル名にもなる。UUID v4）
  const factory OutboxPhoto.local(String photoId) = OutboxLocalPhoto;

  /// [toJson] の形（`{"type": "stored", "path": ...}`・`{"type": "local", "photo_id": ...}`）から読む。
  /// 読めなければ [FormatException]
  factory OutboxPhoto.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('写真が JSON のオブジェクトではありません');
    }
    switch (json['type']) {
      case 'stored':
        final path = json['path'];
        if (path is! String || path.isEmpty) {
          throw const FormatException('ストレージの写真のパスがありません');
        }
        return OutboxPhoto.stored(path);
      case 'local':
        final photoId = json['photo_id'];
        if (photoId is! String || !OutboxLocalPhoto.isValidPhotoId(photoId)) {
          throw const FormatException('端末の写真の photoId が読めません');
        }
        return OutboxPhoto.local(photoId);
      default:
        throw FormatException('写真の種類が読めません: ${json['type']}');
    }
  }

  /// 上げる先（バケット相対パス）。stored はそのパス、local は `<uid>/<photoId>.jpg`
  String uploadPathFor(String uid);

  Map<String, Object?> toJson();
}

/// もうストレージにある写真（[OutboxPhoto.stored]）
final class OutboxStoredPhoto extends OutboxPhoto {
  const OutboxStoredPhoto(this.storedPath) : super._();

  /// バケット相対パス（`<uid>/<uuid>.jpg`・`<uid>/ai/<uuid>.jpg`）
  final String storedPath;

  @override
  String uploadPathFor(String uid) => storedPath;

  @override
  Map<String, Object?> toJson() => {'type': 'stored', 'path': storedPath};

  @override
  bool operator ==(Object other) =>
      other is OutboxStoredPhoto && other.storedPath == storedPath;

  @override
  int get hashCode => Object.hash(OutboxStoredPhoto, storedPath);

  @override
  String toString() => 'OutboxPhoto.stored($storedPath)';
}

/// 端末のコピー（[OutboxPhoto.local]）
final class OutboxLocalPhoto extends OutboxPhoto {
  const OutboxLocalPhoto(this.photoId) : super._();

  /// コピーのファイル名（拡張子を除く）。上げる先のファイル名にもなる
  final String photoId;

  /// photoId に使える文字（英数字・`-`・`_`。UUID v4 はこの形）。パスの区切りや `.` を含む値は使わない
  static final RegExp _photoIdPattern = RegExp(r'^[0-9A-Za-z_-]+$');

  /// コピーのファイルの拡張子
  static const String _extension = '.jpg';

  /// [photoId] がファイル名・上げる先に使える形か
  static bool isValidPhotoId(String photoId) =>
      _photoIdPattern.hasMatch(photoId);

  /// コピーのファイル名 [fileName]（`<photoId>.jpg`）から photoId を読む。形が違えば null
  static String? photoIdOfFileName(String fileName) {
    if (!fileName.endsWith(_extension)) return null;
    final photoId = fileName.substring(0, fileName.length - _extension.length);
    return isValidPhotoId(photoId) ? photoId : null;
  }

  /// コピーのファイル名（`<photoId>.jpg`）。写真のフォルダの中の名前で、上げる先のファイル名と同じ
  String get fileName => '$photoId$_extension';

  @override
  String uploadPathFor(String uid) => '$uid/$fileName';

  @override
  Map<String, Object?> toJson() => {'type': 'local', 'photo_id': photoId};

  @override
  bool operator ==(Object other) =>
      other is OutboxLocalPhoto && other.photoId == photoId;

  @override
  int get hashCode => Object.hash(OutboxLocalPhoto, photoId);

  @override
  String toString() => 'OutboxPhoto.local($photoId)';
}

/// シートから保存の service へ渡す写真。キューの provider が [OutboxPhoto] にする
/// （stored はそのまま、file は端末の写真のフォルダへコピーする）
sealed class OutboxPhotoInput {
  const OutboxPhotoInput._();

  /// もうストレージにある写真（[path] はバケット相対パス。元の記録の写真・推定に使った写真）
  const factory OutboxPhotoInput.stored(String path) = OutboxStoredPhotoInput;

  /// 端末のファイル（選んだ写真。送信待ちの写真のコピーをシートに出したものも）
  const factory OutboxPhotoInput.file(File file) = OutboxFilePhotoInput;
}

/// もうストレージにある写真（[OutboxPhotoInput.stored]）
final class OutboxStoredPhotoInput extends OutboxPhotoInput {
  const OutboxStoredPhotoInput(this.path) : super._();

  /// バケット相対パス
  final String path;

  @override
  bool operator ==(Object other) =>
      other is OutboxStoredPhotoInput && other.path == path;

  @override
  int get hashCode => Object.hash(OutboxStoredPhotoInput, path);

  @override
  String toString() => 'OutboxPhotoInput.stored($path)';
}

/// 端末のファイル（[OutboxPhotoInput.file]）。同じパスのファイルなら等しい
final class OutboxFilePhotoInput extends OutboxPhotoInput {
  const OutboxFilePhotoInput(this.file) : super._();

  final File file;

  @override
  bool operator ==(Object other) =>
      other is OutboxFilePhotoInput && other.file.path == file.path;

  @override
  int get hashCode => Object.hash(OutboxFilePhotoInput, file.path);

  @override
  String toString() => 'OutboxPhotoInput.file(${file.path})';
}

// ============================================
// 項目
// ============================================

/// copyWith で「渡さなかった（そのまま）」を、null（空にする）と分けるための印
class _Keep {
  const _Keep();
}

const Object _keep = _Keep();

/// キューの項目（記録 1 件への作成・編集・削除。同じ記録の項目はまとめて 1 つに重ねる。設計 §4.3）。不変。
///
/// 日時（[recordedAt]・[pressedAt]・[queuedAt]）は UTC にして持つ。[values]・[photos]・[deleteOnSuccess] は
/// 変更できない複製を持つ（[values] の入れ子の List・Map も）。
/// [values] に JSON にできない値（DateTime・NaN・文字列でないキーなど）を渡すと [ArgumentError]
class OutboxItem {
  OutboxItem({
    required this.id,
    required this.uid,
    required this.clientId,
    required this.kind,
    required this.operation,
    required this.recordId,
    Map<String, Object?> values = const {},
    DateTime? recordedAt,
    required DateTime pressedAt,
    List<OutboxPhoto>? photos,
    List<String> deleteOnSuccess = const [],
    this.state = OutboxState.pending,
    this.attempts = 0,
    this.lastReason,
    required DateTime queuedAt,
  })  : values = _frozenJsonObject(values),
        recordedAt = recordedAt?.toUtc(),
        pressedAt = pressedAt.toUtc(),
        photos = photos == null ? null : List.unmodifiable(photos),
        deleteOnSuccess = List.unmodifiable(deleteOnSuccess),
        queuedAt = queuedAt.toUtc() {
    if (attempts < 0) {
      throw ArgumentError.value(attempts, 'attempts', '0 以上にしてください');
    }
  }

  /// [toJson] の形から読む。読めない値（知らない operation・kind・state、必須の欄が無い・型が違う、
  /// JSON にできない値）は [FormatException]。
  ///
  /// 必須の欄: id・uid・client_id・kind・operation・record_id・values・pressed_at・state・queued_at。
  /// 無くてもよい欄: recorded_at・photos・last_reason（無ければ null）、attempts（無ければ 0）、
  /// delete_on_success（無ければ空）
  factory OutboxItem.fromJson(Object? json) {
    if (json is! Map) {
      throw const FormatException('項目が JSON のオブジェクトではありません');
    }
    try {
      return OutboxItem(
        id: _requiredString(json, 'id'),
        uid: _requiredString(json, 'uid'),
        clientId: _requiredString(json, 'client_id'),
        kind: _requiredEnum(json, 'kind', RecordKind.values),
        operation: _requiredEnum(json, 'operation', OutboxOperation.values),
        recordId: _requiredString(json, 'record_id'),
        values: _requiredObject(json, 'values'),
        recordedAt: _optionalDateTime(json, 'recorded_at'),
        pressedAt: _requiredDateTime(json, 'pressed_at'),
        photos: _optionalPhotos(json, 'photos'),
        deleteOnSuccess: _stringList(json, 'delete_on_success'),
        state: _requiredEnum(json, 'state', OutboxState.values),
        attempts: _attempts(json, 'attempts'),
        lastReason: _optionalString(json, 'last_reason'),
        queuedAt: _requiredDateTime(json, 'queued_at'),
      );
    } on ArgumentError catch (e) {
      throw FormatException('項目の値が読めません: ${e.message}');
    }
  }

  /// 項目の id（UUID v4）
  final String id;

  /// アカウント（auth のユーザーの id）。ログインしているアカウントの項目だけを送る
  final String uid;

  /// 記録の client_id（キューに入れたときの顧客）
  final String clientId;

  /// 記録の種類（体重・食事・運動）
  final RecordKind kind;

  final OutboxOperation operation;

  /// 記録の id（作成は端末で決めた id。編集・削除は対象の行の id）
  final String recordId;

  /// 送る列の値（列名 → 値。JSON にできる値だけ。変更できない）。
  ///
  /// - 作成: 行の列（`id`・`client_id`・`source`・`recorded_at`・`images` を除く）。体重 `weight`・`notes`、
  ///   食事 `meal_type`・`notes` と推定の列（`mealEstimationColumns` の結果。`ai_foods` は入れ子の List・Map）、
  ///   運動 `exercise_type`・`memo`・`duration`・`calories`
  /// - 編集: 変えた列（`recorded_at`・`images` を除く）
  /// - 削除: 空
  final Map<String, Object?> values;

  /// 記録の日時（UTC）。作成で null は「今」（1 回目は日時を送らない。2 回目からは [pressedAt]）、
  /// 編集で null は「変えない」
  final DateTime? recordedAt;

  /// 「記録する」を押した時刻（UTC）
  final DateTime pressedAt;

  /// 写真（食事だけ。変更できない）。作成で写真なしは null。編集で null は「写真を変えない」、
  /// 空は「写真をすべて外す」
  final List<OutboxPhoto>? photos;

  /// 届いたあとにストレージから消すパス（記録から外した写真。変更できない）
  final List<String> deleteOnSuccess;

  final OutboxState state;

  /// 送り始めた回数（送り始めるたびに 1 増やす）
  final int attempts;

  /// 最後の失敗の理由のコード（OutboxFailureReason）。無ければ null
  final String? lastReason;

  /// キューに入れた時刻（UTC）。まとめても変えない
  final DateTime queuedAt;

  /// 欄を替えた項目。[recordedAt]・[photos]・[lastReason] は、渡さなければそのまま、null を渡すと空にする
  /// （型はそれぞれ `DateTime?`・`List<OutboxPhoto>?`・`String?`。違う型は [TypeError]）
  OutboxItem copyWith({
    String? id,
    String? uid,
    String? clientId,
    RecordKind? kind,
    OutboxOperation? operation,
    String? recordId,
    Map<String, Object?>? values,
    Object? recordedAt = _keep,
    DateTime? pressedAt,
    Object? photos = _keep,
    List<String>? deleteOnSuccess,
    OutboxState? state,
    int? attempts,
    Object? lastReason = _keep,
    DateTime? queuedAt,
  }) =>
      OutboxItem(
        id: id ?? this.id,
        uid: uid ?? this.uid,
        clientId: clientId ?? this.clientId,
        kind: kind ?? this.kind,
        operation: operation ?? this.operation,
        recordId: recordId ?? this.recordId,
        values: values ?? this.values,
        recordedAt: identical(recordedAt, _keep)
            ? this.recordedAt
            : recordedAt as DateTime?,
        pressedAt: pressedAt ?? this.pressedAt,
        photos: identical(photos, _keep)
            ? this.photos
            : photos as List<OutboxPhoto>?,
        deleteOnSuccess: deleteOnSuccess ?? this.deleteOnSuccess,
        state: state ?? this.state,
        attempts: attempts ?? this.attempts,
        lastReason: identical(lastReason, _keep)
            ? this.lastReason
            : lastReason as String?,
        queuedAt: queuedAt ?? this.queuedAt,
      );

  /// ファイルに書く形（キーは snake_case。日時は UTC の ISO 8601、末尾 `Z`）
  Map<String, Object?> toJson() {
    final photos = this.photos;
    return {
      'id': id,
      'uid': uid,
      'client_id': clientId,
      'kind': kind.name,
      'operation': operation.name,
      'record_id': recordId,
      'values': values,
      'recorded_at': recordedAt?.toUtc().toIso8601String(),
      'pressed_at': pressedAt.toUtc().toIso8601String(),
      'photos': photos == null ? null : [for (final p in photos) p.toJson()],
      'delete_on_success': deleteOnSuccess,
      'state': state.name,
      'attempts': attempts,
      'last_reason': lastReason,
      'queued_at': queuedAt.toUtc().toIso8601String(),
    };
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is OutboxItem &&
          other.id == id &&
          other.uid == uid &&
          other.clientId == clientId &&
          other.kind == kind &&
          other.operation == operation &&
          other.recordId == recordId &&
          _jsonEquals(other.values, values) &&
          other.recordedAt == recordedAt &&
          other.pressedAt == pressedAt &&
          listEquals(other.photos, photos) &&
          listEquals(other.deleteOnSuccess, deleteOnSuccess) &&
          other.state == state &&
          other.attempts == attempts &&
          other.lastReason == lastReason &&
          other.queuedAt == queuedAt;

  @override
  int get hashCode {
    final photos = this.photos;
    return Object.hash(
      id,
      uid,
      clientId,
      kind,
      operation,
      recordId,
      _jsonHash(values),
      recordedAt,
      pressedAt,
      photos == null ? null : Object.hashAll(photos),
      Object.hashAll(deleteOnSuccess),
      state,
      attempts,
      lastReason,
      queuedAt,
    );
  }

  /// ログ向け（列の値は出さない）
  @override
  String toString() => 'OutboxItem($id, ${kind.name} ${operation.name} '
      '$recordId, ${state.name}, attempts: $attempts, '
      'lastReason: $lastReason)';
}

// ============================================
// JSON の値（values）
// ============================================

/// [values] を変更できない複製にする（入れ子の List・Map も）。JSON にできない値は [ArgumentError]
Map<String, Object?> _frozenJsonObject(Map<String, Object?> values) =>
    _frozenJsonValue(values, 'values') as Map<String, Object?>;

/// JSON の値 [value]（null・bool・有限の num・String・List・文字列のキーの Map）を、変更できない複製にする。
/// ほかの値は [ArgumentError]（[path] はエラーに出す場所）
Object? _frozenJsonValue(Object? value, String path) {
  if (value == null || value is bool || value is String) return value;
  if (value is num) {
    if (!value.isFinite) {
      throw ArgumentError.value(value, path, 'JSON にできない数です');
    }
    return value;
  }
  if (value is List) {
    return List<Object?>.unmodifiable([
      for (var i = 0; i < value.length; i++)
        _frozenJsonValue(value[i], '$path[$i]'),
    ]);
  }
  if (value is Map) {
    final copy = <String, Object?>{};
    for (final entry in value.entries) {
      final key = entry.key;
      if (key is! String) {
        throw ArgumentError.value(key, path, 'JSON のキーは文字列にしてください');
      }
      copy[key] = _frozenJsonValue(entry.value, '$path.$key');
    }
    return Map<String, Object?>.unmodifiable(copy);
  }
  throw ArgumentError.value(
    value,
    path,
    'JSON にできない値です（${value.runtimeType}）',
  );
}

/// JSON の値どうしの比較（List・Map は中身で比べる）
bool _jsonEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_jsonEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_jsonEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// [_jsonEquals] で等しい値は同じになる hashCode（Map はキーの並びによらない）
int _jsonHash(Object? value) {
  if (value is Map) {
    return Object.hashAllUnordered([
      for (final entry in value.entries)
        Object.hash(entry.key, _jsonHash(entry.value)),
    ]);
  }
  if (value is List) {
    return Object.hashAll([for (final item in value) _jsonHash(item)]);
  }
  return value.hashCode;
}

// ============================================
// fromJson の読み取り
// ============================================

String _requiredString(Map json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('$key がありません');
  }
  return value;
}

String? _optionalString(Map json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('$key が文字列ではありません');
  return value;
}

T _requiredEnum<T extends Enum>(Map json, String key, List<T> values) {
  final value = json[key];
  for (final candidate in values) {
    if (candidate.name == value) return candidate;
  }
  throw FormatException('$key が読めません: $value');
}

Map<String, Object?> _requiredObject(Map json, String key) {
  final value = json[key];
  if (value is! Map) throw FormatException('$key がありません');
  final object = <String, Object?>{};
  for (final entry in value.entries) {
    final entryKey = entry.key;
    if (entryKey is! String) {
      throw FormatException('$key のキーが文字列ではありません');
    }
    object[entryKey] = entry.value;
  }
  return object;
}

DateTime _requiredDateTime(Map json, String key) {
  final value = json[key];
  if (value is! String) throw FormatException('$key がありません');
  return DateTime.parse(value).toUtc();
}

DateTime? _optionalDateTime(Map json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) throw FormatException('$key が日時の文字列ではありません');
  return DateTime.parse(value).toUtc();
}

List<OutboxPhoto>? _optionalPhotos(Map json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! List) throw FormatException('$key が配列ではありません');
  return [for (final photo in value) OutboxPhoto.fromJson(photo)];
}

List<String> _stringList(Map json, String key) {
  final value = json[key];
  if (value == null) return const [];
  if (value is! List) throw FormatException('$key が配列ではありません');
  return [
    for (final path in value)
      if (path is String && path.isNotEmpty)
        path
      else
        throw FormatException('$key に文字列でない値があります'),
  ];
}

int _attempts(Map json, String key) {
  final value = json[key];
  if (value == null) return 0;
  if (value is! int || value < 0) {
    throw FormatException('$key が 0 以上の整数ではありません: $value');
  }
  return value;
}
