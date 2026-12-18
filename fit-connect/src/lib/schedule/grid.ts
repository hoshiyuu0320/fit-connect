/**
 * 対応スケジュールの週間グリッド（7曜日 × 48コマ / 30分刻み）を扱う純粋関数群。
 *
 * - state は day_of_week（0=日〜6=土）をインデックスとする boolean[7][48]
 * - グリッドに表示するのは 06:00〜24:00（slot 12..47）だが、state は 0:00〜24:00 の
 *   全48コマを保持し、表示外（06:00より前）の既存データも保存時に失われないようにする
 */

export const SLOT_MINUTES = 30
export const SLOTS_PER_DAY = 48
/** 表示開始コマ（06:00） */
export const VISIBLE_START_SLOT = 12
/** 表示終了コマ（排他的 / 24:00） */
export const VISIBLE_END_SLOT = SLOTS_PER_DAY

/** 表示順（月〜日） */
export const DISPLAY_DAY_ORDER = [1, 2, 3, 4, 5, 6, 0] as const
export const DAY_SHORT_LABELS = ['日', '月', '火', '水', '木', '金', '土'] as const

/** day_of_week をインデックスとする 7 × 48 の boolean 配列 */
export type WeekSlots = boolean[][]

export type ScheduleRowInput = {
  day_of_week: number
  start_time: string
  end_time: string
  is_available: boolean
}

export type ScheduleIntervalPayload = {
  day_of_week: number
  start_time: string
  end_time: string
  is_available: true
}

export function createEmptyWeek(): WeekSlots {
  return Array.from({ length: 7 }, () => Array<boolean>(SLOTS_PER_DAY).fill(false))
}

function cloneWeek(week: WeekSlots): WeekSlots {
  return week.map((day) => [...day])
}

/** "HH:MM" / "HH:MM:SS" を分に変換（"24:00:00" → 1440）。不正値は NaN */
export function timeToMinutes(time: string): number {
  const m = /^(\d{1,2}):(\d{2})(?::(\d{2}))?$/.exec(time.trim())
  if (!m) return NaN
  const h = Number(m[1])
  const min = Number(m[2])
  const sec = m[3] ? Number(m[3]) : 0
  if (min > 59 || sec > 59) return NaN
  const total = h * 60 + min + sec / 60
  if (total < 0 || total > 24 * 60) return NaN
  return total
}

