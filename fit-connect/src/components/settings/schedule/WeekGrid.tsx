'use client'

import { useRef, type PointerEvent as ReactPointerEvent } from 'react'
import { cn } from '@/lib/utils'
import {
  VISIBLE_END_SLOT,
  VISIBLE_START_SLOT,
  daysBetweenColumns,
  paintRect,
  toggleVisibleDay,
} from '@/lib/schedule/grid'
import type { SlotState } from '@/lib/schedule/exceptions'
import { countOn, formatHoursShort, stateRuns } from '@/lib/schedule/weekView'
import { ROW_PX, ScheduleBlock, type BlockState } from './ScheduleBlock'

export type GridHeader = {
  key: string
  weekday: string
  /** 週表示のときの日（1〜31）。基本パターンでは undefined */
  dateNumber?: number
  isToday?: boolean
  ariaLabel: string
}

type Props = {
  variant: 'week' | 'pattern'
  headers: GridHeader[]
  /** 表示順（月〜日）の列 × 48 コマ */
  days: boolean[][]
  states: SlotState[][]
  changed: boolean[][]
  onChange: (next: boolean[][]) => void
  disabled?: boolean
}

const COLUMN_INDEXES = [0, 1, 2, 3, 4, 5, 6] as const
const VISIBLE_ROWS = VISIBLE_END_SLOT - VISIBLE_START_SLOT
const HOUR_LABELS = Array.from({ length: 17 }, (_, i) => i + 7) // 7:00〜23:00

type DragState = {
  base: boolean[][]
  col: number
  slot: number
  value: boolean
  lastCol: number
  lastSlot: number
}

