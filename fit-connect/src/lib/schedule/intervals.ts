/**
 * トレーナー週間スケジュール（trainer_schedules）の入力検証・正規化（純関数）。
 * 1曜日に複数の受付時間帯を持てる。API Route から分離してユニットテスト可能にしている。
 */

/** 時刻の刻み（分）。グリッドUIと揃える */
export const SLOT_MINUTES = 30
/** 1日の終端（分）。"24:00" を終了時刻として許容する */
export const DAY_END_MINUTES = 24 * 60

/** DB に保存する正規化済みの行（trainer_id は呼び出し側で付与） */
export type NormalizedScheduleRow = {
  day_of_week: number
  start_time: string // "HH:MM:00"
  end_time: string // "HH:MM:00"（"24:00:00" 可）
  is_available: true
}

export type NormalizeScheduleResult =
  | { ok: true; rows: NormalizedScheduleRow[] }
  | { ok: false; error: string }

const TIME_PATTERN = /^(\d{2}):(\d{2})(?::(\d{2}))?$/

/**
 * "HH:MM" / "HH:MM:SS"（秒は 00 のみ）を 0〜1440 の分に変換する。
 * 形式不正・範囲外・30分刻みでない場合は null。
 */
export function parseTimeToMinutes(value: unknown): number | null {
  if (typeof value !== 'string') return null
  const m = TIME_PATTERN.exec(value)
  if (!m) return null
  const hours = Number(m[1])
  const minutes = Number(m[2])
  if (m[3] !== undefined && m[3] !== '00') return null
  if (hours > 24 || minutes > 59) return null
  const total = hours * 60 + minutes
  if (total > DAY_END_MINUTES) return null
  if (total % SLOT_MINUTES !== 0) return null
  return total
}

/** 分（0〜1440）を "HH:MM:00" に変換する（1440 → "24:00:00"） */
export function minutesToTime(totalMinutes: number): string {
  const h = Math.floor(totalMinutes / 60)
  const m = totalMinutes % 60
  return `${String(h).padStart(2, '0')}:${String(m).padStart(2, '0')}:00`
}

type Interval = { start: number; end: number }

/** 開始順に並べ、重なり・接する区間を結合する */
export function mergeIntervals(intervals: Interval[]): Interval[] {
  const sorted = [...intervals].sort((a, b) => a.start - b.start || a.end - b.end)
  const merged: Interval[] = []
  for (const cur of sorted) {
    const last = merged[merged.length - 1]
    if (last && cur.start <= last.end) {
      last.end = Math.max(last.end, cur.end)
    } else {
      merged.push({ ...cur })
    }
  }
  return merged
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
}

/**
 * PUT /api/trainer-schedules の schedules 配列を検証・正規化する。
 * - is_available=false の項目は捨てる（旧クライアントは休業日も1件ずつ送る。休業日 = 行なし）
 * - 受付項目は start < end 必須。曜日ごとに重なり・隣接区間を結合する
 * - 出力は day_of_week → start_time 昇順
 */
export function normalizeScheduleInput(input: unknown): NormalizeScheduleResult {
  if (!Array.isArray(input)) {
    return { ok: false, error: 'schedules は配列で指定してください' }
  }

  const byDay = new Map<number, Interval[]>()

  for (let i = 0; i < input.length; i++) {
    const item: unknown = input[i]
    const at = `schedules[${i}]`
    if (!isRecord(item)) {
      return { ok: false, error: `${at}: オブジェクトではありません` }
    }
    const { day_of_week, start_time, end_time, is_available } = item
    if (
      typeof day_of_week !== 'number' ||
      !Number.isInteger(day_of_week) ||
      day_of_week < 0 ||
      day_of_week > 6
    ) {
      return { ok: false, error: `${at}: day_of_week は 0〜6 の整数で指定してください` }
    }
    if (typeof is_available !== 'boolean') {
      return { ok: false, error: `${at}: is_available は真偽値で指定してください` }
    }
    if (typeof start_time !== 'string' || typeof end_time !== 'string') {
      return { ok: false, error: `${at}: start_time / end_time は文字列で指定してください` }
    }
    if (!is_available) continue

    const start = parseTimeToMinutes(start_time)
    if (start === null) {
      return { ok: false, error: `${at}: start_time が不正です（00:00〜24:00、30分刻み）` }
    }
    const end = parseTimeToMinutes(end_time)
    if (end === null) {
      return { ok: false, error: `${at}: end_time が不正です（00:00〜24:00、30分刻み）` }
    }
    if (start >= end) {
      return { ok: false, error: `${at}: start_time は end_time より前にしてください` }
    }

    const list = byDay.get(day_of_week) ?? []
    list.push({ start, end })
    byDay.set(day_of_week, list)
  }

  const rows: NormalizedScheduleRow[] = []
  const days = [...byDay.keys()].sort((a, b) => a - b)
  for (const day of days) {
    const merged = mergeIntervals(byDay.get(day) ?? [])
    // 防御的チェック: 結合後に重なりが残っていないこと
    for (let j = 1; j < merged.length; j++) {
      if (merged[j].start < merged[j - 1].end) {
        return { ok: false, error: `day_of_week=${day}: 時間帯が重複しています` }
      }
    }
    for (const { start, end } of merged) {
      rows.push({
        day_of_week: day,
        start_time: minutesToTime(start),
        end_time: minutesToTime(end),
        is_available: true,
      })
    }
  }

  return { ok: true, rows }
}
