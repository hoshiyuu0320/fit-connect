import { NextRequest, NextResponse } from 'next/server'
import { requireTrainer, notFoundResponse } from '@/lib/api/guards'
import { normalizeBookingSettingsInput } from '@/lib/schedule/bookingSettings'
import { getBookingSettings } from '@/lib/supabase/getBookingSettings'
import { updateBookingSettings } from '@/lib/supabase/updateBookingSettings'

/** 予約の設定を取得する → { data: BookingSettings } */
export async function GET() {
  const auth = await requireTrainer()
  if (auth.response) return auth.response

  try {
    const data = await getBookingSettings(auth.user.id)
    if (!data) return notFoundResponse()
    return NextResponse.json({ data })
  } catch {
    return NextResponse.json(
      { error: 'Failed to fetch booking settings' },
      { status: 500 }
    )
  }
}

/**
 * 予約の設定を更新する（部分更新可）。
 * body: { booking_session_minutes?, booking_buffer_minutes?, booking_cancel_deadline_hours? }
 * booking_window_weeks は #148 では変更不可のため無視する。
 * → { status: 'ok', data: BookingSettings }
 */
export async function PUT(request: NextRequest) {
  const auth = await requireTrainer()
  if (auth.response) return auth.response

  let body: unknown
  try {
    body = await request.json()
  } catch {
    return NextResponse.json({ error: 'Invalid JSON' }, { status: 400 })
  }

  const normalized = normalizeBookingSettingsInput(body)
  if (!normalized.ok) {
    return NextResponse.json({ error: normalized.error }, { status: 400 })
  }

  try {
    const data = await updateBookingSettings(auth.user.id, normalized.value)
    if (!data) return notFoundResponse()
    return NextResponse.json({ status: 'ok', data })
  } catch {
    return NextResponse.json(
      { error: 'Failed to update booking settings' },
      { status: 500 }
    )
  }
}
