/**
 * 日付単位の例外（trainer_schedule_exceptions）と基本パターン（trainer_schedules）を
 * 30分コマ（1日48コマ）で突き合わせる純粋関数群と、"YYYY-MM-DD" の日付計算。
 *
 * その日の実際の稼働 = (基本パターン − off) ∪ custom。
 * ただし終日の off（start_time / end_time が null）はその日を丸ごと休みにする（custom も含めて消す）。
 *
 * 日付文字列は Y/M/D を数値で読み、UTC の暦（Date.UTC）だけで計算する。
 * new Date('YYYY-MM-DD') のようなタイムゾーンによるずれは起きない。
 */

import { SLOTS_PER_DAY, SLOT_MINUTES, dayToRanges, slotToTime, timeToMinutes } from './grid'

export type ExceptionKind = 'off' | 'custom'

export type ExceptionRowInput = {
  exception_date: string
  start_time: string | null
  end_time: string | null
  kind: ExceptionKind
}

export type SlotState = 'none' | 'base' | 'custom' | 'off'

function normalizeDay(day: ReadonlyArray<boolean>): boolean[] {
  const out = Array<boolean>(SLOTS_PER_DAY).fill(false)
  for (let s = 0; s < SLOTS_PER_DAY; s++) out[s] = day[s] === true
  return out
}

/**
 * 時刻の組をコマ範囲 [start, end) に変換する（rowsToSlots と同じく外側へ丸める）。
 * 不正・空なら null
 */
function timesToSlotRange(start: string, end: string): [number, number] | null {
  const startMin = timeToMinutes(start)
  const endMin = timeToMinutes(end)
  if (Number.isNaN(startMin) || Number.isNaN(endMin) || endMin <= startMin) return null
  const from = Math.max(0, Math.floor(startMin / SLOT_MINUTES))
  const to = Math.min(SLOTS_PER_DAY, Math.ceil(endMin / SLOT_MINUTES))
  return from < to ? [from, to] : null
}

/**
 * 48 slots. Resolution: effective = (pattern − off) ∪ custom.
 * all-day off (null times) removes the whole day.
 *
 * exceptions はその日の行だけを渡す（exception_date は見ない）。
 * 時間帯ありの custom / off は外側へ丸めてコマにする。時刻が不正な行・終日の custom は無視する。
 */
export function resolveDayEffective(
  patternDay: ReadonlyArray<boolean>,
  exceptions: ReadonlyArray<ExceptionRowInput>
): boolean[] {
  const result = normalizeDay(patternDay)

  const allDayOff = exceptions.some(
    (e) => e.kind === 'off' && e.start_time === null && e.end_time === null
  )
  if (allDayOff) return Array<boolean>(SLOTS_PER_DAY).fill(false)

  for (const e of exceptions) {
    if (e.kind !== 'off' || e.start_time === null || e.end_time === null) continue
    const range = timesToSlotRange(e.start_time, e.end_time)
    if (!range) continue
    for (let s = range[0]; s < range[1]; s++) result[s] = false
  }
  for (const e of exceptions) {
    if (e.kind !== 'custom' || e.start_time === null || e.end_time === null) continue
    const range = timesToSlotRange(e.start_time, e.end_time)
    if (!range) continue
    for (let s = range[0]; s < range[1]; s++) result[s] = true
  }
  return result
}

/**
 * Display state per slot by comparing desired vs pattern:
 * on&pattern→'base', on&!pattern→'custom', !on&pattern→'off', else 'none'
 */
export function classifyDay(
  patternDay: ReadonlyArray<boolean>,
  desiredDay: ReadonlyArray<boolean>
): SlotState[] {
  const states: SlotState[] = []
  for (let s = 0; s < SLOTS_PER_DAY; s++) {
    const p = patternDay[s] === true
    const d = desiredDay[s] === true
    states.push(d ? (p ? 'base' : 'custom') : p ? 'off' : 'none')
  }
  return states
}

/** Slot ranges [start,end) to write as exceptions so that resolve(pattern, result) === desired */
export function diffDayAgainstPattern(
  patternDay: ReadonlyArray<boolean>,
  desiredDay: ReadonlyArray<boolean>
): { off: Array<[number, number]>; custom: Array<[number, number]> } {
  const offMask: boolean[] = []
  const customMask: boolean[] = []
  for (let s = 0; s < SLOTS_PER_DAY; s++) {
    const p = patternDay[s] === true
    const d = desiredDay[s] === true
    offMask.push(p && !d)
    customMask.push(!p && d)
  }
  return { off: dayToRanges(offMask), custom: dayToRanges(customMask) }
}

