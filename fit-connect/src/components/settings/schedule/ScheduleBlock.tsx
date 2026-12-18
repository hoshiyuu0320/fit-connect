import { cn } from '@/lib/utils'
import { slotToLabel, VISIBLE_START_SLOT } from '@/lib/schedule/grid'
import { formatSlotDuration } from '@/lib/schedule/weekView'
import type { SlotState } from '@/lib/schedule/exceptions'

/** 30分のコマの高さ（px） */
export const ROW_PX = 20

export type BlockState = Exclude<SlotState, 'none'>

type Props = {
  state: BlockState
  start: number
  end: number
  dirty: boolean
}

const STATE_CLASS: Record<BlockState, string> = {
  base: 'bg-[#DCEEEA] border border-[#86BCB2] text-[#0F4A42]',
  custom: 'bg-[#17685D] border border-[#125449] text-white',
  off: 'bg-[repeating-linear-gradient(135deg,#fff_0_6px,#EEF2F1_6px_8px)] border-[1.5px] border-dashed border-[#7FA9A1] text-[#5B7C76]',
}

const SUB_CLASS: Record<BlockState, string> = {
  base: 'text-[#3F6F67]',
  custom: 'text-[#CFE6E1]',
  off: 'text-[#5B7C76]',
}

const STATE_TEXT: Record<BlockState, string> = {
  base: '基本パターン',
  custom: 'この週のみ',
  off: 'この週はOFF',
}

/** グリッド上の連続区間（基本パターン／この週のみ／この週はOFF） */
export function ScheduleBlock({ state, start, end, dirty }: Props) {
  const top = (start - VISIBLE_START_SLOT) * ROW_PX + 1
  const height = (end - start) * ROW_PX - 2
  const range = `${slotToLabel(start)}–${slotToLabel(end)}`
  const duration = formatSlotDuration(end - start)
  const compact = height < 30
  const showTag = state !== 'base' && height >= 38
  const showDuration = state !== 'off' && height >= (state === 'custom' ? 58 : 38)

  return (
    <div
      className={cn(
        'pointer-events-none absolute left-1 right-1 z-[2] overflow-hidden rounded-md tabular-nums transition-colors duration-150',
        compact ? 'px-[7px] py-0' : 'px-[7px] py-1',
        STATE_CLASS[state]
      )}
      style={{ top, height }}
    >
      <span className="sr-only">
        {range}（{duration}）{STATE_TEXT[state]}
        {dirty ? '・未保存' : ''}
      </span>
      <div aria-hidden className="flex h-full flex-col items-start">
        <div
          className={cn(
            'whitespace-nowrap text-[12.5px] font-bold leading-[1.3] tracking-[-0.01em]',
            compact && 'leading-[16px]',
            state === 'off' && 'font-semibold text-[#6B8A84] line-through decoration-[1.5px]'
          )}
        >
          {range}
        </div>
        {showDuration && (
          <div className={cn('whitespace-nowrap text-[11px] leading-[1.35]', SUB_CLASS[state])}>{duration}</div>
        )}
        {showTag && (
          <div
            className={cn(
              'mt-[3px] inline-flex h-[17px] items-center whitespace-nowrap rounded px-[5px] text-[10px] font-bold',
              state === 'custom' ? 'bg-white text-[#17685D]' : 'border border-[#7FA9A1] bg-white text-[#3F6F67]'
            )}
          >
            {STATE_TEXT[state]}
          </div>
        )}
      </div>
      {dirty && (
        <span
          aria-hidden
          className={cn(
            'absolute right-[7px] h-[7px] w-[7px] rounded-full bg-[#F59E0B]',
            compact ? 'top-1/2 -translate-y-1/2' : 'bottom-[7px]',
            state === 'custom' && 'ring-2 ring-white'
          )}
        />
      )}
    </div>
  )
}
