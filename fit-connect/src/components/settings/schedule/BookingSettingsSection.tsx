'use client'

import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { Calendar, Lock } from 'lucide-react'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { cn } from '@/lib/utils'
import {
  BOOKING_BUFFER_MINUTES_OPTIONS,
  BOOKING_CANCEL_DEADLINE_HOURS_OPTIONS,
  BOOKING_SESSION_MINUTES_OPTIONS,
  DEFAULT_BOOKING_SETTINGS,
} from '@/lib/schedule/bookingSettings'
import {
  bookingWindowSentence,
  bufferLabel,
  bufferSentenceLead,
  bufferTimeline,
  cancelDeadlineLabel,
} from '@/lib/schedule/bookingView'
import { toLocalDateString } from '@/lib/schedule/weekView'
import { MessageBanner } from './parts'
import type { EditorMessage } from './useScheduleEditor'
import type { BookingSettings, UpdateBookingSettingsParams } from '@/types/trainer'

type EditableKey = keyof UpdateBookingSettingsParams

const ENDPOINT = '/api/trainers/booking-settings'

const sameEditable = (a: BookingSettings, b: BookingSettings) =>
  a.booking_session_minutes === b.booking_session_minutes &&
  a.booking_buffer_minutes === b.booking_buffer_minutes &&
  a.booking_cancel_deadline_hours === b.booking_cancel_deadline_hours

function SettingRow({ label, description, children }: { label: string; description: string; children: ReactNode }) {
  return (
    <div className="grid grid-cols-1 gap-3 border-t border-slate-200 py-5 first:border-t-0 first:pt-1 md:grid-cols-[240px_1fr] md:gap-6">
      <div>
        <div className="text-sm font-semibold text-slate-900">{label}</div>
        <div className="mt-1 text-[12.5px] leading-[1.6] text-slate-500">{description}</div>
      </div>
      <div className="min-w-0">{children}</div>
    </div>
  )
}

