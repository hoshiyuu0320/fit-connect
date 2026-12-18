/**
 * PUT /api/trainer-schedule-exceptions/week の入力検証と、保存する行の組み立て（純関数）。
 * API Route から分離してユニットテスト可能にしている。
 */

import {
  SLOT_MINUTES,
  mergeIntervals,
  minutesToTime,
  parseTimeToMinutes,
  type NormalizedScheduleRow,
} from './intervals'
import { SLOTS_PER_DAY, type WeekSlots } from './grid'
import {
  dayOfWeekOfDate,
  diffDayAgainstPattern,
  diffToExceptionRows,
  isValidDateString,
  weekDates,
  type ExceptionRowInput,
} from './exceptions'

/** 1日分の正規化済みの区間（分。[start, end)、結合済み・開始順） */
export type NormalizedWeekDay = {
  date: string
  day_of_week: number
  intervals: Array<{ start: number; end: number }>
}

export type NormalizedWeekInput = {
  weekStart: string
  /** weekDates(weekStart) の順（月〜日） */
  days: NormalizedWeekDay[]
  applyToPattern: boolean
}

export type NormalizeWeekResult =
  | { ok: true; value: NormalizedWeekInput }
  | { ok: false; error: string }

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

/** week_start が "YYYY-MM-DD" の月曜か。違えばエラーメッセージを返す */
export function validateWeekStart(value: unknown): string | null {
  if (!isValidDateString(value)) {
    return 'week_start は YYYY-MM-DD 形式の日付で指定してください'
  }
  if (dayOfWeekOfDate(value) !== 1) {
    return 'week_start は月曜日の日付で指定してください'
  }
  return null
}

/**
 * body: { week_start, days: Array<{ date, intervals: Array<{ start_time, end_time }> }>, apply_to_pattern }
 * - week_start は月曜。days はその週の 7 日をちょうど 1 回ずつ（順不同）
 * - 時刻は 00:00〜24:00 の 30 分刻み、start < end。重なり・接する区間は結合する
 */
export function normalizeWeekInput(body: unknown): NormalizeWeekResult {
  if (!isRecord(body)) {
    return { ok: false, error: 'リクエストボディはオブジェクトで指定してください' }
  }
  const weekStartError = validateWeekStart(body.week_start)
  if (weekStartError) return { ok: false, error: weekStartError }
  const weekStart = body.week_start as string

  if (typeof body.apply_to_pattern !== 'boolean') {
    return { ok: false, error: 'apply_to_pattern は真偽値で指定してください' }
  }

  if (!Array.isArray(body.days)) {
    return { ok: false, error: 'days は配列で指定してください' }
  }
  const dates = weekDates(weekStart)
  if (body.days.length !== dates.length) {
    return { ok: false, error: `days はその週の ${dates.length} 日分を指定してください` }
  }

  const byDate = new Map<string, Array<{ start: number; end: number }>>()
  for (let i = 0; i < body.days.length; i++) {
    const item: unknown = body.days[i]
    const at = `days[${i}]`
    if (!isRecord(item)) {
      return { ok: false, error: `${at}: オブジェクトではありません` }
    }
    const { date, intervals } = item
    if (typeof date !== 'string' || !dates.includes(date)) {
      return { ok: false, error: `${at}: date は week_start からの 7 日のいずれかで指定してください` }
    }
    if (byDate.has(date)) {
      return { ok: false, error: `${at}: date ${date} が重複しています` }
    }
    if (!Array.isArray(intervals)) {
      return { ok: false, error: `${at}: intervals は配列で指定してください` }
    }

    const list: Array<{ start: number; end: number }> = []
    for (let j = 0; j < intervals.length; j++) {
      const iv: unknown = intervals[j]
      const ivAt = `${at}.intervals[${j}]`
      if (!isRecord(iv)) {
        return { ok: false, error: `${ivAt}: オブジェクトではありません` }
      }
      const start = parseTimeToMinutes(iv.start_time)
      if (start === null) {
        return { ok: false, error: `${ivAt}: start_time が不正です（00:00〜24:00、30分刻み）` }
      }
      const end = parseTimeToMinutes(iv.end_time)
      if (end === null) {
        return { ok: false, error: `${ivAt}: end_time が不正です（00:00〜24:00、30分刻み）` }
      }
      if (start >= end) {
        return { ok: false, error: `${ivAt}: start_time は end_time より前にしてください` }
      }
      list.push({ start, end })
    }
    byDate.set(date, mergeIntervals(list))
  }

  return {
    ok: true,
    value: {
      weekStart,
      days: dates.map((date) => ({
        date,
        day_of_week: dayOfWeekOfDate(date),
        intervals: byDate.get(date) ?? [],
      })),
      applyToPattern: body.apply_to_pattern,
    },
  }
}

/** 1日分の区間（分）を 48 コマにする */
export function intervalsToDaySlots(intervals: ReadonlyArray<{ start: number; end: number }>): boolean[] {
  const day = Array<boolean>(SLOTS_PER_DAY).fill(false)
  for (const { start, end } of intervals) {
    for (let s = Math.floor(start / SLOT_MINUTES); s < Math.ceil(end / SLOT_MINUTES); s++) {
      if (s >= 0 && s < SLOTS_PER_DAY) day[s] = true
    }
  }
  return day
}

/**
 * apply_to_pattern=false: 基本パターン（day_of_week をインデックスとする 7×48）との差分を、
 * 7 日分の例外の行にする（日付の昇順、各日 off → custom）
 */
export function buildWeekExceptionRows(
  pattern: WeekSlots,
  days: ReadonlyArray<NormalizedWeekDay>
): ExceptionRowInput[] {
  const rows: ExceptionRowInput[] = []
  for (const d of days) {
    const patternDay = pattern[d.day_of_week] ?? []
    const diff = diffDayAgainstPattern(patternDay, intervalsToDaySlots(d.intervals))
    rows.push(...diffToExceptionRows(d.date, diff))
  }
  return rows
}

/** apply_to_pattern=true: 週の内容を基本パターンの行（全 7 曜日分）にする（曜日 → 開始の昇順） */
export function buildPatternRows(days: ReadonlyArray<NormalizedWeekDay>): NormalizedScheduleRow[] {
  const rows: NormalizedScheduleRow[] = []
  for (const d of [...days].sort((a, b) => a.day_of_week - b.day_of_week)) {
    for (const { start, end } of d.intervals) {
      rows.push({
        day_of_week: d.day_of_week,
        start_time: minutesToTime(start),
        end_time: minutesToTime(end),
        is_available: true,
      })
    }
  }
  return rows
}
