import { describe, expect, it } from 'vitest'
import { createEmptyWeek, paintRect } from './grid'
import {
  countOn,
  firstWeekOfMonth,
  formatDiffItem,
  formatHoursShort,
  formatMonthDay,
  formatPatternTotal,
  formatSlotDuration,
  formatWeekRange,
  formatWeekShortRange,
  formatWeekTitle,
  formatYearMonthDay,
  monthJumpTargets,
  sameDay,
  shiftDays,
  stateRuns,
  toLocalDateString,
  weekDiffItems,
  weekOfMonth,
} from './weekView'

const day = (ranges: Array<[number, number]>) => {
  const d = Array<boolean>(48).fill(false)
  for (const [s, e] of ranges) for (let i = s; i < e; i++) d[i] = true
  return d
}

describe('weekOfMonth / formatWeekTitle (Thursday rule)', () => {
  it('2026-12-14 is the 3rd week of December 2026', () => {
    expect(weekOfMonth('2026-12-14')).toEqual({ year: 2026, month: 12, index: 3 })
    expect(formatWeekTitle('2026-12-14')).toBe('2026年12月 第3週')
  })
  it('a week starting in the previous month belongs to the month of its Thursday', () => {
    // 2026-11-30 (Mon) .. 2026-12-06: Thursday is 12/3
    expect(formatWeekTitle('2026-11-30')).toBe('2026年12月 第1週')
  })
  it('crosses year boundary by Thursday', () => {
    // 2026-12-28 .. 2027-01-03: Thursday 12/31
    expect(formatWeekTitle('2026-12-28')).toBe('2026年12月 第5週')
    expect(formatWeekTitle('2027-01-04')).toBe('2027年1月 第1週')
  })
  it('accepts a non-Monday date and uses its week', () => {
    expect(formatWeekTitle('2026-12-18')).toBe('2026年12月 第3週')
  })
})

describe('formatWeekRange', () => {
  it('same month', () => {
    expect(formatWeekRange('2026-12-14')).toBe('12月14日（月）– 20日（日）')
  })
  it('across months / years', () => {
    expect(formatWeekRange('2026-11-30')).toBe('11月30日（月）– 12月6日（日）')
    expect(formatWeekRange('2026-12-28')).toBe('12月28日（月）– 1月3日（日）')
  })
  it('short range', () => {
    expect(formatWeekShortRange('2026-12-14')).toBe('12/14〜12/20')
  })
})

describe('firstWeekOfMonth / monthJumpTargets', () => {
  it('first week is the week containing the first Thursday', () => {
    expect(firstWeekOfMonth(2027, 1)).toBe('2027-01-04')
    expect(firstWeekOfMonth(2026, 12)).toBe('2026-11-30')
    expect(firstWeekOfMonth(2026, 11)).toBe('2026-11-02')
    // 2026-10-01 is Thursday
    expect(firstWeekOfMonth(2026, 10)).toBe('2026-09-28')
  })
  it('jumps to previous / next month', () => {
    expect(monthJumpTargets('2026-12-14')).toEqual({
      prev: { label: '11月', weekStart: '2026-11-02' },
      next: { label: '1月', weekStart: '2027-01-04' },
    })
  })
  it('handles year boundary backwards', () => {
    const { prev, next } = monthJumpTargets('2027-01-11')
    expect(prev).toEqual({ label: '12月', weekStart: '2026-11-30' })
    expect(next).toEqual({ label: '2月', weekStart: '2027-02-01' })
  })
  it('jump target is labelled as 第1週 of that month', () => {
    const { prev, next } = monthJumpTargets('2026-12-14')
    expect(formatWeekTitle(prev.weekStart)).toBe('2026年11月 第1週')
    expect(formatWeekTitle(next.weekStart)).toBe('2027年1月 第1週')
  })
})