/** 予約設定（セッション長・バッファ・キャンセル期限・受付期間） */
export function BookingSettingsSection() {
  const [today] = useState(() => toLocalDateString(new Date()))
  const [saved, setSaved] = useState<BookingSettings | null>(null)
  const [form, setForm] = useState<BookingSettings>({ ...DEFAULT_BOOKING_SETTINGS })
  const [loadFailed, setLoadFailed] = useState(false)
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState<EditorMessage>(null)
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null)

  useEffect(() => {
    let cancelled = false
    fetch(ENDPOINT)
      .then(async (res) => {
        if (!res.ok) throw new Error(`HTTP ${res.status}`)
        const { data } = (await res.json()) as { data?: Partial<BookingSettings> }
        const merged = { ...DEFAULT_BOOKING_SETTINGS, ...(data ?? {}) }
        if (!cancelled) {
          setSaved(merged)
          setForm(merged)
        }
      })
      .catch((error) => {
        console.error('[BookingSettingsSection] 予約設定の取得に失敗しました:', error)
        if (!cancelled) setLoadFailed(true)
      })
    return () => {
      cancelled = true
      if (timer.current) clearTimeout(timer.current)
    }
  }, [])

  const dirty = saved !== null && !sameEditable(saved, form)
  const set = (key: EditableKey, value: number) => setForm((prev) => ({ ...prev, [key]: value }))

  const handleSave = async () => {
    setSaving(true)
    setMessage(null)
    try {
      const res = await fetch(ENDPOINT, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          booking_session_minutes: form.booking_session_minutes,
          booking_buffer_minutes: form.booking_buffer_minutes,
          booking_cancel_deadline_hours: form.booking_cancel_deadline_hours,
        }),
      })
      if (!res.ok) throw new Error(`HTTP ${res.status}`)
      const { data } = (await res.json()) as { data?: Partial<BookingSettings> }
      const next = { ...form, ...(data ?? {}) }
      setSaved(next)
      setForm(next)
      setMessage({ type: 'success', text: '予約設定を保存しました' })
      if (timer.current) clearTimeout(timer.current)
      timer.current = setTimeout(() => setMessage(null), 3000)
    } catch (error) {
      console.error('[BookingSettingsSection] 予約設定の保存に失敗しました:', error)
      setMessage({ type: 'error', text: '保存に失敗しました。再度お試しください。' })
    } finally {
      setSaving(false)
    }
  }

  const timeline = useMemo(
    () => bufferTimeline(form.booking_session_minutes, form.booking_buffer_minutes),
    [form.booking_session_minutes, form.booking_buffer_minutes]
  )
  const hasBuffer = form.booking_buffer_minutes > 0
  const disabled = saved === null || saving

  return (
    <Card>
      <CardHeader className="flex flex-row items-start justify-between gap-4 space-y-0">
        <div>
          <CardTitle className="flex items-center gap-2">
            <Calendar className="h-5 w-5" aria-hidden />
            予約設定
          </CardTitle>
          <p className="mt-1.5 text-sm text-gray-500">
            クライアントが予約するときのルール。対応スケジュールの時間帯の中に、この単位で予約枠ができます。
          </p>
        </div>
        <Button
          type="button"
          className="cursor-pointer bg-slate-900 text-slate-50 hover:bg-slate-800 focus-visible:ring-2 focus-visible:ring-[#17685D] focus-visible:ring-offset-1"
          disabled={!dirty || saving}
          onClick={() => void handleSave()}
        >
          {saving ? '保存中...' : '保存'}
        </Button>
      </CardHeader>
      <CardContent>
        {loadFailed && (
          <div className="mb-3">
            <MessageBanner message={{ type: 'error', text: '予約設定を読み込めませんでした。再読み込みしてください。' }} />
          </div>
        )}

        <SettingRow
          label="セッション長（1コマ）"
          description="予約の単位です。クライアントは開始時刻とコマ数を選びます（60分なら 2コマ＝2時間）。"
        >
          <div role="radiogroup" aria-label="セッション長" className="inline-flex gap-0.5 rounded-lg bg-slate-100 p-[3px]">
            {BOOKING_SESSION_MINUTES_OPTIONS.map((minutes) => {
              const on = form.booking_session_minutes === minutes
              return (
                <button
                  key={minutes}
                  type="button"
                  role="radio"
                  aria-checked={on}
                  disabled={disabled}
                  onClick={() => set('booking_session_minutes', minutes)}
                  className={cn(
                    'cursor-pointer rounded-md px-3.5 py-[5px] text-[13px] tabular-nums transition-colors duration-150 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#17685D] disabled:cursor-not-allowed',
                    on
                      ? 'bg-white font-semibold text-slate-900 shadow-[0_1px_2px_rgba(15,23,42,0.12)]'
                      : 'font-medium text-slate-500 hover:text-slate-900'
                  )}
                >
                  {minutes}分
                </button>
              )
            })}
          </div>
        </SettingRow>

        <SettingRow
          label="バッファ（準備時間）"
          description="セッションが終わった後に挟む時間。この間は次の予約が入りません。"
        >
          <div className="flex items-center gap-2.5">
            <Select
              value={String(form.booking_buffer_minutes)}
              onValueChange={(v) => set('booking_buffer_minutes', Number(v))}
              disabled={disabled}
            >
              <SelectTrigger className="h-8 w-[120px] cursor-pointer bg-white text-[13px]" aria-label="バッファ">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {BOOKING_BUFFER_MINUTES_OPTIONS.map((m) => (
                  <SelectItem key={m} value={String(m)}>
                    {bufferLabel(m)}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            <span className="text-xs text-slate-500">なし / 5 / 10 / 15 / 30分</span>
          </div>

          <div className="mt-4 rounded-lg border border-slate-200 bg-slate-50 px-4 pb-3 pt-3.5">
            <div className="flex h-10" aria-hidden>
              <div
                className="flex items-center overflow-hidden whitespace-nowrap rounded-l-[5px] border-l-[3px] border-[#17685D] bg-[#DCEEEA] pl-2 text-xs font-bold text-[#0F4A42] transition-[width] duration-200"
                style={{ width: `${timeline.sessionWidth}%` }}
              >
                セッション {form.booking_session_minutes}分
              </div>
              {hasBuffer && (
                <div
                  className="flex items-center justify-center overflow-hidden whitespace-nowrap border border-slate-300 bg-[repeating-linear-gradient(135deg,#E2E8F0_0_4px,#F8FAFC_4px_8px)] text-[11px] font-bold text-slate-600 transition-[width] duration-200"
                  style={{ width: `${timeline.bufferWidth}%` }}
                >
                  {form.booking_buffer_minutes}分
                </div>
              )}
              <div
                className={cn(
                  'flex items-center overflow-hidden whitespace-nowrap rounded-r-[5px] border-[1.5px] border-dashed border-[#17685D] bg-white pl-2 text-xs font-semibold text-[#0F4A42] transition-[width] duration-200',
                  !hasBuffer && 'border-l-0'
                )}
                style={{ width: `${timeline.nextWidth}%` }}
              >
                次の予約はここから
              </div>
            </div>
            <div className="relative mt-1 h-[18px] text-[11.5px] tabular-nums text-slate-500" aria-hidden>
              {timeline.ticks.map((tick) => (
                <span
                  key={`${tick.label}-${tick.position}`}
                  className={cn(
                    'absolute whitespace-nowrap',
                    tick.align === 'center' && '-translate-x-1/2',
                    tick.align === 'end' && '-translate-x-full pr-1',
                    tick.align === 'start' && tick.position > 0 && 'pl-1',
                    tick.emphasis && 'font-bold text-[#0F4A42]'
                  )}
                  style={{ left: `${tick.position}%` }}
                >
                  {tick.label}
                </span>
              ))}
            </div>
            <p className="mt-1.5 text-[12.5px] text-slate-700">
              {bufferSentenceLead(form.booking_session_minutes, form.booking_buffer_minutes)}
              <b className="font-semibold">
                {timeline.firstRange} の次は {timeline.nextStart} 開始
              </b>
              になります。
            </p>
          </div>
        </SettingRow>

        <SettingRow label="キャンセル期限" description="クライアントがアプリからキャンセルできる期限です。変更できます。">
          <div className="flex flex-wrap items-center gap-2.5">
            <Select
              value={String(form.booking_cancel_deadline_hours)}
              onValueChange={(v) => set('booking_cancel_deadline_hours', Number(v))}
              disabled={disabled}
            >
              <SelectTrigger className="h-8 w-[196px] cursor-pointer bg-white text-[13px]" aria-label="キャンセル期限">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {BOOKING_CANCEL_DEADLINE_HOURS_OPTIONS.map((h) => (
                  <SelectItem key={h} value={String(h)}>
                    {cancelDeadlineLabel(h)}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            {form.booking_cancel_deadline_hours === DEFAULT_BOOKING_SETTINGS.booking_cancel_deadline_hours && (
              <span className="rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-semibold text-slate-500">既定</span>
            )}
            <span className="text-xs text-slate-500">12 / 24 / 48 / 72時間前</span>
          </div>
        </SettingRow>

        <SettingRow label="予約受付期間" description="クライアントが予約できる先の範囲です。">
          <div className="inline-flex items-center gap-2 text-sm font-semibold text-slate-900">
            {form.booking_window_weeks}週間先まで
            <span className="inline-flex items-center gap-1 rounded-full bg-slate-100 px-2 py-0.5 text-[11px] font-semibold text-slate-500">
              <Lock className="h-3 w-3" aria-hidden />
              固定
            </span>
          </div>
          <div className="mt-1 text-[12.5px] text-slate-500">
            {bookingWindowSentence(today, form.booking_window_weeks)}
          </div>
        </SettingRow>

        <MessageBanner message={message} />
      </CardContent>
    </Card>
  )
}
