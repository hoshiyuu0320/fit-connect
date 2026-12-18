/**
 * 対応スケジュール（週表示 / 基本パターン編集）の表示用ラベル・集計を作る純粋関数群。
 *
 * 日付は 'YYYY-MM-DD'（ローカル日付）の文字列で扱う。内部の計算はタイムゾーンの影響を
 * 受けないよう UTC の Date に載せて行う。
 *
 * 「第N週」の定義（ISO 週と同じ考え方）:
 *   月曜始まりの週を、その週の木曜日が属する月の週として数える。
 *   N = ceil(木曜日の日 / 7)。
 *   例: 2026/12/14（月）〜20（日）は木曜が 12/17 → 2026年12月 第3週
 *       2026/12/28（月）〜2027/1/3（日）は木曜が 12/31 → 2026年12月 第5週
 *       2027/1/4（月）〜10（日）は木曜が 1/7 → 2027年1月 第1週
 *   「◯月の第1週」= その月の最初の木曜日を含む週。
 */

import { DAY_SHORT_LABELS, DISPLAY_DAY_ORDER, SLOT_MINUTES, dayToRanges, slotToLabel } from './grid'

const MS_PER_DAY = 24 * 60 * 60 * 1000

function parseDate(date: string): Date {
  const [y, m, d] = date.split('-').map(Number)
  return new Date(Date.UTC(y, m - 1, d))
}

