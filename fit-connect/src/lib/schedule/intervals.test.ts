import { describe, it, expect } from 'vitest'
import {
  parseTimeToMinutes,
  minutesToTime,
  mergeIntervals,
  normalizeScheduleInput,
} from '@/lib/schedule/intervals'

const item = (
  day_of_week: number,
  start_time: string,
  end_time: string,
  is_available = true
) => ({ day_of_week, start_time, end_time, is_available })

const row = (day_of_week: number, start_time: string, end_time: string) => ({
  day_of_week,
  start_time,
  end_time,
  is_available: true,
})

describe('parseTimeToMinutes', () => {
  it.each([
    ['00:00', 0],
    ['09:00', 540],
    ['09:30', 570],
    ['09:30:00', 570],
    ['23:30', 1410],
    ['24:00', 1440],
    ['24:00:00', 1440],
  ])('%s → %d', (input, expected) => {
    expect(parseTimeToMinutes(input)).toBe(expected)
  })

  it.each([
    ['9:00'], // 2桁でない
    ['09:15'], // 30分刻みでない
    ['09:00:30'], // 秒が 00 でない
    ['24:30'], // 24:00 超
    ['25:00'],
    ['09:60'],
    ['09-00'],
    [''],
    ['09:00:00:00'],
    ['T09:00'],
  ])('%s は null', (input) => {
    expect(parseTimeToMinutes(input)).toBeNull()
  })

  it('文字列以外は null', () => {
    expect(parseTimeToMinutes(540)).toBeNull()
    expect(parseTimeToMinutes(null)).toBeNull()
    expect(parseTimeToMinutes(undefined)).toBeNull()
  })
})

describe('minutesToTime', () => {
  it('HH:MM:00 に整形する', () => {
    expect(minutesToTime(0)).toBe('00:00:00')
    expect(minutesToTime(570)).toBe('09:30:00')
    expect(minutesToTime(1410)).toBe('23:30:00')
  })

  it('1440 は 24:00:00', () => {
    expect(minutesToTime(1440)).toBe('24:00:00')
  })
})

describe('mergeIntervals', () => {
  it('重なり・接する区間を結合し、離れた区間は残す', () => {
    expect(
      mergeIntervals([
        { start: 780, end: 840 },
        { start: 540, end: 720 },
        { start: 720, end: 780 },
        { start: 900, end: 960 },
      ])
    ).toEqual([
      { start: 540, end: 840 },
      { start: 900, end: 960 },
    ])
  })

  it('包含される区間は吸収される', () => {
    expect(
      mergeIntervals([
        { start: 540, end: 1080 },
        { start: 600, end: 660 },
      ])
    ).toEqual([{ start: 540, end: 1080 }])
  })

  it('入力配列を破壊しない', () => {
    const input = [
      { start: 600, end: 700 },
      { start: 540, end: 620 },
    ]
    const copy = JSON.parse(JSON.stringify(input))
    mergeIntervals(input)
    expect(input).toEqual(copy)
  })

  it('空配列は空配列', () => {
    expect(mergeIntervals([])).toEqual([])
  })
})

