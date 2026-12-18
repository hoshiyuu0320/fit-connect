import { describe, expect, it } from 'vitest'
import {
  addDays,
  classifyDay,
  dayOfWeekOfDate,
  diffDayAgainstPattern,
  diffToExceptionRows,
  isValidDateString,
  mondayOf,
  resolveDayEffective,
  weekDates,
  type ExceptionRowInput,
} from './exceptions'
import { SLOTS_PER_DAY } from './grid'

/** [start, end) のコマ範囲を ON にした 48 コマ */
const day = (...ranges: Array<[number, number]>): boolean[] => {
  const d = Array<boolean>(SLOTS_PER_DAY).fill(false)
  for (const [s, e] of ranges) for (let i = s; i < e; i++) d[i] = true
  return d
}
const EMPTY = day()
const FULL = day([0, 48])

const off = (start: string | null, end: string | null): ExceptionRowInput => ({
  exception_date: '2027-01-04',
  start_time: start,
  end_time: end,
  kind: 'off',
})
const custom = (start: string, end: string): ExceptionRowInput => ({
  exception_date: '2027-01-04',
  start_time: start,
  end_time: end,
  kind: 'custom',
})

describe('resolveDayEffective', () => {
  it('例外が無ければ基本パターンのまま（48 コマに揃える）', () => {
    const pattern = day([18, 24])
    expect(resolveDayEffective(pattern, [])).toEqual(pattern)
    expect(resolveDayEffective([true, false], [])).toEqual(day([0, 1]))
  })

  it('入力の配列を書き換えない', () => {
    const pattern = day([18, 24])
    const copy = [...pattern]
    resolveDayEffective(pattern, [off('09:00', '10:00')])
    expect(pattern).toEqual(copy)
  })

  it('時間帯の off はその時間帯だけ消す', () => {
    expect(resolveDayEffective(day([18, 36]), [off('10:00', '12:00')])).toEqual(
      day([18, 20], [24, 36])
    )
  })

  it('custom は基本パターンに無い時間帯を足す（24:00 終端も可）', () => {
    expect(resolveDayEffective(day([18, 24]), [custom('20:00:00', '24:00:00')])).toEqual(
      day([18, 24], [40, 48])
    )
  })

  it('off と custom が重なると custom が勝つ', () => {
    expect(
      resolveDayEffective(day([18, 24]), [off('09:00', '12:00'), custom('10:00', '11:00')])
    ).toEqual(day([20, 22]))
  })

  it('終日の off は custom を含めて丸ごと消す', () => {
    expect(resolveDayEffective(FULL, [off(null, null)])).toEqual(EMPTY)
    expect(resolveDayEffective(day([18, 24]), [custom('20:00', '22:00'), off(null, null)])).toEqual(
      EMPTY
    )
  })

  it('30 分に揃っていない時刻は外側へ丸める（rowsToSlots と同じ）', () => {
    expect(resolveDayEffective(EMPTY, [custom('09:15', '10:10')])).toEqual(day([18, 21]))
    expect(resolveDayEffective(FULL, [off('09:15', '09:45')])).toEqual(day([0, 18], [20, 48]))
  })

  it('不正な時刻・終日の custom は無視する', () => {
    const pattern = day([18, 24])
    expect(
      resolveDayEffective(pattern, [
        off('xx', '10:00'),
        off('12:00', '10:00'),
        { exception_date: '2027-01-04', start_time: null, end_time: null, kind: 'custom' },
        { exception_date: '2027-01-04', start_time: '10:00', end_time: null, kind: 'off' },
      ])
    ).toEqual(pattern)
  })
})

describe('classifyDay', () => {
  it('desired と pattern の組で 4 状態に分ける', () => {
    const pattern = day([0, 2])
    const desired = day([1, 3])
    const states = classifyDay(pattern, desired)
    expect(states).toHaveLength(SLOTS_PER_DAY)
    expect(states.slice(0, 4)).toEqual(['off', 'base', 'custom', 'none'])
    expect(states.slice(4).every((s) => s === 'none')).toBe(true)
  })
})