function formatUtcDate(d: Date): string {
  const y = d.getUTCFullYear()
  const m = String(d.getUTCMonth() + 1).padStart(2, '0')
  const day = String(d.getUTCDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

/** 日付文字列を days 日ずらす */
export function shiftDays(date: string, days: number): string {
  return formatUtcDate(new Date(parseDate(date).getTime() + days * MS_PER_DAY))
}

/** Date をローカル日付の 'YYYY-MM-DD' に変換 */
export function toLocalDateString(date: Date): string {
  const y = date.getFullYear()
  const m = String(date.getMonth() + 1).padStart(2, '0')
  const d = String(date.getDate()).padStart(2, '0')
  return `${y}-${m}-${d}`
}

/** 'YYYY-MM-DD' を含む週の月曜日 */
function mondayOfDate(date: string): string {
  const dow = parseDate(date).getUTCDay() // 0=日
  return shiftDays(date, -((dow + 6) % 7))
}

export type WeekOfMonth = { year: number; month: number; index: number }

/** 月曜始まりの週の「◯年◯月 第N週」（木曜日基準） */
export function weekOfMonth(weekStart: string): WeekOfMonth {
  const thursday = parseDate(shiftDays(mondayOfDate(weekStart), 3))
  return {
    year: thursday.getUTCFullYear(),
    month: thursday.getUTCMonth() + 1,
    index: Math.ceil(thursday.getUTCDate() / 7),
  }
}

/** 「2026年12月 第3週」 */
export function formatWeekTitle(weekStart: string): string {
  const { year, month, index } = weekOfMonth(weekStart)
  return `${year}年${month}月 第${index}週`
}

const WEEKDAY_JA = ['日', '月', '火', '水', '木', '金', '土'] as const

/** 「12月14日（月）– 20日（日）」。月をまたぐ場合は終わり側にも月を付ける */
export function formatWeekRange(weekStart: string): string {
  const start = parseDate(weekStart)
  const end = parseDate(shiftDays(weekStart, 6))
  const sm = start.getUTCMonth() + 1
  const em = end.getUTCMonth() + 1
  const head = `${sm}月${start.getUTCDate()}日（${WEEKDAY_JA[start.getUTCDay()]}）`
  const tailDate = sm === em ? `${end.getUTCDate()}日` : `${em}月${end.getUTCDate()}日`
  return `${head}– ${tailDate}（${WEEKDAY_JA[end.getUTCDay()]}）`
}

/** 「12/14〜12/20」 */
export function formatWeekShortRange(weekStart: string): string {
  return `${formatMonthDay(weekStart)}〜${formatMonthDay(shiftDays(weekStart, 6))}`
}

/** 「12/18」 */
export function formatMonthDay(date: string): string {
  const d = parseDate(date)
  return `${d.getUTCMonth() + 1}/${d.getUTCDate()}`
}

/** 「2027/1/15」 */
export function formatYearMonthDay(date: string): string {
  const d = parseDate(date)
  return `${d.getUTCFullYear()}/${d.getUTCMonth() + 1}/${d.getUTCDate()}`
}

/** 'YYYY-MM-DD' の日（1〜31） */
export function dayOfMonth(date: string): number {
  return parseDate(date).getUTCDate()
}

/** year/month（1〜12）の第1週（その月の最初の木曜日を含む週）の月曜日 */
export function firstWeekOfMonth(year: number, month: number): string {
  const first = new Date(Date.UTC(year, month - 1, 1))
  const offsetToThursday = (4 - first.getUTCDay() + 7) % 7
  const thursday = formatUtcDate(new Date(first.getTime() + offsetToThursday * MS_PER_DAY))
  return shiftDays(thursday, -3)
}

export type MonthJump = { label: string; weekStart: string }

/** 表示中の週の月（第N週の月）を基準に、前月・翌月の第1週へのジャンプ先 */
export function monthJumpTargets(weekStart: string): { prev: MonthJump; next: MonthJump } {
  const { year, month } = weekOfMonth(weekStart)
  const prevYear = month === 1 ? year - 1 : year
  const prevMonth = month === 1 ? 12 : month - 1
  const nextYear = month === 12 ? year + 1 : year
  const nextMonth = month === 12 ? 1 : month + 1
  return {
    prev: { label: `${prevMonth}月`, weekStart: firstWeekOfMonth(prevYear, prevMonth) },
    next: { label: `${nextMonth}月`, weekStart: firstWeekOfMonth(nextYear, nextMonth) },
  }
}

/** コマ数を「3時間」「3時間30分」「30分」に */
export function formatSlotDuration(slots: number): string {
  const minutes = slots * SLOT_MINUTES
  const h = Math.floor(minutes / 60)
  const m = minutes % 60
  if (h === 0) return `${m}分`
  return m === 0 ? `${h}時間` : `${h}時間${m}分`
}

/** 1日の合計コマ数をヘッダー用の「3h」「3.5h」に。0 なら空文字 */
export function formatHoursShort(slots: number): string {
  if (slots <= 0) return ''
  const hours = (slots * SLOT_MINUTES) / 60
  return `${Number.isInteger(hours) ? hours : hours.toFixed(1)}h`
}

/** ON のコマ数 */
export function countOn(day: ReadonlyArray<boolean>): number {
  return day.reduce((n, v) => (v ? n + 1 : n), 0)
}

/**
 * 基本パターン（day_of_week インデックス）の合計表記。
 * 「合計 15時間 / 週（月 7h・火 9h）」。空なら「合計 0時間 / 週」
 */
export function formatPatternTotal(pattern: ReadonlyArray<ReadonlyArray<boolean>>): string {
  const parts: string[] = []
  let total = 0
  for (const dow of DISPLAY_DAY_ORDER) {
    const n = countOn(pattern[dow] ?? [])
    total += n
    if (n > 0) parts.push(`${DAY_SHORT_LABELS[dow]} ${formatHoursShort(n)}`)
  }
  const head = `合計 ${total === 0 ? '0時間' : formatSlotDuration(total)} / 週`
  return parts.length > 0 ? `${head}（${parts.join('・')}）` : head
}

export type DiffItem = { dayLabel: string; kind: 'off' | 'add'; start: number; end: number }

/**
 * 表示中の週と基本パターンの差分を、月〜日・時刻順に並べる。
 * patternByColumn / desiredByColumn は表示順（月〜日）の列インデックス。
 */
export function weekDiffItems(
  patternByColumn: ReadonlyArray<ReadonlyArray<boolean>>,
  desiredByColumn: ReadonlyArray<ReadonlyArray<boolean>>
): DiffItem[] {
  const items: DiffItem[] = []
  DISPLAY_DAY_ORDER.forEach((dow, col) => {
    const pattern = patternByColumn[col] ?? []
    const desired = desiredByColumn[col] ?? []
    const len = Math.max(pattern.length, desired.length)
    const off = Array.from({ length: len }, (_, s) => !!pattern[s] && !desired[s])
    const add = Array.from({ length: len }, (_, s) => !pattern[s] && !!desired[s])
    const dayItems: DiffItem[] = [
      ...dayToRanges(off).map(([start, end]) => ({ dayLabel: DAY_SHORT_LABELS[dow], kind: 'off' as const, start, end })),
      ...dayToRanges(add).map(([start, end]) => ({ dayLabel: DAY_SHORT_LABELS[dow], kind: 'add' as const, start, end })),
    ]
    dayItems.sort((a, b) => a.start - b.start)
    items.push(...dayItems)
  })
  return items
}

/** 「月 17:00–21:00 をOFF」「水 13:00–16:30 を追加」 */
export function formatDiffItem(item: DiffItem): string {
  return `${item.dayLabel} ${slotToLabel(item.start)}–${slotToLabel(item.end)} を${item.kind === 'off' ? 'OFF' : '追加'}`
}

/** 2つの1日分のコマが一致するか */
export function sameDay(a: ReadonlyArray<boolean>, b: ReadonlyArray<boolean>): boolean {
  if (a.length !== b.length) return false
  for (let i = 0; i < a.length; i++) if (a[i] !== b[i]) return false
  return true
}

/** 同じ状態が続く区間 [state, start, end) に分ける（'none' は除く）。from〜to の範囲に切り詰める */
export function stateRuns<S extends string>(
  states: ReadonlyArray<S>,
  from = 0,
  to = states.length,
  skip: S | null = null
): Array<{ state: S; start: number; end: number }> {
  const runs: Array<{ state: S; start: number; end: number }> = []
  let s = from
  while (s < to) {
    const state = states[s]
    let e = s + 1
    while (e < to && states[e] === state) e++
    if (state !== skip) runs.push({ state, start: s, end: e })
    s = e
  }
  return runs
}