describe('normalizeScheduleInput', () => {
  it('空配列は ok + 行なし', () => {
    expect(normalizeScheduleInput([])).toEqual({ ok: true, rows: [] })
  })

  it('配列でなければエラー', () => {
    for (const input of [null, undefined, {}, 'x', 1]) {
      const r = normalizeScheduleInput(input)
      expect(r.ok).toBe(false)
    }
  })

  it('HH:MM を HH:MM:00 に正規化する', () => {
    expect(normalizeScheduleInput([item(1, '09:00', '18:00')])).toEqual({
      ok: true,
      rows: [row(1, '09:00:00', '18:00:00')],
    })
  })

  it('24:00 終了を許容する', () => {
    expect(normalizeScheduleInput([item(6, '22:00:00', '24:00')])).toEqual({
      ok: true,
      rows: [row(6, '22:00:00', '24:00:00')],
    })
  })

  it('1曜日に複数区間を持てる', () => {
    expect(
      normalizeScheduleInput([
        item(2, '14:00', '18:00'),
        item(2, '09:00', '12:00'),
      ])
    ).toEqual({
      ok: true,
      rows: [row(2, '09:00:00', '12:00:00'), row(2, '14:00:00', '18:00:00')],
    })
  })

  it('接する区間は結合する（9:00-12:00 + 12:00-13:00 → 9:00-13:00）', () => {
    expect(
      normalizeScheduleInput([
        item(1, '09:00', '12:00'),
        item(1, '12:00', '13:00'),
      ])
    ).toEqual({ ok: true, rows: [row(1, '09:00:00', '13:00:00')] })
  })

  it('重なる区間は結合する', () => {
    expect(
      normalizeScheduleInput([
        item(1, '10:00', '15:00'),
        item(1, '09:00', '11:00'),
        item(1, '14:30', '16:00'),
      ])
    ).toEqual({ ok: true, rows: [row(1, '09:00:00', '16:00:00')] })
  })

  it('別曜日の区間は結合しない', () => {
    expect(
      normalizeScheduleInput([
        item(2, '09:00', '12:00'),
        item(1, '12:00', '13:00'),
      ])
    ).toEqual({
      ok: true,
      rows: [row(1, '12:00:00', '13:00:00'), row(2, '09:00:00', '12:00:00')],
    })
  })

  it('day_of_week → start_time 昇順で返す', () => {
    const r = normalizeScheduleInput([
      item(6, '10:00', '11:00'),
      item(0, '15:00', '16:00'),
      item(0, '08:00', '09:00'),
      item(3, '00:00', '24:00'),
    ])
    expect(r).toEqual({
      ok: true,
      rows: [
        row(0, '08:00:00', '09:00:00'),
        row(0, '15:00:00', '16:00:00'),
        row(3, '00:00:00', '24:00:00'),
        row(6, '10:00:00', '11:00:00'),
      ],
    })
  })

  it('is_available=false の項目は捨てる（時刻は検証しない）', () => {
    expect(
      normalizeScheduleInput([
        item(0, '', '', false),
        item(1, '09:00', '18:00'),
        item(2, '09:15', '08:00', false),
      ])
    ).toEqual({ ok: true, rows: [row(1, '09:00:00', '18:00:00')] })
  })

  it('旧クライアント形式（7曜日1件ずつ、休業日含む）を受け付ける', () => {
    const legacy = [0, 1, 2, 3, 4, 5, 6].map((d) =>
      item(d, '09:00:00', '18:00:00', d !== 0 && d !== 6)
    )
    const r = normalizeScheduleInput(legacy)
    expect(r.ok).toBe(true)
    if (r.ok) {
      expect(r.rows.map((x) => x.day_of_week)).toEqual([1, 2, 3, 4, 5])
    }
  })

  it('is_available=false でも時刻が文字列でなければエラー', () => {
    const r = normalizeScheduleInput([
      { day_of_week: 0, start_time: null, end_time: null, is_available: false },
    ])
    expect(r).toEqual({ ok: false, error: expect.stringContaining('schedules[0]') })
  })

  it.each([
    ['day_of_week が範囲外', { ...item(7, '09:00', '10:00') }],
    ['day_of_week が負', { ...item(-1, '09:00', '10:00') }],
    ['day_of_week が小数', { ...item(1.5, '09:00', '10:00') }],
    ['day_of_week が文字列', { ...item(1, '09:00', '10:00'), day_of_week: '1' }],
    ['is_available が欠落', { day_of_week: 1, start_time: '09:00', end_time: '10:00' }],
    ['is_available が文字列', { ...item(1, '09:00', '10:00'), is_available: 'true' }],
    ['start_time が30分刻みでない', item(1, '09:15', '10:00')],
    ['end_time が30分刻みでない', item(1, '09:00', '10:45')],
    ['start_time の秒が 00 でない', item(1, '09:00:10', '10:00')],
    ['end_time が 24:00 超', item(1, '23:00', '24:30')],
    ['start_time 形式不正', item(1, '9:00', '10:00')],
    ['start == end', item(1, '10:00', '10:00')],
    ['start > end', item(1, '11:00', '10:00')],
    ['start が 24:00（end を超えられない）', item(1, '24:00', '24:00')],
  ])('%s はエラー（項目番号を含む）', (_label, bad) => {
    const r = normalizeScheduleInput([item(0, '09:00', '10:00'), bad])
    expect(r.ok).toBe(false)
    if (!r.ok) expect(r.error).toContain('schedules[1]')
  })

  it('オブジェクトでない項目はエラー', () => {
    for (const bad of [null, 1, 'x', []]) {
      const r = normalizeScheduleInput([bad])
      expect(r).toEqual({ ok: false, error: expect.stringContaining('schedules[0]') })
    }
  })

  it('余分なキーは出力に含めない', () => {
    const r = normalizeScheduleInput([
      { ...item(1, '09:00', '10:00'), id: 'x', trainer_id: 'evil' },
    ])
    expect(r).toEqual({ ok: true, rows: [row(1, '09:00:00', '10:00:00')] })
  })
})