/**
 * diffDayAgainstPattern の結果を、その日の例外の行（時刻は "HH:MM:00"、24:00 は "24:00:00"）にする。
 * 並びは off → custom、それぞれ開始の早い順
 */
export function diffToExceptionRows(
  date: string,
  diff: { off: ReadonlyArray<readonly [number, number]>; custom: ReadonlyArray<readonly [number, number]> }
): ExceptionRowInput[] {
  const rows: ExceptionRowInput[] = []
  for (const kind of ['off', 'custom'] as const) {
    for (const [start, end] of diff[kind]) {
      rows.push({
        exception_date: date,
        start_time: slotToTime(start),
        end_time: slotToTime(end),
        kind,
      })
    }
  }
  return rows
}

// ---------------------------------------------------------------------------
// 日付（"YYYY-MM-DD"）
// ---------------------------------------------------------------------------

const DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/
const MS_PER_DAY = 24 * 60 * 60 * 1000

function pad2(n: number): string {
  return String(n).padStart(2, '0')
}

/** "YYYY-MM-DD" を検証して [y, m, d] を返す。暦に無い日付（2月30日など）は null */
function parseDateParts(value: string): [number, number, number] | null {
  const m = DATE_PATTERN.exec(value)
  if (!m) return null
  const y = Number(m[1])
  const mo = Number(m[2])
  const d = Number(m[3])
  if (mo < 1 || mo > 12 || d < 1) return null
  // Date.UTC は 0〜99 年を 1900 年代に読み替えるので setUTCFullYear を使う
  const probe = new Date(0)
  probe.setUTCFullYear(y, mo - 1, d)
  if (probe.getUTCFullYear() !== y || probe.getUTCMonth() !== mo - 1 || probe.getUTCDate() !== d) {
    return null
  }
  return [y, mo, d]
}

/** "YYYY-MM-DD" → 1970-01-01 からの日数（UTC の暦） */
function toEpochDay(date: string): number {
  const parts = parseDateParts(date)
  if (!parts) throw new RangeError(`不正な日付です: ${date}`)
  const probe = new Date(0)
  probe.setUTCFullYear(parts[0], parts[1] - 1, parts[2])
  return Math.round(probe.getTime() / MS_PER_DAY)
}

function fromEpochDay(epochDay: number): string {
  const d = new Date(epochDay * MS_PER_DAY)
  return `${String(d.getUTCFullYear()).padStart(4, '0')}-${pad2(d.getUTCMonth() + 1)}-${pad2(d.getUTCDate())}`
}

export function isValidDateString(value: unknown): value is string {
  return typeof value === 'string' && parseDateParts(value) !== null
}

/** 0=Sun..6=Sat for 'YYYY-MM-DD' */
export function dayOfWeekOfDate(date: string): number {
  // 1970-01-01 は木曜（4）
  return (((toEpochDay(date) + 4) % 7) + 7) % 7
}

export function addDays(date: string, days: number): string {
  return fromEpochDay(toEpochDay(date) + days)
}

/**
 * 'YYYY-MM-DD' of the Monday of the week containing date
 * (local calendar, no TZ shifting of date strings).
 * Date を渡したときは、その Date のローカルの年月日で数える
 */
export function mondayOf(date: Date | string): string {
  let ymd: string
  if (typeof date === 'string') {
    ymd = date
  } else {
    if (Number.isNaN(date.getTime())) throw new RangeError('不正な日付です: Invalid Date')
    ymd = `${String(date.getFullYear()).padStart(4, '0')}-${pad2(date.getMonth() + 1)}-${pad2(date.getDate())}`
  }
  const dow = dayOfWeekOfDate(ymd)
  // 月曜 = 1。日曜（0）は前の週の月曜（6日前）
  return addDays(ymd, -((dow + 6) % 7))
}

/** 7 dates Mon..Sun */
export function weekDates(weekStart: string): string[] {
  const start = toEpochDay(weekStart)
  return Array.from({ length: 7 }, (_, i) => fromEpochDay(start + i))
}
