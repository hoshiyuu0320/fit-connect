/**
 * 対応スケジュール（基本パターン・週ごとの個別設定）の API 呼び出し。
 * 失敗時は Error を投げる（呼び出し側でメッセージ表示）。
 */

import type { ExceptionKind } from '@/lib/schedule/exceptions'
import type { ScheduleIntervalPayload, ScheduleRowInput } from '@/lib/schedule/grid'

export type ScheduleExceptionRow = {
  id: string
  exception_date: string
  start_time: string | null
  end_time: string | null
  kind: ExceptionKind
}

export type WeekDayPayload = {
  date: string
  intervals: Array<{ start_time: string; end_time: string }>
}

async function requestJson<T>(input: string, init?: RequestInit): Promise<T> {
  const res = await fetch(input, init)
  if (!res.ok) {
    console.error('[ScheduleSection] API 呼び出しに失敗しました:', init?.method ?? 'GET', input, res.status)
    throw new Error(`HTTP ${res.status}`)
  }
  return (await res.json()) as T
}

export async function fetchPattern(): Promise<ScheduleRowInput[]> {
  const { data } = await requestJson<{ data?: ScheduleRowInput[] }>('/api/trainer-schedules')
  return data ?? []
}

export async function savePattern(schedules: ScheduleIntervalPayload[]): Promise<void> {
  await requestJson('/api/trainer-schedules', {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ schedules }),
  })
}

export async function fetchExceptions(from: string, to: string): Promise<ScheduleExceptionRow[]> {
  const params = new URLSearchParams({ from, to })
  const { data } = await requestJson<{ data?: ScheduleExceptionRow[] }>(
    `/api/trainer-schedule-exceptions?${params.toString()}`
  )
  return data ?? []
}

export async function saveWeek(body: {
  week_start: string
  days: WeekDayPayload[]
  apply_to_pattern: boolean
}): Promise<{ schedules?: ScheduleRowInput[]; exceptions?: ScheduleExceptionRow[] }> {
  const { data } = await requestJson<{
    data?: { schedules?: ScheduleRowInput[]; exceptions?: ScheduleExceptionRow[] }
  }>('/api/trainer-schedule-exceptions/week', {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  return data ?? {}
}

export async function resetWeek(weekStart: string): Promise<void> {
  const params = new URLSearchParams({ week_start: weekStart })
  await requestJson(`/api/trainer-schedule-exceptions/week?${params.toString()}`, { method: 'DELETE' })
}
