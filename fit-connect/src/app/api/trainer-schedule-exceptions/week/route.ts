import { NextRequest, NextResponse } from 'next/server'
import { supabaseAdmin } from '@/lib/supabaseAdmin'
import { requireTrainer } from '@/lib/api/guards'
import { rowsToSlots } from '@/lib/schedule/grid'
import { weekDates } from '@/lib/schedule/exceptions'
import {
  buildPatternRows,
  buildWeekExceptionRows,
  normalizeWeekInput,
  validateWeekStart,
} from '@/lib/schedule/weekOverride'
import { replaceTrainerSchedules } from '@/lib/supabase/replaceTrainerSchedules'
import { replaceTrainerScheduleExceptions } from '@/lib/supabase/replaceTrainerScheduleExceptions'
import { deleteTrainerScheduleExceptions } from '@/lib/supabase/deleteTrainerScheduleExceptions'
import type { TrainerSchedule } from '@/types/schedule'

/**
 * 1週間分の稼働を保存する。
 * body: {
 *   week_start: 'YYYY-MM-DD'（月曜）,
 *   days: Array<{ date: 'YYYY-MM-DD', intervals: Array<{ start_time, end_time }> }>（その週の 7 日ちょうど）,
 *   apply_to_pattern: boolean
 * }
 * - apply_to_pattern=false: 基本パターンとの差分を、その 7 日の例外（off / custom）として保存する
 *   （7 日分の既存の例外は kind を問わず置き換える）
 * - apply_to_pattern=true: 基本パターン（全 7 曜日）を週の内容で置き換え、その 7 日の例外を削除する
 * → { status: 'ok', data: { schedules: TrainerSchedule[], exceptions: TrainerScheduleException[]（その週） } }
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

  const normalized = normalizeWeekInput(body)
  if (!normalized.ok) {
    return NextResponse.json({ error: normalized.error }, { status: 400 })
  }
  const { days, applyToPattern } = normalized.value
  const dates = days.map((d) => d.date)

  if (applyToPattern) {
    let schedules: TrainerSchedule[]
    try {
      schedules = await replaceTrainerSchedules(trainerId, buildPatternRows(days))
    } catch {
      return NextResponse.json(
        { error: 'Failed to update schedules' },
        { status: 500 }
      )
    }
    try {
      await deleteTrainerScheduleExceptions(trainerId, dates)
    } catch {
      // 基本パターンは更新済み。週の例外が残っているので、やり直し（同じ PUT）で揃う
      return NextResponse.json(
        { error: '基本パターンは更新しましたが、この週の例外を削除できませんでした' },
        { status: 500 }
      )
    }
    return NextResponse.json({ status: 'ok', data: { schedules, exceptions: [] } })
  }

  try {
    const { data: patternRows, error } = await supabaseAdmin
      .from('trainer_schedules')
      .select('*')
      .eq('trainer_id', trainerId)
      .order('day_of_week', { ascending: true })
      .order('start_time', { ascending: true })
    if (error) throw error
    const schedules = (patternRows ?? []) as TrainerSchedule[]

    const rows = buildWeekExceptionRows(rowsToSlots(schedules), days)
    const exceptions = await replaceTrainerScheduleExceptions(trainerId, dates, rows)
    return NextResponse.json({ status: 'ok', data: { schedules, exceptions } })
  } catch {
    return NextResponse.json(
      { error: 'Failed to update schedule exceptions' },
      { status: 500 }
    )
  }
}

/**
 * その週の例外をすべて削除し、基本パターンに戻す。
 * query: week_start=YYYY-MM-DD（月曜）→ { status: 'ok' }
 */
export async function DELETE(request: NextRequest) {
  const auth = await requireTrainer()
  if (auth.response) return auth.response
  const trainerId = auth.user.id

  const weekStart = request.nextUrl.searchParams.get('week_start')
  const weekStartError = validateWeekStart(weekStart)
  if (weekStartError) {
    return NextResponse.json({ error: weekStartError }, { status: 400 })
  }

  try {
    await deleteTrainerScheduleExceptions(trainerId, weekDates(weekStart as string))
    return NextResponse.json({ status: 'ok' })
  } catch {
    return NextResponse.json(
      { error: 'Failed to delete schedule exceptions' },
      { status: 500 }
    )
  }
}
