import { supabaseAdmin } from '@/lib/supabaseAdmin'

/**
 * トレーナーの、指定した日付（"YYYY-MM-DD"）の例外をすべて削除する（kind を問わない）。
 * API Route（service_role）から呼ぶ前提。trainerId は requireTrainer() で得た値を渡すこと。
 */
export async function deleteTrainerScheduleExceptions(
  trainerId: string,
  dates: string[]
): Promise<void> {
  if (dates.length === 0) return
  const { error } = await supabaseAdmin
    .from('trainer_schedule_exceptions')
    .delete()
    .eq('trainer_id', trainerId)
    .in('exception_date', dates)
  if (error) throw error
}
