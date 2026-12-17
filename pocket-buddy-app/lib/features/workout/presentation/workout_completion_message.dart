/// ワークアウトの完了報告としてトレーナーへ送るメッセージ（本文とタグ）。
///
/// **この書式は Web 側との取り決めなので、変えてはいけない。**
/// Web の `pocket-buddy-studio/src/components/message/recordCardParser.ts` が、
/// 本文の `^本日のワークアウトプラン「([^」]+)」を達成しました！` と
/// `🔥\s*消費カロリー:\s*(\d+)\s*kcal` を解析して記録カードにする。
/// タグ `#運動:完了` は記録の判定（`messages.tags`）に使われる。
/// 絵文字・全角かっこ・改行の数まで含めて固定（`test/.../workout_completion_message_test.dart` が文字列で固定している）。
///
/// 逆向きの判定（届いたメッセージが完了報告か）は [isWorkoutCompletionMessage]。
library;

/// 送るメッセージ（本文とタグ）
class WorkoutCompletionMessage {
  const WorkoutCompletionMessage({required this.content, required this.tags});

  final String content;
  final List<String> tags;
}

/// 完了報告のタグ（毎回新しいリストを返す）
List<String> buildWorkoutCompletionTags() => ['#運動:完了'];

/// 完了報告の本文とタグを組み立てる。
///
/// - 先頭は常に「本日のワークアウトプラン「{プラン名}」を達成しました！」
/// - 消費カロリー（[calories] が null でない）か感想（[feedback] が空でない）があれば、先頭の後ろに空行を 1 つ入れる
/// - 消費カロリーがあれば「🔥 消費カロリー: {n}kcal」、感想があれば「💬 {感想}」を、この順に改行で続ける
WorkoutCompletionMessage buildWorkoutCompletionMessage({
  required String planTitle,
  String? feedback,
  int? calories,
}) {
  final hasCalories = calories != null;
  final hasFeedback = feedback != null && feedback.isNotEmpty;

  String messageContent = '本日のワークアウトプラン「$planTitle」を達成しました！';
  if (hasCalories || hasFeedback) messageContent += '\n';
  if (hasCalories) messageContent += '\n🔥 消費カロリー: ${calories}kcal';
  if (hasFeedback) messageContent += '\n💬 $feedback';

  return WorkoutCompletionMessage(
    content: messageContent,
    tags: buildWorkoutCompletionTags(),
  );
}

/// 完了報告のタグ（`#` の無い `運動:完了` も同じに扱う）
const String _completionTag = '#運動:完了';

/// 完了報告の本文の先頭。[buildWorkoutCompletionMessage] の書式で、
/// 2026-02 より前の形も先頭の `#運動:完了` を除けばこれで始まる
const String _completionBodyPrefix = '本日のワークアウトプラン';

/// タグ [tags] と本文 [content] のメッセージが、ワークアウトの完了報告か
/// （[buildWorkoutCompletionMessage] で組み立てて送ったものか）。
///
/// サーバー（`parse-message-tags`）は完了報告からも運動の記録（`exercise_records`、`source = message`）を作る。
/// 運動のタブは完了した割り当て（プランの完了）も並べるので、その記録を元のメッセージで見分けて
/// 二重に数えないために使う。
///
/// 次の両方を満たすとき完了報告とみなす。
/// 1. 完了のタグがある: [tags] に `#運動:完了`（`#` の無い `運動:完了` も同じ）があるか、本文の先頭が
///    `#運動:完了`（2026-02 より前のアプリは、本文の先頭に `#運動:完了 ` を付けて送っていた）
/// 2. 本文（先頭の `#運動:完了` を除いたもの）が「本日のワークアウトプラン」で始まる
///
/// タグだけでは決めない。メッセージ画面のタグの付け方（`parseMessageTags`）は、`#運動` を含む本文に
/// 「完了」があれば種類を問わず `#運動:完了` を付ける（例:「#運動:筋トレ スクワット完了」）ので、
/// 手で送った運動の記録まで完了報告に見えてしまう。
bool isWorkoutCompletionMessage({List<String>? tags, String? content}) {
  var body = (content ?? '').trimLeft();
  var tagged = tags?.any(_isCompletionTag) ?? false;
  if (body.startsWith(_completionTag)) {
    tagged = true;
    body = body.substring(_completionTag.length).trimLeft();
  }
  return tagged && body.startsWith(_completionBodyPrefix);
}

/// `#運動:完了` / `運動:完了`（前後の空白は見ない）
bool _isCompletionTag(String tag) {
  final trimmed = tag.trim();
  return trimmed == _completionTag || trimmed == _completionTag.substring(1);
}
