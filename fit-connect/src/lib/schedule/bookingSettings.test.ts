import { describe, expect, it } from 'vitest'
import {
  BOOKING_BUFFER_MINUTES_OPTIONS,
  BOOKING_CANCEL_DEADLINE_HOURS_OPTIONS,
  BOOKING_SESSION_MINUTES_OPTIONS,
  DEFAULT_BOOKING_SETTINGS,
  normalizeBookingSettingsInput,
} from './bookingSettings'

describe('booking settings options', () => {
  it('DB の CHECK と同じ選択肢・既定値', () => {
    expect(BOOKING_SESSION_MINUTES_OPTIONS).toEqual([30, 45, 60, 90, 120])
    expect(BOOKING_BUFFER_MINUTES_OPTIONS).toEqual([0, 5, 10, 15, 30])
    expect(BOOKING_CANCEL_DEADLINE_HOURS_OPTIONS).toEqual([12, 24, 48, 72])
    expect(DEFAULT_BOOKING_SETTINGS).toEqual({
      booking_session_minutes: 60,
      booking_buffer_minutes: 0,
      booking_cancel_deadline_hours: 24,
      booking_window_weeks: 4,
    })
  })
})

describe('normalizeBookingSettingsInput', () => {
  it('3 項目を通し、booking_window_weeks とその他のキーは捨てる', () => {
    expect(
      normalizeBookingSettingsInput({
        booking_session_minutes: 45,
        booking_buffer_minutes: 0,
        booking_cancel_deadline_hours: 72,
        booking_window_weeks: 8,
        trainer_id: 'other',
      })
    ).toEqual({
      ok: true,
      value: { booking_session_minutes: 45, booking_buffer_minutes: 0, booking_cancel_deadline_hours: 72 },
    })
  })

  it('部分更新を許す', () => {
    expect(normalizeBookingSettingsInput({ booking_buffer_minutes: 30 })).toEqual({
      ok: true,
      value: { booking_buffer_minutes: 30 },
    })
  })

  it.each([
    [null],
    [[]],
    ['x'],
    [{}],
    [{ booking_window_weeks: 4 }],
    [{ booking_session_minutes: 61 }],
    [{ booking_session_minutes: '60' }],
    [{ booking_session_minutes: null }],
    [{ booking_buffer_minutes: 7.5 }],
    [{ booking_cancel_deadline_hours: 0 }],
    [{ booking_session_minutes: 60, booking_cancel_deadline_hours: 96 }],
  ])('不正な入力は ok: false（%j）', (body) => {
    expect(normalizeBookingSettingsInput(body).ok).toBe(false)
  })
})
