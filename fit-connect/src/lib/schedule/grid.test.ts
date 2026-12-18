import { describe, expect, it } from 'vitest'
import {
  SLOTS_PER_DAY,
  VISIBLE_START_SLOT,
  copyDay,
  createEmptyWeek,
  dayToRanges,
  daysBetweenColumns,
  formatDayRanges,
  isVisibleDayFull,
  paintRect,
  rowsToSlots,
  slotToTime,
  slotsToIntervals,
  timeToMinutes,
  toggleVisibleDay,
  totalHours,
} from './grid'

const row = (dow: number, start: string, end: string, is_available = true) => ({
  day_of_week: dow,
  start_time: start,
  end_time: end,
  is_available,
})

const onSlots = (day: boolean[]) =>
  day.map((v, i) => (v ? i : -1)).filter((i) => i >= 0)

describe('timeToMinutes / slotToTime', () => {
  it('parses HH:MM and HH:MM:SS including 24:00:00', () => {
    expect(timeToMinutes('09:30')).toBe(570)
    expect(timeToMinutes('09:30:00')).toBe(570)
    expect(timeToMinutes('24:00:00')).toBe(1440)
  })
  it('returns NaN for invalid values', () => {
    expect(timeToMinutes('abc')).toBeNaN()
    expect(timeToMinutes('25:00:00')).toBeNaN()
    expect(timeToMinutes('10:61')).toBeNaN()
  })
  it('formats slot boundaries', () => {
    expect(slotToTime(0)).toBe('00:00:00')
    expect(slotToTime(19)).toBe('09:30:00')
    expect(slotToTime(48)).toBe('24:00:00')
  })
})

describe('rowsToSlots', () => {
  it('returns an empty week for null / empty', () => {
    expect(rowsToSlots(null).flat().some(Boolean)).toBe(false)
    expect(rowsToSlots([]).flat().some(Boolean)).toBe(false)
  })

  it('maps aligned rows to slots', () => {
    const week = rowsToSlots([row(1, '09:00:00', '12:00:00')])
    expect(onSlots(week[1])).toEqual([18, 19, 20, 21, 22, 23])
    expect(week[2].some(Boolean)).toBe(false)
  })

  it('floors start and ceils end for partially covered slots', () => {
    const week = rowsToSlots([row(3, '09:15:00', '10:10:00')])
    expect(onSlots(week[3])).toEqual([18, 19, 20])
  })

  it('handles 24:00:00 end', () => {
    const week = rowsToSlots([row(0, '22:00:00', '24:00:00')])
    expect(onSlots(week[0])).toEqual([44, 45, 46, 47])
  })

  it('ignores is_available=false and invalid rows', () => {
    const week = rowsToSlots([
      row(1, '09:00:00', '18:00:00', false),
      row(9, '09:00:00', '10:00:00'),
      row(2, '12:00:00', '10:00:00'),
      row(2, 'x', '10:00:00'),
    ])
    expect(week.flat().some(Boolean)).toBe(false)
  })

  it('merges multiple rows per day', () => {
    const week = rowsToSlots([
      row(5, '09:00:00', '10:00:00'),
      row(5, '13:00:00', '14:00:00'),
      row(5, '09:30:00', '11:00:00'),
    ])
    expect(onSlots(week[5])).toEqual([18, 19, 20, 21, 26, 27])
  })
})

describe('slotsToIntervals', () => {
  it('returns [] for an empty week', () => {
    expect(slotsToIntervals(createEmptyWeek())).toEqual([])
  })

  it('emits one item per contiguous run, sorted by day', () => {
    let week = createEmptyWeek()
    week = paintRect(week, [3], 26, 35, true) // 13:00-18:00
    week = paintRect(week, [3], 18, 23, true) // 09:00-12:00
    week = paintRect(week, [0], 44, 47, true) // 22:00-24:00
    expect(slotsToIntervals(week)).toEqual([
      { day_of_week: 0, start_time: '22:00:00', end_time: '24:00:00', is_available: true },
      { day_of_week: 3, start_time: '09:00:00', end_time: '12:00:00', is_available: true },
      { day_of_week: 3, start_time: '13:00:00', end_time: '18:00:00', is_available: true },
    ])
  })

  it('round-trips with rowsToSlots (including pre-06:00 data)', () => {
    const rows = [
      row(1, '05:00:00', '07:30:00'),
      row(1, '19:00:00', '24:00:00'),
      row(6, '00:00:00', '24:00:00'),
    ]
    expect(slotsToIntervals(rowsToSlots(rows))).toEqual(
      rows.map((r) => ({ ...r, is_available: true }))
    )
  })
})