/** コマ境界（0..48）を "HH:MM:00" に変換。48 → "24:00:00" */
export function slotToTime(slot: number): string {
  const minutes = slot * SLOT_MINUTES
  const h = Math.floor(minutes / 60)
  const m = minutes % 60
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:00`
}

/** コマ境界（0..48）を表示用 "H:MM" に変換 */
export function slotToLabel(slot: number): string {
  const minutes = slot * SLOT_MINUTES
  return `${Math.floor(minutes / 60)}:${String(minutes % 60).padStart(2, '0')}`
}

/**
 * API の行データをコマ配列に変換する。
 * 一部でも重なるコマは対応可能扱い（開始は30分単位で切り捨て、終了は切り上げ）。
 * is_available=false の行は無視する。
 */
export function rowsToSlots(rows: ReadonlyArray<ScheduleRowInput> | null | undefined): WeekSlots {
  const week = createEmptyWeek()
  if (!rows) return week
  for (const row of rows) {
    if (!row || row.is_available !== true) continue
    const dow = row.day_of_week
    if (!Number.isInteger(dow) || dow < 0 || dow > 6) continue
    const start = timeToMinutes(row.start_time)
    const end = timeToMinutes(row.end_time)
    if (Number.isNaN(start) || Number.isNaN(end) || end <= start) continue
    const startSlot = Math.max(0, Math.floor(start / SLOT_MINUTES))
    const endSlot = Math.min(SLOTS_PER_DAY, Math.ceil(end / SLOT_MINUTES))
    for (let s = startSlot; s < endSlot; s++) week[dow][s] = true
  }
  return week
}

/** 1日分のコマから連続区間 [startSlot, endSlot) の一覧を返す */
export function dayToRanges(day: ReadonlyArray<boolean>): Array<[number, number]> {
  const ranges: Array<[number, number]> = []
  let start = -1
  for (let s = 0; s <= day.length; s++) {
    const on = s < day.length && day[s]
    if (on && start === -1) start = s
    if (!on && start !== -1) {
      ranges.push([start, s])
      start = -1
    }
  }
  return ranges
}

/** コマ配列を PUT 用の区間ペイロードに変換（day_of_week 昇順・時刻昇順） */
export function slotsToIntervals(week: WeekSlots): ScheduleIntervalPayload[] {
  const result: ScheduleIntervalPayload[] = []
  for (let dow = 0; dow < 7; dow++) {
    for (const [start, end] of dayToRanges(week[dow] ?? [])) {
      result.push({
        day_of_week: dow,
        start_time: slotToTime(start),
        end_time: slotToTime(end),
        is_available: true,
      })
    }
  }
  return result
}

/**
 * 指定曜日群 × コマ範囲（両端含む・順不同）を value で塗る。
 */
export function paintRect(
  week: WeekSlots,
  days: ReadonlyArray<number>,
  slotA: number,
  slotB: number,
  value: boolean
): WeekSlots {
  const next = cloneWeek(week)
  const from = Math.max(0, Math.min(slotA, slotB))
  const to = Math.min(SLOTS_PER_DAY - 1, Math.max(slotA, slotB))
  for (const dow of days) {
    if (!next[dow]) continue
    for (let s = from; s <= to; s++) next[dow][s] = value
  }
  return next
}

/**
 * 表示順の列インデックス a〜b（両端含む・順不同）に含まれる day_of_week を返す
 */
export function daysBetweenColumns(
  colA: number,
  colB: number,
  order: ReadonlyArray<number> = DISPLAY_DAY_ORDER
): number[] {
  const from = Math.max(0, Math.min(colA, colB))
  const to = Math.min(order.length - 1, Math.max(colA, colB))
  return order.slice(from, to + 1)
}

/** 表示範囲（06:00〜24:00）が全て対応可能か */
export function isVisibleDayFull(week: WeekSlots, dow: number): boolean {
  for (let s = VISIBLE_START_SLOT; s < VISIBLE_END_SLOT; s++) {
    if (!week[dow][s]) return false
  }
  return true
}

/**
 * 曜日の表示範囲を終日切替。表示範囲が全て ON なら OFF に、そうでなければ全て ON にする。
 * 表示範囲外（06:00より前）のコマは変更しない。
 */
export function toggleVisibleDay(week: WeekSlots, dow: number): WeekSlots {
  const value = !isVisibleDayFull(week, dow)
  return paintRect(week, [dow], VISIBLE_START_SLOT, VISIBLE_END_SLOT - 1, value)
}

/** source 曜日の全コマを targets 曜日にコピーする（source 自身は無視） */
export function copyDay(
  week: WeekSlots,
  source: number,
  targets: ReadonlyArray<number>
): WeekSlots {
  const next = cloneWeek(week)
  for (const dow of targets) {
    if (dow === source || !next[dow]) continue
    next[dow] = [...week[source]]
  }
  return next
}

/** 1日分の区間を "9:00–12:00, 13:00–18:00" 形式で返す。空なら null */
export function formatDayRanges(day: ReadonlyArray<boolean>): string | null {
  const ranges = dayToRanges(day)
  if (ranges.length === 0) return null
  return ranges.map(([s, e]) => `${slotToLabel(s)}–${slotToLabel(e)}`).join(', ')
}

/** 1日分の対応可能時間（時間単位） */
export function totalHours(day: ReadonlyArray<boolean>): number {
  return (day.filter(Boolean).length * SLOT_MINUTES) / 60
}
