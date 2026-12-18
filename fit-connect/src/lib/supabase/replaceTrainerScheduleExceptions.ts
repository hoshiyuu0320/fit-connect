import { supabaseAdmin } from '@/lib/supabaseAdmin'
import type { ExceptionRowInput } from '@/lib/schedule/exceptions'
import type { TrainerScheduleException } from '@/types/schedule'

/** exception_date → start_time（null は最後）の昇順 */
export function sortExceptions<T extends { exception_date: string; start_time: string | null }>(
  rows: T[]
): T[] {
  return [...rows].sort(
    (a, b) =>
      a.exception_date.localeCompare(b.exception_date) ||
      (a.start_time ?? '99').localeCompare(b.start_time ?? '99')
  )
}

/**
 * トレーナーの、指定した日付（dates）の例外を丸ごと rows に置き換える。
 * rows の exception_date は dates に含まれていること（呼び出し側で組み立てる）。
 *
 * 手順は replaceTrainerSchedules と同じ: 既存行 id を取得 → 新しい行を insert → 旧 id を delete。
 * insert を先に行うので、insert が失敗しても既存データはそのまま残る。
 *
 * 注意: トランザクションではない。insert 成功〜delete 完了までの間は新旧の行が併存し、
 * delete が失敗した場合は新しく入れた行の削除をベストエフォートで試みてから throw する。
 */
export async function replaceTrainerScheduleExceptions(
  trainerId: string,
  dates: string[],
  rows: ExceptionRowInput[]
): Promise<TrainerScheduleException[]> {
  if (dates.length === 0) return []

  const { data: existing, error: selectError } = await supabaseAdmin
    .from('trainer_schedule_exceptions')
    .select('id')
    .eq('trainer_id', trainerId)
    .in('exception_date', dates)
  if (selectError) throw selectError
  const oldIds = (existing ?? []).map((r: { id: string }) => r.id)

  let inserted: TrainerScheduleException[] = []
  if (rows.length > 0) {
    const { data, error: insertError } = await supabaseAdmin
      .from('trainer_schedule_exceptions')
      .insert(rows.map((r) => ({ ...r, trainer_id: trainerId })))
      .select()
    if (insertError) throw insertError
    inserted = (data ?? []) as TrainerScheduleException[]
  }

  if (oldIds.length > 0) {
    const { error: deleteError } = await supabaseAdmin
      .from('trainer_schedule_exceptions')
      .delete()
      .eq('trainer_id', trainerId)
      .in('id', oldIds)
    if (deleteError) {
      if (inserted.length > 0) {
        await supabaseAdmin
          .from('trainer_schedule_exceptions')
          .delete()
          .eq('trainer_id', trainerId)
          .in(
            'id',
            inserted.map((r) => r.id)
          )
      }
      throw deleteError
    }
  }

  return sortExceptions(inserted)
}