describe('date helpers', () => {
  it('shiftDays across year', () => {
    expect(shiftDays('2026-12-18', 28)).toBe('2027-01-15')
    expect(shiftDays('2027-01-01', -1)).toBe('2026-12-31')
  })
  it('formats', () => {
    expect(formatMonthDay('2026-12-18')).toBe('12/18')
    expect(formatYearMonthDay('2027-01-15')).toBe('2027/1/15')
    expect(toLocalDateString(new Date(2026, 11, 18, 23, 59))).toBe('2026-12-18')
  })
})

describe('duration / totals', () => {
  it('formatSlotDuration', () => {
    expect(formatSlotDuration(6)).toBe('3時間')
    expect(formatSlotDuration(7)).toBe('3時間30分')
    expect(formatSlotDuration(1)).toBe('30分')
  })
  it('formatHoursShort', () => {
    expect(formatHoursShort(6)).toBe('3h')
    expect(formatHoursShort(7)).toBe('3.5h')
    expect(formatHoursShort(0)).toBe('')
  })
  it('countOn', () => {
    expect(countOn(day([[18, 24]]))).toBe(6)
  })
  it('formatPatternTotal', () => {
    let week = createEmptyWeek()
    week = paintRect(week, [1], 18, 23, true) // 月 9-12
    week = paintRect(week, [1], 34, 41, true) // 月 17-21
    week = paintRect(week, [2], 18, 35, true) // 火 9-18
    expect(formatPatternTotal(week)).toBe('合計 16時間 / 週（月 7h・火 9h）')
    expect(formatPatternTotal(createEmptyWeek())).toBe('合計 0時間 / 週')
  })
  it('formatPatternTotal with half hours and Sunday last', () => {
    let week = createEmptyWeek()
    week = paintRect(week, [0], 18, 18, true)
    week = paintRect(week, [3], 26, 32, true)
    expect(formatPatternTotal(week)).toBe('合計 4時間 / 週（水 3.5h・日 0.5h）')
  })
})

describe('weekDiffItems', () => {
  it('builds the diff sentence parts in Mon..Sun / time order', () => {
    const empty = day([])
    const pattern = [day([[18, 24], [34, 42]]), day([[18, 36]]), empty, empty, empty, empty, empty]
    const desired = [day([[18, 24]]), day([[18, 36]]), day([[26, 33]]), empty, empty, empty, empty]
    const items = weekDiffItems(pattern, desired)
    expect(items.map(formatDiffItem)).toEqual(['月 17:00–21:00 をOFF', '水 13:00–16:30 を追加'])
  })
  it('sorts off/add within a day by start time and maps Sunday last', () => {
    const empty = day([])
    const pattern = [empty, empty, empty, empty, empty, empty, day([[30, 34]])]
    const desired = [empty, empty, empty, empty, empty, empty, day([[20, 22]])]
    expect(weekDiffItems(pattern, desired).map(formatDiffItem)).toEqual(['日 10:00–11:00 を追加', '日 15:00–17:00 をOFF'])
  })
  it('returns empty when identical', () => {
    const w = Array.from({ length: 7 }, () => day([[18, 24]]))
    expect(weekDiffItems(w, w)).toEqual([])
  })
})

describe('sameDay / stateRuns', () => {
  it('sameDay', () => {
    expect(sameDay(day([[1, 2]]), day([[1, 2]]))).toBe(true)
    expect(sameDay(day([[1, 2]]), day([[1, 3]]))).toBe(false)
  })
  it('stateRuns clips to range and skips', () => {
    const states = ['none', 'base', 'base', 'custom', 'none', 'off'] as const
    expect(stateRuns(states, 0, 6, 'none')).toEqual([
      { state: 'base', start: 1, end: 3 },
      { state: 'custom', start: 3, end: 4 },
      { state: 'off', start: 5, end: 6 },
    ])
    expect(stateRuns(states, 2, 4, 'none')).toEqual([
      { state: 'base', start: 2, end: 3 },
      { state: 'custom', start: 3, end: 4 },
    ])
  })
})
