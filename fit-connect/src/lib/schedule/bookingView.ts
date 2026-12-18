/**
 * 予約設定カード（セッション長・バッファ・キャンセル期限・受付期間）の表示用の純粋関数群。
 */

import { formatMonthDay, formatYearMonthDay, shiftDays } from './weekView'

/** 分（0:00 起点）を「9:00」「10:15」に */
export function minutesToLabel(minutes: number): string {
  return `${Math.floor(minutes / 60)}:${String(minutes % 60).padStart(2, '0')}`
}

export type BufferTimeline = {
  /** 各区間の幅（%）。合計 90%（右側に余白を残す） */
  sessionWidth: number
  bufferWidth: number
  nextWidth: number
  ticks: Array<{ label: string; position: number; emphasis: boolean; align: 'start' | 'center' | 'end' }>
  /** 「9:00–10:00」 */
  firstRange: string
  /** 次の予約の開始「10:15」 */
  nextStart: string
}

const TIMELINE_SPAN = 90

/** バッファ説明図の寸法とラベル（開始 9:00 固定） */
export function bufferTimeline(sessionMinutes: number, bufferMinutes: number, startMinutes = 9 * 60): BufferTimeline {
  const unit = TIMELINE_SPAN / (sessionMinutes * 2 + bufferMinutes)
  const sessionEnd = startMinutes + sessionMinutes
  const nextStart = sessionEnd + bufferMinutes
  const nextEnd = nextStart + sessionMinutes
  const ticks: BufferTimeline['ticks'] = [{ label: minutesToLabel(startMinutes), position: 0, emphasis: false, align: 'start' }]
  if (bufferMinutes > 0) {
    ticks.push({ label: minutesToLabel(sessionEnd), position: sessionMinutes * unit, emphasis: false, align: 'end' })
    ticks.push({ label: minutesToLabel(nextStart), position: (sessionMinutes + bufferMinutes) * unit, emphasis: true, align: 'start' })
  } else {
    ticks.push({ label: minutesToLabel(sessionEnd), position: sessionMinutes * unit, emphasis: true, align: 'center' })
  }
  ticks.push({ label: minutesToLabel(nextEnd), position: TIMELINE_SPAN, emphasis: false, align: 'center' })
  return {
    sessionWidth: sessionMinutes * unit,
    bufferWidth: bufferMinutes * unit,
    nextWidth: sessionMinutes * unit,
    ticks,
    firstRange: `${minutesToLabel(startMinutes)}–${minutesToLabel(sessionEnd)}`,
    nextStart: minutesToLabel(nextStart),
  }
}

/** 説明文の前半（強調しない部分）: 「60分＋バッファ15分のため、」/「60分・バッファなしのため、」 */
export function bufferSentenceLead(sessionMinutes: number, bufferMinutes: number): string {
  return bufferMinutes > 0
    ? `${sessionMinutes}分＋バッファ${bufferMinutes}分のため、`
    : `${sessionMinutes}分・バッファなしのため、`
}

/** 「予約開始の24時間前まで」 */
export function cancelDeadlineLabel(hours: number): string {
  return `予約開始の${hours}時間前まで`
}

/** 「なし」/「15分」 */
export function bufferLabel(minutes: number): string {
  return minutes === 0 ? 'なし' : `${minutes}分`
}

/** 「今日（12/18）から 2027/1/15 までの枠がクライアントに表示されます。」 */
export function bookingWindowSentence(today: string, weeks: number): string {
  const end = shiftDays(today, weeks * 7)
  return `今日（${formatMonthDay(today)}）から ${formatYearMonthDay(end)} までの枠がクライアントに表示されます。`
}
