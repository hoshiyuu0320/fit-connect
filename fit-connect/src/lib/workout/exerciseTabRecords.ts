/**
 * 顧客詳細の運動タブに並べる運動の記録を選ぶ（純関数）。
 * ワークアウトの完了が、割り当て（プランの完了）と運動の記録の2件に数えられないようにする。
 */

import { format } from 'date-fns'
import { isWorkoutCompletionMessage } from '@/lib/workout/workoutCompletionMessage'

/** 運動の記録の元のメッセージ（`exercise_records.message_id` の先の `messages` のタグと本文） */
type SourceMessageLike = { tags?: readonly string[] | null; content?: string | null }

/** 運動の記録が、ワークアウトの完了報告（メッセージ）から作られたものか。元のメッセージが無い（手で付けた・読めない）記録は false */
export function isFromWorkoutCompletion(record: { source_message?: SourceMessageLike | null }): boolean {
  const message = record.source_message
  return message != null && isWorkoutCompletionMessage(message)
}

/**
 * 運動タブに並べる運動の記録（完了報告から作られた記録のうち、同じ日のプランがタブに読み込まれているものを除く）。
 *
 * 二重になる仕組み: 顧客がアプリでプランを完了すると、書き込みが2つ起きる。
 *   1. アプリが割り当て（`workout_assignments`）を `status = 'completed'`・`finished_at = 今` にし、
 *      トレーナーへ完了報告のメッセージ（タグ `#運動:完了`）を送る
 *   2. Edge Function `parse-message-tags` が、その完了報告から運動の記録（種類 other、`source = 'message'`、
 *      `message_id` = 元のメッセージ、`recorded_at` = メッセージの送信日時。本文の消費カロリーも拾う）を作る
 * 運動タブは割り当てと運動の記録の両方を並べて合計するので、同じ1回が2件になり、回数と消費カロリーが二重になる。
 * 完了報告から作られた記録は、元のメッセージを `isWorkoutCompletionMessage`（Mobile と同じ決まり）で見分ける。
 *
 * Mobile は完了報告の記録を常に除くが、Web はプランがタブに読み込まれている日だけ除く。
 * Web の運動タブは割り当てを直近30日（`getClientAssignments`）しか読まないのに、運動の記録は日付によらず最新100件を読むので、
 * 常に除くと、それより前の月ではプランの完了がタブから消える（記録がその完了の唯一の跡になっている）。
 * プランを消したとき（割り当ては CASCADE で消える）も同じ。そういう日は記録を残し、完了が1件として見えるようにする。
 *
 * 「プランの日」は、割り当てごとの `assigned_date` と、`finished_at` があればその日。
 * `finished_at` の日も見るのは、期限を過ぎた割り当てを後の日に完了した場合（完了報告と記録は完了した日、
 * 割り当ては元の日）にも除くため。
 * 割り当ての状態（status）は見ない。完了報告はプランを完了したときにしか送られず、そのあとトレーナーがセッションで
 * 状態を変えても同じプランだから（記録がまた出てくると二重に見える）。
 *
 * 記録の日・`finished_at` の日は、ローカル時刻の 'yyyy-MM-dd'（運動タブの日ごとのまとめ方と同じ）。
 * 並び順を保った新しい配列を返す。入力の配列も要素も書き換えない。
 */
export function excludeWorkoutCompletionDuplicates<
  R extends { recorded_at: string; source_message?: SourceMessageLike | null },
>(records: readonly R[], assignments: readonly { assigned_date: string; finished_at?: string | null }[]): R[] {
  const planDays = new Set<string>()
  for (const assignment of assignments) {
    planDays.add(assignment.assigned_date)
    const finishedDay = assignment.finished_at ? localDay(assignment.finished_at) : null
    if (finishedDay) planDays.add(finishedDay)
  }

  return records.filter((record) => {
    if (!isFromWorkoutCompletion(record)) return true
    const day = localDay(record.recorded_at)
    return day === null || !planDays.has(day)
  })
}

/** 日時の文字列のローカル時刻の日（'yyyy-MM-dd'）。日時として読めなければ null（format は不正な日時で例外を出す） */
function localDay(value: string): string | null {
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? null : format(date, 'yyyy-MM-dd')
}