describe('diffDayAgainstPattern', () => {
  it('同じなら何も書かない', () => {
    const pattern = day([18, 24], [30, 40])
    expect(diffDayAgainstPattern(pattern, pattern)).toEqual({ off: [], custom: [] })
  })

  it('消した区間は off、足した区間は custom（連続は 1 つにまとめる）', () => {
    const pattern = day([18, 24])
    const desired = day([20, 22], [30, 34])
    expect(diffDayAgainstPattern(pattern, desired)).toEqual({
      off: [
        [18, 20],
        [22, 24],
      ],
      custom: [[30, 34]],
    })
  })

  it('全部消すと基本の区間がそのまま off になる', () => {
    expect(diffDayAgainstPattern(day([18, 24], [26, 30]), EMPTY)).toEqual({
      off: [
        [18, 24],
        [26, 30],
      ],
      custom: [],
    })
  })

  it('基本パターンが空の日は全部 custom', () => {
    expect(diffDayAgainstPattern(EMPTY, day([0, 48]))).toEqual({ off: [], custom: [[0, 48]] })
  })
})

describe('diffToExceptionRows', () => {
  it('コマ範囲を時刻の行にする（48 → 24:00:00）', () => {
    expect(
      diffToExceptionRows('2027-01-04', {
        off: [[18, 20]],
        custom: [[40, 48]],
      })
    ).toEqual([
      { exception_date: '2027-01-04', start_time: '09:00:00', end_time: '10:00:00', kind: 'off' },
      { exception_date: '2027-01-04', start_time: '20:00:00', end_time: '24:00:00', kind: 'custom' },
    ])
  })
})

describe('round trip: resolve(pattern, diff → rows) === desired', () => {
  const cases: Array<[string, boolean[], boolean[]]> = [
    ['同じ', day([18, 36]), day([18, 36])],
    ['空 → 空', EMPTY, EMPTY],
    ['空 → 全日', EMPTY, FULL],
    ['全日 → 空', FULL, EMPTY],
    ['一部を消す', day([18, 36]), day([18, 24], [26, 36])],
    ['足すだけ', day([18, 24]), day([18, 24], [40, 48])],
    ['ずらす', day([18, 24]), day([20, 28])],
    ['先頭と末尾', day([1, 47]), day([0, 1], [47, 48])],
    ['交互', day([0, 48]), Array.from({ length: SLOTS_PER_DAY }, (_, i) => i % 2 === 0)],
    [
      '交互の逆',
      Array.from({ length: SLOTS_PER_DAY }, (_, i) => i % 2 === 0),
      Array.from({ length: SLOTS_PER_DAY }, (_, i) => i % 2 === 1),
    ],
  ]

  it.each(cases)('%s', (_name, pattern, desired) => {
    const rows = diffToExceptionRows('2027-01-04', diffDayAgainstPattern(pattern, desired))
    expect(resolveDayEffective(pattern, rows)).toEqual(desired)
  })

  it('疑似乱数の 200 通り', () => {
    let seed = 148
    const rand = () => {
      seed = (seed * 1103515245 + 12345) % 2147483648
      return seed / 2147483648
    }
    for (let n = 0; n < 200; n++) {
      const pattern = Array.from({ length: SLOTS_PER_DAY }, () => rand() < 0.4)
      const desired = Array.from({ length: SLOTS_PER_DAY }, () => rand() < 0.5)
      const rows = diffToExceptionRows('2027-01-04', diffDayAgainstPattern(pattern, desired))
      expect(resolveDayEffective(pattern, rows)).toEqual(desired)
    }
  })
})