export function WeekGrid({ variant, headers, days, states, changed, onChange, disabled }: Props) {
  const colsRef = useRef<HTMLDivElement>(null)
  const dragRef = useRef<DragState | null>(null)

  const locate = (clientX: number, clientY: number) => {
    const rect = colsRef.current!.getBoundingClientRect()
    const col = Math.min(6, Math.max(0, Math.floor(((clientX - rect.left) / rect.width) * 7)))
    const slot = Math.min(
      VISIBLE_END_SLOT - 1,
      Math.max(VISIBLE_START_SLOT, VISIBLE_START_SLOT + Math.floor((clientY - rect.top) / ROW_PX))
    )
    return { col, slot }
  }

  const handlePointerDown = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (disabled || !colsRef.current) return
    if (e.pointerType === 'mouse' && e.button !== 0) return
    e.preventDefault()
    const { col, slot } = locate(e.clientX, e.clientY)
    const value = !days[col][slot]
    dragRef.current = { base: days, col, slot, value, lastCol: col, lastSlot: slot }
    colsRef.current.setPointerCapture(e.pointerId)
    onChange(paintRect(days, [col], slot, slot, value))
  }

  const handlePointerMove = (e: ReactPointerEvent<HTMLDivElement>) => {
    const drag = dragRef.current
    if (!drag) return
    const { col, slot } = locate(e.clientX, e.clientY)
    if (col === drag.lastCol && slot === drag.lastSlot) return
    drag.lastCol = col
    drag.lastSlot = slot
    onChange(paintRect(drag.base, daysBetweenColumns(drag.col, col, COLUMN_INDEXES), drag.slot, slot, drag.value))
  }

  const endDrag = (e: ReactPointerEvent<HTMLDivElement>) => {
    if (!dragRef.current) return
    dragRef.current = null
    if (colsRef.current?.hasPointerCapture(e.pointerId)) colsRef.current.releasePointerCapture(e.pointerId)
  }

  return (
    <div
      role="group"
      aria-label={variant === 'week' ? 'この週の対応可能時間（ドラッグで編集）' : '基本パターン（ドラッグで編集）'}
      className={cn(
        'select-none overflow-hidden rounded-lg border border-slate-200 bg-white transition-opacity duration-200',
        disabled && 'opacity-60'
      )}
    >
      {/* 曜日ヘッダー */}
      <div className="grid grid-cols-[48px_minmax(0,1fr)] border-b border-slate-200">
        <div />
        <div className="grid grid-cols-7">
          {headers.map((h, col) => {
            const on = countOn(days[col]) > 0
            const dirty = changed[col].some(Boolean)
            return (
              <button
                key={h.key}
                type="button"
                disabled={disabled}
                aria-label={h.ariaLabel}
                onClick={() => onChange(toggleVisibleDay(days, col))}
                className={cn(
                  'relative flex h-16 cursor-pointer flex-col items-center justify-center gap-0.5 border-l border-slate-200 outline-none transition-[background-color,box-shadow] duration-150',
                  'hover:shadow-[inset_0_-2px_0_#17685D] focus-visible:shadow-[inset_0_0_0_2px_#17685D] disabled:cursor-not-allowed',
                  h.isToday && 'bg-[#F2F8F6]'
                )}
              >
                {h.isToday && (
                  <span className="absolute left-1.5 top-1.5 text-[10px] font-bold text-[#17685D]">今日</span>
                )}
                <span className="absolute right-1.5 top-1.5 text-[10.5px] tabular-nums text-slate-500">
                  {formatHoursShort(countOn(days[col]))}
                </span>
                {variant === 'week' ? (
                  <>
                    <span
                      className={cn(
                        'text-xs font-semibold',
                        h.isToday ? 'text-[#17685D]' : on ? 'text-slate-500' : 'text-slate-400'
                      )}
                    >
                      {h.weekday}
                    </span>
                    <span
                      className={cn(
                        'flex h-8 w-8 items-center justify-center rounded-full text-[19px] font-bold leading-none tabular-nums',
                        h.isToday ? 'bg-[#17685D] text-white' : on ? 'text-slate-900' : 'text-slate-400'
                      )}
                    >
                      {h.dateNumber}
                    </span>
                  </>
                ) : (
                  <>
                    <span className={cn('text-[15px] font-bold', on ? 'text-slate-900' : 'text-slate-400')}>
                      {h.weekday}
                    </span>
                    <span className="text-[10.5px] font-medium text-slate-400">毎週</span>
                  </>
                )}
                {dirty && (
                  <span aria-hidden className="absolute bottom-[7px] right-[7px] h-[7px] w-[7px] rounded-full bg-[#F59E0B]" />
                )}
                {dirty && <span className="sr-only">（未保存の変更あり）</span>}
              </button>
            )
          })}
        </div>
      </div>

      {/* 時間軸 + 本体 */}
      <div className="grid grid-cols-[48px_minmax(0,1fr)]" style={{ height: VISIBLE_ROWS * ROW_PX }}>
        <div aria-hidden className="relative">
          <span className="absolute right-2 top-[7px] -translate-y-1/2 text-[11px] leading-none tabular-nums text-slate-500">
            6:00
          </span>
          {HOUR_LABELS.map((h) => (
            <span
              key={h}
              className="absolute right-2 -translate-y-1/2 text-[11px] leading-none tabular-nums text-slate-500"
              style={{ top: (h - 6) * 2 * ROW_PX }}
            >
              {h}:00
            </span>
          ))}
          <span
            className="absolute right-2 -translate-y-1/2 text-[11px] leading-none tabular-nums text-slate-500"
            style={{ top: VISIBLE_ROWS * ROW_PX - 7 }}
          >
            24:00
          </span>
        </div>
        <div
          ref={colsRef}
          className={cn('grid touch-none grid-cols-7', disabled ? 'cursor-not-allowed' : 'cursor-pointer')}
          onPointerDown={handlePointerDown}
          onPointerMove={handlePointerMove}
          onPointerUp={endDrag}
          onPointerCancel={endDrag}
        >
          {headers.map((h, col) => {
            const runs = stateRuns(states[col], VISIBLE_START_SLOT, VISIBLE_END_SLOT, 'none' as SlotState)
            return (
              <div key={h.key} className={cn('relative border-l border-slate-200', h.isToday && 'bg-[#F7FBFA]')}>
                {Array.from({ length: VISIBLE_ROWS }, (_, i) => (
                  <div
                    key={i}
                    aria-hidden
                    className={cn('h-5 border-b', i % 2 ? 'border-solid border-[#E5EAF0]' : 'border-dashed border-[#EEF2F6]')}
                  />
                ))}
                {runs.length === 0 && (
                  <div className="pointer-events-none absolute inset-x-0 top-2 text-center text-[11px] font-medium text-slate-400">
                    休み
                  </div>
                )}
                {runs.map((run) => (
                  <ScheduleBlock
                    key={`${run.state}-${run.start}`}
                    state={run.state as BlockState}
                    start={run.start}
                    end={run.end}
                    dirty={changed[col].slice(run.start, run.end).some(Boolean)}
                  />
                ))}
              </div>
            )
          })}
        </div>
      </div>
    </div>
  )
}
