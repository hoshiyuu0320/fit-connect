import { supabaseAdmin } from '@/lib/supabaseAdmin'
import type { TrainerScheduleException } from '@/types/schedule'

/**
 * トレーナーの日付単位の例外を from〜to（両端含む・"YYYY-MM-DD"）で取得する。
 * 並びは exception_date → start_time の昇順（終日の行 = start_time null は各日の最後）。
 * API Route（service_role）から呼ぶ前提。trainerId は requireTrainer() で得た値を渡すこと。
 */
export async function getTrainerScheduleExceptions(
  trainerId: string,
  from: string,
  to: string
): Promise<TrainerScheduleException[]> {
  const { data, error } = await supabaseAdmin
    .from('trainer_schedule_exceptions')
    .select('*')
    .eq('trainer_id', trainerId)
    .gte('exception_date', from)
    .lte('exception_date', to)
    .order('exception_date', { ascending: true })
    .order('start_time', { ascending: true })

  if (error) throw error
  return (data ?? []) as TrainerScheduleException[]
}