describe('isValidDateString', () => {
  it.each(['2027-01-04', '2024-02-29', '2026-12-31', '2000-02-29'])('%s は正しい', (v) => {
    expect(isValidDateString(v)).toBe(true)
  })
  it.each([
    '2027-1-4',
    '2027-02-30',
    '2025-02-29',
    '1900-02-29',
    '2027-13-01',
    '2027-00-10',
    '2027-01-00',
    '2027-01-32',
    '2027/01/04',
    '2027-01-04T00:00:00Z',
    ' 2027-01-04',
    '',
    null,
    undefined,
    20270104,
  ])('%j は不正', (v) => {
    expect(isValidDateString(v)).toBe(false)
  })
})

describe('dayOfWeekOfDate', () => {
  it.each([
    ['1970-01-01', 4],
    ['2026-12-18', 5],
    ['2027-01-03', 0],
    ['2027-01-04', 1],
    ['2024-02-29', 4],
    ['2000-01-01', 6],
  ])('%s → %i', (date, dow) => {
    expect(dayOfWeekOfDate(date)).toBe(dow)
  })
  it('不正な日付は RangeError', () => {
    expect(() => dayOfWeekOfDate('2027-02-30')).toThrow(RangeError)
  })
})

describe('addDays', () => {
  it.each([
    ['2027-01-04', 1, '2027-01-05'],
    ['2026-12-31', 1, '2027-01-01'],
    ['2027-01-01', -1, '2026-12-31'],
    ['2024-02-28', 1, '2024-02-29'],
    ['2024-02-29', 1, '2024-03-01'],
    ['2025-02-28', 1, '2025-03-01'],
    ['2027-03-31', 1, '2027-04-01'],
    ['2027-01-04', 0, '2027-01-04'],
    ['2027-01-04', 365, '2028-01-04'],
  ])('%s + %i = %s', (date, n, expected) => {
    expect(addDays(date, n)).toBe(expected)
  })
})

describe('mondayOf', () => {
  it.each([
    ['2027-01-04', '2027-01-04'], // 月
    ['2027-01-06', '2027-01-04'], // 水
    ['2027-01-10', '2027-01-04'], // 日 → 前の月曜
    ['2027-01-01', '2026-12-28'], // 年をまたぐ
    ['2027-01-03', '2026-12-28'],
    ['2027-03-01', '2027-03-01'],
    ['2027-03-07', '2027-03-01'],
    ['2024-03-02', '2024-02-26'], // うるう年の月をまたぐ
  ])('%s → %s', (date, expected) => {
    expect(mondayOf(date)).toBe(expected)
  })

  it('Date はローカルの年月日で数える', () => {
    expect(mondayOf(new Date(2027, 0, 10, 23, 59))).toBe('2027-01-04')
    expect(mondayOf(new Date(2027, 0, 11, 0, 0))).toBe('2027-01-11')
    expect(mondayOf(new Date(2027, 0, 1, 0, 30))).toBe('2026-12-28')
  })

  it('不正な値は RangeError', () => {
    expect(() => mondayOf('2027-02-30')).toThrow(RangeError)
    expect(() => mondayOf(new Date('invalid'))).toThrow(RangeError)
  })
})

describe('weekDates', () => {
  it('月〜日の 7 日', () => {
    expect(weekDates('2027-01-04')).toEqual([
      '2027-01-04',
      '2027-01-05',
      '2027-01-06',
      '2027-01-07',
      '2027-01-08',
      '2027-01-09',
      '2027-01-10',
    ])
  })
  it('月と年をまたぐ', () => {
    expect(weekDates('2026-12-28')).toEqual([
      '2026-12-28',
      '2026-12-29',
      '2026-12-30',
      '2026-12-31',
      '2027-01-01',
      '2027-01-02',
      '2027-01-03',
    ])
    expect(weekDates('2024-02-26').slice(3, 5)).toEqual(['2024-02-29', '2024-03-01'])
  })
  it('曜日の並びは 1,2,3,4,5,6,0', () => {
    expect(weekDates('2027-01-04').map(dayOfWeekOfDate)).toEqual([1, 2, 3, 4, 5, 6, 0])
  })
})
