import { NextRequest, NextResponse } from 'next/server'
import { supabaseAdmin } from '@/lib/supabaseAdmin'
import { replaceTrainerSchedules } from '@/lib/supabase/replaceTrainerSchedules'
import { normalizeScheduleInput } from '@/lib/schedule/intervals'
import { requireTrainer } from '@/lib/api/guards'

export async function GET() {
  const auth = await requireTrainer()
  if (auth.response) return auth.response
  const trainerId = auth.user.id

  try {
    const { data, error } = await supabaseAdmin
      .from('trainer_schedules')
      .select('*')
      .eq('trainer_id', trainerId)
      .order('day_of_week', { ascending: true })
      .order('start_time', { ascending: true })

    if (error) throw error
    return NextResponse.json({ data: data ?? [] })
  } catch {
    return NextResponse.json(
      { error: 'Failed to fetch schedules' },
      { status: 500 }
    )
  }
}

/**
 * 週間スケジュールを丸ごと置き換える。
 * body: { schedules: Array<{ day_of_week, start_time, end_time, is_available }> }
 * 1曜日に複数区間可。is_available=false の項目は無視（休業日 = 行なし）。
 */
export async function PUT(request: NextRequest) {
  const auth = await requireTrainer()
  if (auth.response) return auth.response
  const trainerId = auth.user.id

  let body: unknown
  try {
    body = await request.json()
  } catch {
    return NextResponse.json({ error: 'Invalid JSON' }, { status: 400 })
  }

  const schedules =
    typeof body === 'object' && body !== null
      ? (body as { schedules?: unknown }).schedules
      : undefined
  if (!Array.isArray(schedules)) {
    return NextResponse.json(
      { error: 'schedules is required' },
      { status: 400 }
    )
  }

  const normalized = normalizeScheduleInput(schedules)
  if (!normalized.ok) {
    return NextResponse.json({ error: normalized.error }, { status: 400 })
  }

  try {
    const data = await replaceTrainerSchedules(trainerId, normalized.rows)
    return NextResponse.json({ status: 'ok', data })
  } catch {
    return NextResponse.json(
      { error: 'Failed to update schedules' },
      { status: 500 }
    )
  }
}
