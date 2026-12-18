'use client'

import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import {
  DISPLAY_DAY_ORDER,
  createEmptyWeek,
  dayToRanges,
  rowsToSlots,
  slotToTime,
  slotsToIntervals,
  type WeekSlots,
} from '@/lib/schedule/grid'
import { classifyDay, mondayOf, resolveDayEffective, weekDates, type SlotState } from '@/lib/schedule/exceptions'
import { sameDay, shiftDays, toLocalDateString } from '@/lib/schedule/weekView'
import {
  fetchExceptions,
  fetchPattern,
  resetWeek as resetWeekApi,
  savePattern as savePatternApi,
  saveWeek as saveWeekApi,
  type ScheduleExceptionRow,
} from './scheduleApi'

export type EditorMode = 'week' | 'pattern'
export type EditorMessage = { type: 'success' | 'error'; text: string } | null

/** 表示順（月〜日）の列インデックスの 7 × 48 */
export type ColumnDays = boolean[][]

const sameDays = (a: ReadonlyArray<ReadonlyArray<boolean>>, b: ReadonlyArray<ReadonlyArray<boolean>>) =>
  a.length === b.length && a.every((day, i) => sameDay(day, b[i]))

const toColumns = (week: WeekSlots): ColumnDays => DISPLAY_DAY_ORDER.map((dow) => [...week[dow]])

const fromColumns = (cols: ColumnDays): WeekSlots => {
  const week = createEmptyWeek()
  DISPLAY_DAY_ORDER.forEach((dow, col) => {
    week[dow] = [...cols[col]]
  })
  return week
}

const changedSlots = (a: ReadonlyArray<boolean>, b: ReadonlyArray<boolean>) => a.map((v, i) => v !== b[i])