describe('paintRect / daysBetweenColumns', () => {
  it('paints a rectangle regardless of drag direction', () => {
    const week = paintRect(createEmptyWeek(), [1, 2], 21, 18, true)
    expect(onSlots(week[1])).toEqual([18, 19, 20, 21])
    expect(onSlots(week[2])).toEqual([18, 19, 20, 21])
    expect(week[3].some(Boolean)).toBe(false)
  })

  it('erases and does not mutate input', () => {
    const base = paintRect(createEmptyWeek(), [1], 18, 23, true)
    const erased = paintRect(base, [1], 20, 21, false)
    expect(onSlots(erased[1])).toEqual([18, 19, 22, 23])
    expect(onSlots(base[1])).toEqual([18, 19, 20, 21, 22, 23])
  })

  it('clamps slot range', () => {
    const week = paintRect(createEmptyWeek(), [0], -5, 100, true)
    expect(week[0].every(Boolean)).toBe(true)
  })

  it('maps display columns (Mon..Sun) to day_of_week', () => {
    expect(daysBetweenColumns(0, 2)).toEqual([1, 2, 3])
    expect(daysBetweenColumns(6, 4)).toEqual([5, 6, 0])
    expect(daysBetweenColumns(3, 3)).toEqual([4])
  })
})

describe('toggleVisibleDay', () => {
  it('turns all visible slots on when not full, keeping pre-06:00 slots', () => {
    const base = paintRect(createEmptyWeek(), [2], 0, 3, true)
    const week = toggleVisibleDay(base, 2)
    expect(isVisibleDayFull(week, 2)).toBe(true)
    expect(onSlots(week[2]).slice(0, 4)).toEqual([0, 1, 2, 3])
    expect(week[2][4]).toBe(false)
    expect(week[2].slice(VISIBLE_START_SLOT).every(Boolean)).toBe(true)
  })

  it('turns visible slots off when full, keeping pre-06:00 slots', () => {
    const base = paintRect(createEmptyWeek(), [2], 0, SLOTS_PER_DAY - 1, true)
    const week = toggleVisibleDay(base, 2)
    expect(onSlots(week[2])).toEqual(Array.from({ length: VISIBLE_START_SLOT }, (_, i) => i))
  })

  it('partially filled visible day becomes fully on', () => {
    const base = paintRect(createEmptyWeek(), [4], 18, 20, true)
    expect(isVisibleDayFull(toggleVisibleDay(base, 4), 4)).toBe(true)
  })
})

describe('copyDay', () => {
  it('copies source slots to targets and ignores source in targets', () => {
    const base = paintRect(paintRect(createEmptyWeek(), [1], 18, 23, true), [3], 40, 41, true)
    const week = copyDay(base, 1, [1, 3, 5])
    expect(onSlots(week[3])).toEqual(onSlots(base[1]))
    expect(onSlots(week[5])).toEqual(onSlots(base[1]))
    expect(onSlots(week[1])).toEqual(onSlots(base[1]))
    expect(week[3]).not.toBe(week[1])
    expect(onSlots(base[3])).toEqual([40, 41])
  })
})

describe('summary helpers', () => {
  it('formats ranges and total hours', () => {
    let week = createEmptyWeek()
    week = paintRect(week, [1], 18, 23, true)
    week = paintRect(week, [1], 26, 47, true)
    expect(dayToRanges(week[1])).toEqual([[18, 24], [26, 48]])
    expect(formatDayRanges(week[1])).toBe('9:00–12:00, 13:00–24:00')
    expect(totalHours(week[1])).toBe(14)
    expect(formatDayRanges(week[2])).toBeNull()
  })
})
