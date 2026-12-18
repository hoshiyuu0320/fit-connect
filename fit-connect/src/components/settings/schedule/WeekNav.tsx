import { CalendarCheck, ChevronLeft, ChevronRight, ChevronsLeft, ChevronsRight } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { cn } from '@/lib/utils'
import { formatWeekRange, formatWeekTitle, monthJumpTargets, shiftDays } from '@/lib/schedule/weekView'

type Props = {
  weekStart: string
  isCurrentWeek: boolean
  onNavigate: (weekStart: string) => void
  onBackToCurrent: () => void
  disabled?: boolean
}

const iconButton =
  'inline-flex h-[34px] w-[34px] cursor-pointer items-center justify-center rounded-md border border-slate-200 bg-white text-slate-900 transition-colors duration-150 hover:bg-slate-50 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#17685D] focus-visible:ring-offset-1 disabled:cursor-not-allowed disabled:opacity-45'
const monthButton =
  'inline-flex h-[34px] cursor-pointer items-center gap-0.5 rounded-md px-2.5 text-[12.5px] font-medium text-slate-500 transition-colors duration-150 hover:bg-slate-100 hover:text-slate-900 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#17685D] disabled:cursor-not-allowed disabled:opacity-45'

/** 週ナビ（« 前月 ‹ 前週 ｜ 表示中の週 ｜ 次週 › 翌月 » ／ 今週に戻る） */
export function WeekNav({ weekStart, isCurrentWeek, onNavigate, onBackToCurrent, disabled }: Props) {
  const { prev, next } = monthJumpTargets(weekStart)
  return (
    <nav aria-label="表示する週" className="flex flex-wrap items-center justify-between gap-3">
      <div className="flex items-center gap-1.5">
        <button
          type="button"
          className={monthButton}
          disabled={disabled}
          aria-label={`${prev.label}の第1週へ`}
          onClick={() => onNavigate(prev.weekStart)}
        >
          <ChevronsLeft className="h-3.5 w-3.5" aria-hidden />
          {prev.label}
        </button>
        <button
          type="button"
          className={iconButton}
          disabled={disabled}
          aria-label="前の週"
          onClick={() => onNavigate(shiftDays(weekStart, -7))}
        >
          <ChevronLeft className="h-4 w-4" aria-hidden />
        </button>
        <div className="min-w-[260px] px-2 text-center" aria-live="polite">
          <div className="flex items-center justify-center gap-1.5 text-xs font-medium text-slate-500">
            {formatWeekTitle(weekStart)}
            {isCurrentWeek && (
              <span className="inline-flex h-5 items-center rounded-full bg-[#17685D] px-2 text-[11px] font-semibold text-white">
                今週
              </span>
            )}
          </div>
          <div className="text-[17px] font-bold tracking-[-0.01em] tabular-nums text-slate-900">
            {formatWeekRange(weekStart)}
          </div>
        </div>
        <button
          type="button"
          className={iconButton}
          disabled={disabled}
          aria-label="次の週"
          onClick={() => onNavigate(shiftDays(weekStart, 7))}
        >
          <ChevronRight className="h-4 w-4" aria-hidden />
        </button>
        <button
          type="button"
          className={monthButton}
          disabled={disabled}
          aria-label={`${next.label}の第1週へ`}
          onClick={() => onNavigate(next.weekStart)}
        >
          {next.label}
          <ChevronsRight className="h-3.5 w-3.5" aria-hidden />
        </button>
      </div>
      <Button
        type="button"
        variant="outline"
        size="sm"
        className={cn('h-[30px] cursor-pointer gap-1.5 px-2.5 text-xs', 'focus-visible:ring-2 focus-visible:ring-[#17685D]')}
        disabled={disabled || isCurrentWeek}
        onClick={onBackToCurrent}
      >
        <CalendarCheck className="h-3.5 w-3.5" aria-hidden />
        今週に戻る
      </Button>
    </nav>
  )
}
