import { describe, expect, it } from 'vitest'
import {
  buildPatternRows,
  buildWeekExceptionRows,
  intervalsToDaySlots,
  normalizeWeekInput,
  validateWeekStart,
  type NormalizedWeekDay,
} from './weekOverride'
import { rowsToSlots } from './grid'
import { resolveDayEffective } from './exceptions'

const WEEK = ['2027-01-04', '2027-01-05', '2027-01-06', '2027-01-07', '2027-01-08', '2027-01-09', '2027-01-10']
const days = (overrides: Record<string, Array<{ start_time: string; end_time: string }>> = {}) =>
  WEEK.map((date) => ({ date, intervals: overrides[date] ?? [] }))

describe('validateWeekStart', () => {
  it('月曜の日付だけ通す', () => {
    expect(validateWeekStart('2027-01-04')).toBeNull()
    expect(validateWeekStart('2026-12-28')).toBeNull()
    expect(validateWeekStart('2027-01-03')).toContain('月曜')
    expect(validateWeekStart('2027-02-30')).toContain('YYYY-MM-DD')
    expect(validateWeekStart(null)).toContain('YYYY-MM-DD')
  })
})

describe('normalizeWeekInput', () => {
  it('月〜日の順に並べ、区間を結合する（HH:MM / HH:MM:SS どちらも可）', () => {
    const result = normalizeWeekInput({
      week_start: '2027-01-04',
      days: [...days({
        '2027-01-10': [
          { start_time: '13:00', end_time: '15:00' },
          { start_time: '09:00:00', end_time: '12:00:00' },
          { start_time: '11:00', end_time: '13:00' },
          { start_time: '20:00', end_time: '24:00' },
        ],
      })].reverse(),
      apply_to_pattern: true,
    })
    expect(result.ok).toBe(true)
    if (!result.ok) return
    expect(result.value.weekStart).toBe('2027-01-04')
    expect(result.value.applyToPattern).toBe(true)
    expect(result.value.days.map((d) => d.date)).toEqual(WEEK)
    expect(result.value.days.map((d) => d.day_of_week)).toEqual([1, 2, 3, 4, 5, 6, 0])
    expect(result.value.days[6].intervals).toEqual([
      { start: 540, end: 900 },
      { start: 1200, end: 1440 },
    ])
  })

  it('エラーの位置を示す', () => {
    const result = normalizeWeekInput({
      week_start: '2027-01-04',
      days: days({ '2027-01-05': [{ start_time: '10:00', end_time: '09:00' }] }),
      apply_to_pattern: false,
    })
    expect(result).toEqual({ ok: false, error: 'days[1].intervals[0]: start_time は end_time より前にしてください' })
  })

  it.each([
    [[]],
    ['x'],
    [{ week_start: '2027-01-04', days: days(), apply_to_pattern: 1 }],
    [{ week_start: '2027-01-04', days: [...days(), { date: '2027-01-11', intervals: [] }], apply_to_pattern: false }],
    [{ week_start: '2027-01-04', days: days().map((d, i) => (i === 3 ? 'x' : d)), apply_to_pattern: false }],
    [{ week_start: '2027-01-04', days: days().map((d, i) => (i === 3 ? { ...d, date: '2027-01-03' } : d)), apply_to_pattern: false }],
    [{ week_start: '2027-01-04', days: days({ '2027-01-04': ['x' as unknown as { start_time: string; end_time: string }] }), apply_to_pattern: false }],
    [{ week_start: '2027-01-04', days: days({ '2027-01-04': [{ start_time: '09:00', end_time: '09:45' }] }), apply_to_pattern: false }],
    [{ week_start: '2027-01-04', days: days({ '2027-01-04': [{ start_time: '09:00:30', end_time: '10:00' }] }), apply_to_pattern: false }],
  ])('不正な入力は ok: false（%j）', (body) => {
    expect(normalizeWeekInput(body).ok).toBe(false)
  })
})

describe('intervalsToDaySlots', () => {
  it('分の区間を 48 コマにする', () => {
    const slots = intervalsToDaySlots([{ start: 0, end: 60 }, { start: 1410, end: 1440 }])
    expect(slots).toHaveLength(48)
    expect(slots.map((v, i) => (v ? i : -1)).filter((i) => i >= 0)).toEqual([0, 1, 47])
  })
})

describe('buildWeekExceptionRows / buildPatternRows', () => {
  const pattern = rowsToSlots([
    { day_of_week: 1, start_time: '09:00', end_time: '12:00', is_available: true },
    { day_of_week: 0, start_time: '10:00', end_time: '11:00', is_available: true },
  ])

  const normalize = (overrides: Parameters<typeof days>[0]): NormalizedWeekDay[] => {
    const r = normalizeWeekInput({ week_start: '2027-01-04', days: days(overrides), apply_to_pattern: false })
    if (!r.ok) throw new Error(r.error)
    return r.value.days
  }

  it('各日について resolve(pattern, rows) が送った内容になる', () => {
    const week = normalize({
      '2027-01-04': [{ start_time: '10:00', end_time: '13:00' }],
      '2027-01-06': [{ start_time: '06:00', end_time: '07:30' }],
    })
    const rows = buildWeekExceptionRows(pattern, week)
    expect(rows.map((r) => r.exception_date)).toEqual(['2027-01-04', '2027-01-04', '2027-01-06', '2027-01-10'])
    for (const d of week) {
      const dayRows = rows.filter((r) => r.exception_date === d.date)
      expect(resolveDayEffective(pattern[d.day_of_week], dayRows)).toEqual(intervalsToDaySlots(d.intervals))
    }
  })

  it('パターンと同じなら行は無い', () => {
    const week = normalize({
      '2027-01-04': [{ start_time: '09:00', end_time: '12:00' }],
      '2027-01-10': [{ start_time: '10:00', end_time: '11:00' }],
    })
    expect(buildWeekExceptionRows(pattern, week)).toEqual([])
  })

  it('buildPatternRows は曜日 → 開始の昇順', () => {
    const week = normalize({
      '2027-01-04': [{ start_time: '13:00', end_time: '14:00' }, { start_time: '09:00', end_time: '10:00' }],
      '2027-01-10': [{ start_time: '22:00', end_time: '24:00' }],
    })
    expect(buildPatternRows(week)).toEqual([
      { day_of_week: 0, start_time: '22:00:00', end_time: '24:00:00', is_available: true },
      { day_of_week: 1, start_time: '09:00:00', end_time: '10:00:00', is_available: true },
      { day_of_week: 1, start_time: '13:00:00', end_time: '14:00:00', is_available: true },
    ])
  })
})
