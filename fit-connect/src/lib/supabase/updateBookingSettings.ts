import { supabaseAdmin } from '@/lib/supabaseAdmin'
import { BOOKING_SETTINGS_COLUMNS } from '@/lib/schedule/bookingSettings'
import type { BookingSettings, UpdateBookingSettingsParams } from '@/types/trainer'

/**
 * トレーナーの予約の設定を更新し、更新後の 4 項目を返す。trainers の行が無ければ null。
 * params は normalizeBookingSettingsInput で検証済みであること（booking_window_weeks は含めない）。
 * authenticated には booking_* 列の UPDATE 権限が無いため、必ず service_role で書く。
 */
export async function updateBookingSettings(
  trainerId: string,
  params: Partial<UpdateBookingSettingsParams>
): Promise<BookingSettings | null> {
  const { data, error } = await supabaseAdmin
    .from('trainers')
    .update({ ...params, updated_at: new Date().toISOString() })
    .eq('id', trainerId)
    .select(BOOKING_SETTINGS_COLUMNS)
    .maybeSingle()

  if (error) throw error
  return (data as BookingSettings | null) ?? null
}
