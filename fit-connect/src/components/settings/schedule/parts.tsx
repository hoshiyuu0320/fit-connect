import { Calendar, Repeat } from 'lucide-react'
import { cn } from '@/lib/utils'
import type { EditorMessage, EditorMode } from './useScheduleEditor'

/** 右上のモード切替（週ごとの設定／基本パターンを編集） */
export function ModeTabs({ mode, onChange }: { mode: EditorMode; onChange: (mode: EditorMode) => void }) {
  const base =
    'inline-flex h-[30px] cursor-pointer items-center gap-1.5 whitespace-nowrap rounded-md px-3 text-[13px] transition-colors duration-150 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#17685D] focus-visible:ring-offset-1'
  return (
    <div role="group" aria-label="表示モード" className="inline-flex shrink-0 gap-0.5 rounded-lg bg-slate-100 p-[3px]">
      <button
        type="button"
        aria-pressed={mode === 'week'}
        onClick={() => onChange('week')}
        className={cn(
          base,
          mode === 'week'
            ? 'bg-white font-semibold text-slate-900 shadow-[0_1px_2px_rgba(15,23,42,0.12)]'
            : 'font-medium text-slate-500 hover:text-slate-900'
        )}
      >
        <Calendar className="h-3.5 w-3.5" aria-hidden />
        週ごとの設定
      </button>
      <button
        type="button"
        aria-pressed={mode === 'pattern'}
        onClick={() => onChange('pattern')}
        className={cn(
          base,
          mode === 'pattern' ? 'bg-slate-900 font-semibold text-white' : 'font-medium text-slate-500 hover:text-slate-900'
        )}
      >
        <Repeat className="h-3.5 w-3.5" aria-hidden />
        基本パターンを編集
      </button>
    </div>
  )
}

export function UnsavedDot({ className }: { className?: string }) {
  return <span aria-hidden className={cn('inline-block h-[7px] w-[7px] rounded-full bg-[#F59E0B]', className)} />
}

export function UnsavedBadge() {
  return (
    <span className="inline-flex h-[26px] items-center gap-1.5 whitespace-nowrap rounded-full border border-amber-200 bg-amber-50 px-2.5 text-xs font-medium text-amber-800">
      <UnsavedDot />
      未保存の変更あり
    </span>
  )
}

const swatch = 'mr-1.5 inline-block h-[13px] w-[22px] rounded-[3px] align-[-2px]'

/** 凡例と操作ヒント */
export function Legend({ variant }: { variant: EditorMode }) {
  return (
    <div className="flex flex-wrap items-center gap-x-3.5 gap-y-1 text-xs text-slate-600">
      <span>
        <i className={cn(swatch, 'border border-[#86BCB2] bg-[#DCEEEA]')} />
        基本パターン
      </span>
      {variant === 'week' && (
        <>
          <span>
            <i className={cn(swatch, 'border border-[#125449] bg-[#17685D]')} />
            この週の設定
          </span>
          <span>
            <i
              className={cn(
                swatch,
                'border-[1.5px] border-dashed border-[#7FA9A1] bg-[repeating-linear-gradient(135deg,#fff_0_3px,#E3EAE8_3px_4px)]'
              )}
            />
            この週はOFF
          </span>
        </>
      )}
      <span>
        <i className={cn(swatch, 'border border-slate-200 bg-white')} />
        未設定＝休み
      </span>
      <span className="inline-flex items-center">
        <UnsavedDot className="mr-1.5" />
        未保存
      </span>
      <span className="ml-auto text-[11.5px] text-slate-500">
        ドラッグで塗る／消す・曜日をクリックで終日 選択／解除
      </span>
    </div>
  )
}

/** 保存結果などのメッセージ（設定画面の他セクションと同じ見た目） */
export function MessageBanner({ message }: { message: EditorMessage }) {
  if (!message) return null
  return (
    <div
      role={message.type === 'error' ? 'alert' : 'status'}
      className={cn(
        'rounded-md p-3 text-sm',
        message.type === 'error' ? 'bg-rose-50 text-rose-700' : 'bg-emerald-50 text-emerald-700'
      )}
    >
      {message.text}
    </div>
  )
}
