/**
 * トレーナーの予約の設定（trainers の booking_* 列）の選択肢と入力検証（純関数）。
 * 選択肢は DB の CHECK（20261218000300_trainers_booking_settings.sql）と同じにすること。
 */

import type { BookingSettings, UpdateBookingSettingsParams } from '@/types/trainer'

export const BOOKING_SESSION_MINUTES_OPTIONS = [30, 45, 60, 90, 120] as const
export const BOOKING_BUFFER_MINUTES_OPTIONS = [0, 5, 10, 15, 30] as const
export const BOOKING_CANCEL_DEADLINE_HOURS_OPTIONS = [12, 24, 48, 72] as const
/** booking_window_weeks の範囲（DB の CHECK）。#148 では表示のみ */
export const BOOKING_WINDOW_WEEKS_MIN = 1
export const BOOKING_WINDOW_WEEKS_MAX = 12

/** DB の既定値と同じ */
export const DEFAULT_BOOKING_SETTINGS: BookingSettings = {
  booking_session_minutes: 60,
  booking_buffer_minutes: 0,
  booking_cancel_deadline_hours: 24,
  booking_window_weeks: 4,
}

export const BOOKING_SETTINGS_COLUMNS =
  'booking_session_minutes, booking_buffer_minutes, booking_cancel_deadline_hours, booking_window_weeks'

const EDITABLE_FIELDS: Array<{
  key: keyof UpdateBookingSettingsParams
  options: ReadonlyArray<number>
}> = [
  { key: 'booking_session_minutes', options: BOOKING_SESSION_MINUTES_OPTIONS },
  { key: 'booking_buffer_minutes', options: BOOKING_BUFFER_MINUTES_OPTIONS },
  { key: 'booking_cancel_deadline_hours', options: BOOKING_CANCEL_DEADLINE_HOURS_OPTIONS },
]

export type NormalizeBookingSettingsResult =
  | { ok: true; value: Partial<UpdateBookingSettingsParams> }
  | { ok: false; error: string }

/**
 * PUT /api/trainers/booking-settings の body を検証する。
 * - booking_session_minutes / booking_buffer_minutes / booking_cancel_deadline_hours のうち
 *   1 つ以上（部分更新可）。値は選択肢のいずれか
 * - booking_window_weeks・その他のキーは無視する（#148 では予約可能期間は変更不可）
 */
export function normalizeBookingSettingsInput(body: unknown): NormalizeBookingSettingsResult {
  if (typeof body !== 'object' || body === null || Array.isArray(body)) {
    return { ok: false, error: 'リクエストボディはオブジェクトで指定してください' }
  }
  const record = body as Record<string, unknown>
  const value: Partial<UpdateBookingSettingsParams> = {}
  for (const { key, options } of EDITABLE_FIELDS) {
    const v = record[key]
    if (v === undefined) continue
    if (typeof v !== 'number' || !options.includes(v)) {
      return { ok: false, error: `${key} は ${options.join(' / ')} のいずれかで指定してください` }
    }
    value[key] = v
  }
  if (Object.keys(value).length === 0) {
    return {
      ok: false,
      error:
        'booking_session_minutes / booking_buffer_minutes / booking_cancel_deadline_hours のいずれかを指定してください',
    }
  }
  return { ok: true, value }
}
