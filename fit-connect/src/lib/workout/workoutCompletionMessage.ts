/**
 * ワークアウトの完了報告（顧客がアプリでプランを完了したときにトレーナーへ届くメッセージ）の見分け方（純関数）。
 *
 * 顧客がアプリでプランを完了すると、アプリが割り当てを完了にして完了報告を送り、Edge Function
 * `parse-message-tags` がその完了報告からも運動の記録（`exercise_records`、`source = 'message'`）を作る。
 * 顧客詳細の運動タブは割り当て（プランの完了）と運動の記録の両方を並べるので、同じ1回を二重に数えないよう、
 * 記録の元のメッセージが完了報告かをここで見分ける（運動タブでの使い方は `exerciseTabRecords.ts`）。
 *
 * **Mobile の同名の関数（`fit-connect-mobile/lib/features/workout/presentation/workout_completion_message.dart` の
 * `isWorkoutCompletionMessage`）と同じ決まり。片方を変えるならもう片方も変えること。**
 *
 * アプリが送る完了報告（Mobile の `buildWorkoutCompletionMessage`）は、タグが `['#運動:完了']` で、本文は次の形:
 *
 *   本日のワークアウトプラン「{プラン名}」を達成しました！
 *
 *   🔥 消費カロリー: {n}kcal
 *   💬 {感想}
 *
 * 1行目のあとは任意。消費カロリーか感想があれば空行を1つ挟み、消費カロリーがあれば「🔥 消費カロリー: {n}kcal」、
 * 感想があれば「💬 {感想}」をこの順に続ける。2026-02 より前のアプリは、本文の先頭に `#運動:完了 ` を付けて送っていた。
 * Web の `src/components/message/recordCardParser.ts` も、同じ書式を解析して記録カードにしている。
 */

/** 完了報告のタグ（`#` の無い `運動:完了` も同じに扱う） */
const COMPLETION_TAG = '#運動:完了'

/** 完了報告の本文の先頭。アプリの書式で、2026-02 より前の形も先頭の `#運動:完了` を除けばこれで始まる */
const COMPLETION_BODY_PREFIX = '本日のワークアウトプラン'

/**
 * タグ（`messages.tags`）と本文（`messages.content`）のメッセージが、ワークアウトの完了報告か。
 *
 * 次の両方を満たすとき完了報告とみなす。
 *   1. 完了のタグがある: タグに `#運動:完了`（`#` の無い `運動:完了`・前後に空白があるものも同じ）があるか、
 *      本文の先頭が `#運動:完了`（2026-02 より前のアプリは、本文の先頭に `#運動:完了 ` を付けて送っていた）
 *   2. 本文（先頭の `#運動:完了` を除いたもの）が「本日のワークアウトプラン」で始まる
 *
 * タグだけでは決めない。アプリのメッセージ画面のタグの付け方（Mobile の `parseMessageTags`）は、`#運動` を含む本文に
 * 「完了」があれば種類を問わず `#運動:完了` を付ける（例:「#運動:筋トレ スクワット完了」）ので、
 * 手で送った運動の記録まで完了報告に見えてしまう。
 */
export function isWorkoutCompletionMessage(
  message: { tags?: readonly string[] | null; content?: string | null } = {},
): boolean {
  let body = (message.content ?? '').trimStart()
  let tagged = message.tags?.some(isCompletionTag) ?? false
  if (body.startsWith(COMPLETION_TAG)) {
    tagged = true
    body = body.slice(COMPLETION_TAG.length).trimStart()
  }
  return tagged && body.startsWith(COMPLETION_BODY_PREFIX)
}

/**
 * `#運動:完了` / `運動:完了`（前後の空白は見ない）。
 * 文字列でない要素（DB の text[] は NULL の要素を持てる）は完了のタグではないとし、例外を出さない
 */
function isCompletionTag(tag: unknown): boolean {
  if (typeof tag !== 'string') return false
  const trimmed = tag.trim()
  return trimmed === COMPLETION_TAG || trimmed === COMPLETION_TAG.slice(1)
}
