import { supabaseAdmin } from '@/lib/supabaseAdmin'
import { BOOKING_SETTINGS_COLUMNS } from '@/lib/schedule/bookingSettings'
import type { BookingSettings } from '@/types/trainer'

/**
 * トレーナーの予約の設定を取得する。trainers の行が無ければ null。
 * API Route（service_role）から呼ぶ前提。trainerId は requireTrainer() で得た値を渡すこと。
 */
export async function getBookingSettings(trainerId: string): Promise<BookingSettings | null> {
  const { data, error } = await supabaseAdmin
    .from('trainers')
    .select(BOOKING_SETTINGS_COLUMNS)
    .eq('id', trainerId)
    .maybeSingle()

  if (error) throw error
  return (data as BookingSettings | null) ?? null
}
