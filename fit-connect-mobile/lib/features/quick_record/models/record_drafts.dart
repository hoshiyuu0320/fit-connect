import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_kind.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_type.dart';

// ============================================
// 記録の下書き（記録タブの記録のシートと、チャットの記録フォームで共通。フェーズ10.2 設計 §5）
//
// 入力は構造化した値（下書き）にし、メッセージで送るときのタグの文字列は下の関数で作る
// （直接書く記録の値と、送る文字列が食い違わないように）。
// タグの形は parse-message-tags（supabase/functions）が読む形:
// - 体重 `#体重 65.2kg ひとこと` … 本文の最初の数値が体重（20〜300）
// - 食事 `#食事:朝食 内容` … 区分は「朝・昼・夕・晩」で決まり、ほかは間食
// - 運動 `#運動:筋トレ 内容 30分 200kcal` … 筋トレ → strength_training・有酸素 → cardio。
//   時間は「分」、消費カロリーは「kcal」の前の数値
// ============================================

/// 記録の種類
enum RecordKind { weight, meal, exercise }

/// 文字の入力を下書きの値にする（前後の空白を除き、空なら null）
String? _textOrNull(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// 体重の下書き
class WeightDraft {
  WeightDraft({required this.weightKg, String? note})
      : note = _textOrNull(note);

  /// 体重（kg）。入力は [parseWeightKg] で読む（20〜300、小数1桁まで）
  final double weightKg;

  /// ひとこと（前後の空白を除いたもの。空なら null）
  final String? note;

  @override
  bool operator ==(Object other) =>
      other is WeightDraft && other.weightKg == weightKg && other.note == note;

  @override
  int get hashCode => Object.hash(weightKg, note);

  @override
  String toString() => 'WeightDraft(weightKg: $weightKg, note: $note)';
}

/// 食事の下書き
class MealDraft {
  MealDraft({required this.mealType, String? content})
      : content = _textOrNull(content);

  /// 区分（meal_records.meal_type。breakfast・lunch・dinner・snack）
  final String mealType;

  /// 内容（前後の空白を除いたもの。空なら null）
  final String? content;

  @override
  bool operator ==(Object other) =>
      other is MealDraft &&
      other.mealType == mealType &&
      other.content == content;

  @override
  int get hashCode => Object.hash(mealType, content);

  @override
  String toString() => 'MealDraft(mealType: $mealType, content: $content)';
}

/// 運動の下書き
class ExerciseDraft {
  ExerciseDraft({
    required this.exerciseType,
    String? content,
    this.minutes,
    this.kcal,
  }) : content = _textOrNull(content);

  /// 種類（exercise_records.exercise_type。作るときは [exerciseFormTypes] の strength_training・cardio）
  final String exerciseType;

  /// 内容（前後の空白を除いたもの。空なら null）
  final String? content;

  /// 時間（分）。入力は [parsePositiveInt] で読む。無ければ null
  final int? minutes;

  /// 消費カロリー（kcal）。入力は [parsePositiveInt] で読む。無ければ null
  final int? kcal;

  @override
  bool operator ==(Object other) =>
      other is ExerciseDraft &&
      other.exerciseType == exerciseType &&
      other.content == content &&
      other.minutes == minutes &&
      other.kcal == kcal;

  @override
  int get hashCode => Object.hash(exerciseType, content, minutes, kcal);

  @override
  String toString() => 'ExerciseDraft(exerciseType: $exerciseType, '
      'content: $content, minutes: $minutes, kcal: $kcal)';
}

// ============================================
// 入力の読み取り
// ============================================

/// 体重の入力の形（半角の数字。小数は1桁まで）
final RegExp _weightPattern = RegExp(r'^[0-9]+(\.[0-9])?$');

/// 体重の下限・上限（kg。parse-message-tags の体重の検証と同じ）
const double _minWeightKg = 20;
const double _maxWeightKg = 300;

/// 体重の入力 [text] を kg の値にする（前後の空白は除く）。
///
/// 半角の数字で、小数は1桁まで、20〜300 のときだけ値を返す。ほかは null
/// （`65.25`・`65.`・`.5`・空・全角の数字・範囲の外）
double? parseWeightKg(String text) {
  final trimmed = text.trim();
  if (!_weightPattern.hasMatch(trimmed)) return null;
  final value = double.tryParse(trimmed);
  if (value == null || value < _minWeightKg || value > _maxWeightKg) {
    return null;
  }
  return value;
}

/// 整数の入力の形（半角の数字だけ）
final RegExp _positiveIntPattern = RegExp(r'^[0-9]+$');

/// 読める整数の上限（PostgreSQL の integer の上限。exercise_records.duration の列の型）。
/// これより大きい値は、書いても DB が受け付けないので読まない
const int _maxPositiveInt = 2147483647;

/// 1 以上の整数の入力 [text]（運動の時間の分・消費カロリーの kcal）を値にする（前後の空白は除く）。
///
/// 半角の数字だけで、1 以上のときだけ値を返す。ほかは null（`0`・`1.5`・`-1`・空・全角の数字・
/// DB の integer に入らない大きさ）。先頭の 0 は読む（`030` → 30）
int? parsePositiveInt(String text) {
  final trimmed = text.trim();
  if (!_positiveIntPattern.hasMatch(trimmed)) return null;
  final value = int.tryParse(trimmed);
  if (value == null || value < 1 || value > _maxPositiveInt) return null;
  return value;
}

/// 食事の区分の既定（チャットの記録フォームと記録のシートで同じ）。端末の時刻 [localTime] の「時」で決める:
/// 5〜9時 → breakfast、10〜14時 → lunch、15〜19時 → dinner、ほか → snack
String defaultMealTypeAt(DateTime localTime) {
  final hour = localTime.toLocal().hour;
  if (hour >= 5 && hour < 10) return 'breakfast';
  if (hour >= 10 && hour < 15) return 'lunch';
  if (hour >= 15 && hour < 20) return 'dinner';
  return 'snack';
}

// ============================================
// タグの文字列（チャットの記録フォームの「入力欄に入れる」と同じ形）
// ============================================

/// 体重のタグの数値。整数なら `65`、小数なら1桁の `65.2`（小数1桁に丸めてから決める）
String _weightNumber(double weightKg) {
  final tenths = (weightKg * 10).round();
  final decimal = tenths % 10;
  return decimal == 0 ? '${tenths ~/ 10}' : '${tenths ~/ 10}.$decimal';
}

/// 体重のタグの文字列。`#体重 65.2kg`、ひとことがあれば `#体重 65.2kg 朝イチ`
String weightTagText(WeightDraft draft) {
  final base = '#体重 ${_weightNumber(draft.weightKg)}kg';
  final note = draft.note;
  return note == null ? base : '$base $note';
}

/// 食事のタグの文字列。`#食事:朝食`、内容があれば `#食事:朝食 鮭とごはん`。
/// 区分の名前は [mealTypeLabel]（朝食・昼食・夕食・間食）
String mealTagText(MealDraft draft) {
  final base = '#食事:${mealTypeLabel(draft.mealType)}';
  final content = draft.content;
  return content == null ? base : '$base $content';
}

/// 運動のタグの文字列。`#運動:筋トレ`、`#運動:筋トレ スクワット 30分 200kcal`
/// （内容・分・kcal は値があるものだけ、この順）。種類の名前は [exerciseFormLabel]（筋トレ・有酸素）
String exerciseTagText(ExerciseDraft draft) {
  final content = draft.content;
  final minutes = draft.minutes;
  final kcal = draft.kcal;
  return [
    '#運動:${exerciseFormLabel(draft.exerciseType)}',
    if (content != null) content,
    if (minutes != null) '$minutes分',
    if (kcal != null) '${kcal}kcal',
  ].join(' ');
}

// ============================================
// メッセージのタグ（記録のシートの「トレーナーにも送る」で messages.tags に入れる値）
//
// parse-message-tags（parseTagFromTags）は tags の 1 つ目を `^#(食事|運動|体重)(?::(.+))?$` で読み、
// 「:」のあと（詳細）で区分・種類を決める（食事は「朝」→ breakfast・「昼」→ lunch・「夕」か「晩」→ dinner・
// ほか → snack。運動は「筋トレ」→ strength_training・「有酸素」→ cardio など）。
// チャットの parseMessageTags は本文のどこかの「朝食」などで区分を決めるので、本文が
// `#食事:夕食 朝食の残り` だと朝食のタグになる。記録のシートは本文から推し量らず、下書きからタグを作る
// （本文は上のタグの文字列。サーバーは本文から tags[0] の文字列を除いた残りを、メモと値に読む）
// ============================================

/// 体重の記録のタグ（`['#体重']`）
List<String> weightMessageTags(WeightDraft draft) => ['#体重'];

/// 食事の記録のタグ（`['#食事:朝食']` など。区分の名前は [mealTypeLabel]。本文の内容は見ない）
List<String> mealMessageTags(MealDraft draft) =>
    ['#食事:${mealTypeLabel(draft.mealType)}'];

/// 運動の記録のタグ（`['#運動:筋トレ']` など。種類の名前は [exerciseFormLabel]。本文の内容は見ない）
List<String> exerciseMessageTags(ExerciseDraft draft) =>
    ['#運動:${exerciseFormLabel(draft.exerciseType)}'];
