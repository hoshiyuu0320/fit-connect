import { describe, expect, it } from 'vitest'
import {
  bookingWindowSentence,
  bufferLabel,
  bufferSentenceLead,
  bufferTimeline,
  cancelDeadlineLabel,
  minutesToLabel,
} from './bookingView'

describe('bufferTimeline', () => {
  it('60 min + 15 min buffer (mock proportions)', () => {
    const t = bufferTimeline(60, 15)
    expect(t.sessionWidth).toBeCloseTo(40)
    expect(t.bufferWidth).toBeCloseTo(10)
    expect(t.nextWidth).toBeCloseTo(40)
    expect(t.firstRange).toBe('9:00–10:00')
    expect(t.nextStart).toBe('10:15')
    expect(t.ticks.map((x) => x.label)).toEqual(['9:00', '10:00', '10:15', '11:15'])
    expect(t.ticks.filter((x) => x.emphasis).map((x) => x.label)).toEqual(['10:15'])
  })
  it('no buffer has three ticks and emphasizes the session end', () => {
    const t = bufferTimeline(90, 0)
    expect(t.bufferWidth).toBe(0)
    expect(t.firstRange).toBe('9:00–10:30')
    expect(t.nextStart).toBe('10:30')
    expect(t.ticks.map((x) => x.label)).toEqual(['9:00', '10:30', '12:00'])
    expect(t.ticks[1].emphasis).toBe(true)
  })
})

describe('labels', () => {
  it('minutesToLabel', () => {
    expect(minutesToLabel(615)).toBe('10:15')
    expect(minutesToLabel(540)).toBe('9:00')
  })
  it('bufferSentenceLead', () => {
    expect(bufferSentenceLead(60, 15)).toBe('60分＋バッファ15分のため、')
    expect(bufferSentenceLead(45, 0)).toBe('45分・バッファなしのため、')
  })
  it('cancel / buffer labels', () => {
    expect(cancelDeadlineLabel(24)).toBe('予約開始の24時間前まで')
    expect(bufferLabel(0)).toBe('なし')
    expect(bufferLabel(10)).toBe('10分')
  })
  it('bookingWindowSentence crosses year', () => {
    expect(bookingWindowSentence('2026-12-18', 4)).toBe(
      '今日（12/18）から 2027/1/15 までの枠がクライアントに表示されます。'
    )
  })
})