export function useScheduleEditor(trainerId: string) {
  const [today] = useState(() => toLocalDateString(new Date()))
  const currentWeekStart = useMemo(() => mondayOf(today), [today])

  const [mode, setMode] = useState<EditorMode>('week')
  const [weekStart, setWeekStart] = useState(currentWeekStart)

  const [pattern, setPattern] = useState<WeekSlots | null>(null)
  /** 基本パターンの編集中の内容（null = 未編集で保存済みと同じ） */
  const [patternDraft, setPatternDraft] = useState<WeekSlots | null>(null)
  /** 表示中の週に保存済みの個別設定（weekStart が一致するときだけ有効） */
  const [exceptionsState, setExceptionsState] = useState<{ weekStart: string; rows: ScheduleExceptionRow[] } | null>(null)
  /** 表示中の週の編集中の内容（null = 未編集で保存済みと同じ） */
  const [weekDraft, setWeekDraft] = useState<ColumnDays | null>(null)

  const [applyToPattern, setApplyToPattern] = useState(false)
  const [loadError, setLoadError] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)
  const [message, setMessage] = useState<EditorMessage>(null)
  const messageTimer = useRef<ReturnType<typeof setTimeout> | null>(null)
  const exceptionsRequest = useRef(0)

  const showMessage = useCallback((next: EditorMessage) => {
    if (messageTimer.current) clearTimeout(messageTimer.current)
    setMessage(next)
    if (next?.type === 'success') {
      messageTimer.current = setTimeout(() => setMessage(null), 3000)
    }
  }, [])

  useEffect(() => () => {
    if (messageTimer.current) clearTimeout(messageTimer.current)
  }, [])

  // 基本パターン
  useEffect(() => {
    let cancelled = false
    fetchPattern()
      .then((rows) => {
        if (!cancelled) setPattern(rowsToSlots(rows))
      })
      .catch(() => {
        if (!cancelled) setLoadError('対応スケジュールを読み込めませんでした。再読み込みしてください。')
      })
    return () => {
      cancelled = true
    }
  }, [trainerId])

  const loadExceptions = useCallback(async (target: string) => {
    const requestId = ++exceptionsRequest.current
    try {
      const rows = await fetchExceptions(target, shiftDays(target, 6))
      if (requestId === exceptionsRequest.current) setExceptionsState({ weekStart: target, rows })
    } catch {
      if (requestId === exceptionsRequest.current) {
        setLoadError('この週の設定を読み込めませんでした。再読み込みしてください。')
      }
    }
  }, [])

  // 表示中の週の個別設定
  useEffect(() => {
    void loadExceptions(weekStart)
  }, [weekStart, loadExceptions, trainerId])

  const dates = useMemo(() => weekDates(weekStart), [weekStart])
  const weekLoaded = pattern !== null && exceptionsState?.weekStart === weekStart
  const savedExceptions = useMemo(
    () => (exceptionsState?.weekStart === weekStart ? exceptionsState.rows : []),
    [exceptionsState, weekStart]
  )
  const hasSavedExceptions = savedExceptions.length > 0

  const basePattern = useMemo(() => pattern ?? createEmptyWeek(), [pattern])
  /** 基本パターンを列（月〜日）順に並べたもの */
  const patternColumns = useMemo(() => toColumns(basePattern), [basePattern])

  /** 保存済みの週の内容（基本パターン − OFF ∪ 追加） */
  const savedWeek = useMemo<ColumnDays>(
    () =>
      dates.map((date, col) =>
        resolveDayEffective(
          patternColumns[col],
          savedExceptions.filter((e) => e.exception_date === date)
        )
      ),
    [dates, patternColumns, savedExceptions]
  )
  const week = weekDraft ?? savedWeek
  const weekDirty = weekDraft !== null && !sameDays(weekDraft, savedWeek)
  const weekDiffersFromPattern = !sameDays(week, patternColumns)

  const weekStates = useMemo<SlotState[][]>(
    () => week.map((day, col) => classifyDay(patternColumns[col], day)),
    [week, patternColumns]
  )
  const weekChanged = useMemo(() => week.map((day, col) => changedSlots(day, savedWeek[col])), [week, savedWeek])

  const patternEdit = patternDraft ?? basePattern
  const patternEditColumns = useMemo(() => toColumns(patternEdit), [patternEdit])
  const patternDirty = patternDraft !== null && !sameDays(patternDraft, basePattern)
  const patternStates = useMemo<SlotState[][]>(
    () => patternEditColumns.map((day) => day.map((on) => (on ? 'base' : 'none'))),
    [patternEditColumns]
  )
  const patternChanged = useMemo(
    () => patternEditColumns.map((day, col) => changedSlots(day, patternColumns[col])),
    [patternEditColumns, patternColumns]
  )
  const patternEmpty = pattern !== null && pattern.every((day) => day.every((v) => !v))

  const updateWeek = useCallback((next: ColumnDays) => setWeekDraft(next), [])
  const updatePattern = useCallback((next: ColumnDays) => setPatternDraft(fromColumns(next)), [])

  /** 週を移動する（未保存の確認は呼び出し側で行う） */
  const goToWeek = useCallback((target: string) => {
    setWeekStart(target)
    setWeekDraft(null)
    setApplyToPattern(false)
  }, [])

  /** 未保存の編集だけを捨てて基本パターンどおりに戻す */
  const resetWeekToPatternLocally = useCallback(() => {
    setWeekDraft(patternColumns.map((d) => [...d]))
  }, [patternColumns])

  /** 保存済みの個別設定を削除して基本パターンに戻す */
  const resetWeekOnServer = useCallback(async () => {
    setSaving(true)
    showMessage(null)
    try {
      await resetWeekApi(weekStart)
      setWeekDraft(null)
      await loadExceptions(weekStart)
      showMessage({ type: 'success', text: 'この週を基本パターンに戻しました' })
    } catch {
      showMessage({ type: 'error', text: '基本パターンに戻せませんでした。再度お試しください。' })
    } finally {
      setSaving(false)
    }
  }, [weekStart, loadExceptions, showMessage])

  const saveWeek = useCallback(async () => {
    setSaving(true)
    showMessage(null)
    try {
      const data = await saveWeekApi({
        week_start: weekStart,
        days: dates.map((date, col) => ({
          date,
          intervals: dayToRanges(week[col]).map(([s, e]) => ({ start_time: slotToTime(s), end_time: slotToTime(e) })),
        })),
        apply_to_pattern: applyToPattern,
      })
      if (applyToPattern) {
        if (data.schedules) setPattern(rowsToSlots(data.schedules))
        else setPattern(rowsToSlots(await fetchPattern()))
      }
      if (data.exceptions) {
        const inWeek = data.exceptions.filter((e) => dates.includes(e.exception_date))
        setExceptionsState({ weekStart, rows: inWeek })
      } else {
        await loadExceptions(weekStart)
      }
      setWeekDraft(null)
      showMessage({
        type: 'success',
        text: applyToPattern ? 'この週を保存し、基本パターンにも反映しました' : 'この週の設定を保存しました',
      })
      setApplyToPattern(false)
    } catch {
      showMessage({ type: 'error', text: '保存に失敗しました。再度お試しください。' })
    } finally {
      setSaving(false)
    }
  }, [weekStart, dates, week, applyToPattern, loadExceptions, showMessage])

  const savePattern = useCallback(async () => {
    if (!patternDraft) return
    setSaving(true)
    showMessage(null)
    try {
      await savePatternApi(slotsToIntervals(patternDraft))
      setPattern(patternDraft)
      setPatternDraft(null)
      // 週表示に未保存の編集がなければ、新しい基本パターンで表示し直す
      if (!weekDirty) setWeekDraft(null)
      await loadExceptions(weekStart)
      showMessage({ type: 'success', text: '基本パターンを保存しました' })
    } catch {
      showMessage({ type: 'error', text: '保存に失敗しました。再度お試しください。' })
    } finally {
      setSaving(false)
    }
  }, [patternDraft, weekDirty, weekStart, loadExceptions, showMessage])

  // 未保存の変更があるままタブを閉じる・再読み込みするときはブラウザの確認を出す
  const anyDirty = weekDirty || patternDirty
  useEffect(() => {
    if (!anyDirty) return
    const handler = (e: BeforeUnloadEvent) => {
      e.preventDefault()
      e.returnValue = ''
    }
    window.addEventListener('beforeunload', handler)
    return () => window.removeEventListener('beforeunload', handler)
  }, [anyDirty])

  return {
    today,
    currentWeekStart,
    mode,
    setMode,
    weekStart,
    dates,
    goToWeek,
    loading: pattern === null && !loadError,
    weekLoaded,
    loadError,
    saving,
    message,
    // 週表示
    week,
    weekStates,
    weekChanged,
    weekDirty,
    weekDiffersFromPattern,
    hasSavedExceptions,
    patternColumns,
    updateWeek,
    resetWeekToPatternLocally,
    resetWeekOnServer,
    applyToPattern,
    setApplyToPattern,
    saveWeek,
    patternEmpty,
    // 基本パターン
    patternEditColumns,
    patternEdit,
    patternStates,
    patternChanged,
    patternDirty,
    updatePattern,
    savePattern,
  }
}

export type ScheduleEditor = ReturnType<typeof useScheduleEditor>
