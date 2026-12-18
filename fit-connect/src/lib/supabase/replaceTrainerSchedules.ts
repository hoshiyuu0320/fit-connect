import { supabaseAdmin } from '@/lib/supabaseAdmin'
import type { NormalizedScheduleRow } from '@/lib/schedule/intervals'
import type { TrainerSchedule } from '@/types/schedule'

/**
 * トレーナーの週間スケジュールを丸ごと置き換える（1曜日に複数区間可）。
 * rows は normalizeScheduleInput で検証・結合済みであること。
 *
 * 手順: 既存行 id を取得 → 新しい行を insert → 旧 id を delete。
 * insert を先に行うので、insert が失敗しても既存データはそのまま残る。
 *
 * 注意: トランザクションではない。insert 成功〜delete 完了までの間は新旧の行が
 * 併存し（区間が重複して見える）、delete が失敗した場合は新しく入れた行の削除を
 * ベストエフォートで試みてから throw する。
 */
export async function replaceTrainerSchedules(
  trainerId: string,
  rows: NormalizedScheduleRow[]
): Promise<TrainerSchedule[]> {
  const { data: existing, error: selectError } = await supabaseAdmin
    .from('trainer_schedules')
    .select('id')
    .eq('trainer_id', trainerId)
  if (selectError) throw selectError
  const oldIds = (existing ?? []).map((r: { id: string }) => r.id)

  let inserted: TrainerSchedule[] = []
  if (rows.length > 0) {
    const { data, error: insertError } = await supabaseAdmin
      .from('trainer_schedules')
      .insert(rows.map((r) => ({ ...r, trainer_id: trainerId })))
      .select()
    if (insertError) throw insertError
    inserted = (data ?? []) as TrainerSchedule[]
  }

  if (oldIds.length > 0) {
    const { error: deleteError } = await supabaseAdmin
      .from('trainer_schedules')
      .delete()
      .eq('trainer_id', trainerId)
      .in('id', oldIds)
    if (deleteError) {
      if (inserted.length > 0) {
        await supabaseAdmin
          .from('trainer_schedules')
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

  return [...inserted].sort(
    (a, b) =>
      a.day_of_week - b.day_of_week || a.start_time.localeCompare(b.start_time)
  )
}
