'use client'

import { useMemo, useState } from 'react'
import { AlertCircle, ArrowLeft, Clock, Info, Layers, Repeat, Undo2 } from 'lucide-react'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog'
import { cn } from '@/lib/utils'
import { DAY_SHORT_LABELS, DISPLAY_DAY_ORDER } from '@/lib/schedule/grid'
import {
  dayOfMonth,
  formatDiffItem,
  formatMonthDay,
  formatPatternTotal,
  formatWeekShortRange,
  weekDiffItems,
} from '@/lib/schedule/weekView'
import type { Trainer } from '@/types/trainer'
import { WeekGrid, type GridHeader } from './WeekGrid'
import { WeekNav } from './WeekNav'
import { Legend, MessageBanner, ModeTabs, UnsavedBadge } from './parts'
import { useScheduleEditor, type ScheduleEditor } from './useScheduleEditor'

type Props = {
  trainer: Trainer
}

type ConfirmRequest = {
  title: string
  description: string
  confirmLabel: string
  onConfirm: () => void
}

/** 差分の文章に並べる最大件数（超えた分は「ほか N件」） */
const MAX_DIFF_ITEMS = 4

const primaryButton =
  'cursor-pointer bg-slate-900 text-slate-50 hover:bg-slate-800 focus-visible:ring-2 focus-visible:ring-[#17685D] focus-visible:ring-offset-1'

export function ScheduleSection({ trainer }: Props) {
  const editor = useScheduleEditor(trainer.id)
  const [confirm, setConfirm] = useState<ConfirmRequest | null>(null)
  const isPattern = editor.mode === 'pattern'

  return (
    <Card
      className={cn(
        'transition-[border-color,box-shadow] duration-200',
        isPattern && 'border-[#334155] shadow-[0_0_0_1px_#334155]'
      )}
    >
      <CardHeader className="flex flex-row items-start justify-between gap-4 space-y-0">
        <div>
          <CardTitle className="flex items-center gap-2">
            <Clock className="h-5 w-5" aria-hidden />
            対応スケジュール
          </CardTitle>
          <p className="mt-1.5 text-sm text-gray-500">クライアントに表示される対応可能時間帯</p>
        </div>
        <ModeTabs mode={editor.mode} onChange={editor.setMode} />
      </CardHeader>

      {editor.loading ? (
        <CardContent>
          <div className="flex h-40 items-center justify-center text-sm text-slate-500">読み込み中...</div>
        </CardContent>
      ) : isPattern ? (
        <PatternMode editor={editor} />
      ) : (
        <WeekMode editor={editor} onConfirm={setConfirm} />
      )}

      <AlertDialog open={confirm !== null} onOpenChange={(open) => !open && setConfirm(null)}>
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>{confirm?.title}</AlertDialogTitle>
            <AlertDialogDescription>{confirm?.description}</AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>キャンセル</AlertDialogCancel>
            <AlertDialogAction
              onClick={() => {
                confirm?.onConfirm()
                setConfirm(null)
              }}
            >
              {confirm?.confirmLabel}
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </Card>
  )
}

/* ------------------------------------------------------------------ */
/* 週表示モード                                                         */
/* ------------------------------------------------------------------ */

function WeekMode({ editor, onConfirm }: { editor: ScheduleEditor; onConfirm: (req: ConfirmRequest) => void }) {
  const isCurrentWeek = editor.weekStart === editor.currentWeekStart
  const busy = editor.saving || !editor.weekLoaded

  const headers = useMemo<GridHeader[]>(
    () =>
      editor.dates.map((date, col) => {
        const weekday = DAY_SHORT_LABELS[DISPLAY_DAY_ORDER[col]]
        return {
          key: date,
          weekday,
          dateNumber: dayOfMonth(date),
          isToday: date === editor.today,
          ariaLabel: `${formatMonthDay(date)}（${weekday}）の 6:00–24:00 を選択／解除`,
        }
      }),
    [editor.dates, editor.today]
  )

  const diffItems = useMemo(
    () => weekDiffItems(editor.patternColumns, editor.week),
    [editor.patternColumns, editor.week]
  )

  const navigate = (target: string) => {
    if (target === editor.weekStart) return
    if (!editor.weekDirty) {
      editor.goToWeek(target)
      return
    }
    onConfirm({
      title: '未保存の変更があります',
      description: 'この週の未保存の変更を破棄して、別の週に移動しますか？',
      confirmLabel: '破棄して移動',
      onConfirm: () => editor.goToWeek(target),
    })
  }

  const handleResetToPattern = () => {
    if (!editor.hasSavedExceptions) {
      editor.resetWeekToPatternLocally()
      return
    }
    onConfirm({
      title: 'この週を基本パターンに戻しますか？',
      description: `${formatWeekShortRange(editor.weekStart)} の個別設定を削除し、基本パターンどおりに戻します。未保存の変更も破棄されます。`,
      confirmLabel: '基本パターンに戻す',
      onConfirm: () => void editor.resetWeekOnServer(),
    })
  }

  const canSave =
    !busy && (editor.weekDirty || (editor.applyToPattern && editor.weekDiffersFromPattern))

  return (
    <>
      <CardContent className="flex flex-col gap-3.5">
        {editor.loadError && <MessageBanner message={{ type: 'error', text: editor.loadError }} />}

        {editor.patternEmpty && (
          <div className="flex items-center gap-3 rounded-lg border border-amber-200 bg-amber-50 px-3.5 py-2.5">
            <AlertCircle className="h-4 w-4 shrink-0 text-amber-700" aria-hidden />
            <div className="min-w-0 flex-1">
              <div className="text-[13.5px] font-semibold text-amber-900">基本パターンがまだ設定されていません</div>
              <div className="text-xs text-amber-800">
                毎週くり返す対応時間を先に設定すると、週ごとの調整は差分だけで済みます。
              </div>
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              className="cursor-pointer bg-white focus-visible:ring-2 focus-visible:ring-[#17685D]"
              onClick={() => editor.setMode('pattern')}
            >
              <Repeat className="h-3.5 w-3.5" aria-hidden />
              基本パターンを設定する
            </Button>
          </div>
        )}

        <WeekNav
          weekStart={editor.weekStart}
          isCurrentWeek={isCurrentWeek}
          onNavigate={navigate}
          onBackToCurrent={() => navigate(editor.currentWeekStart)}
          disabled={editor.saving}
        />

        {editor.weekDiffersFromPattern ? (
          <div className="flex items-center gap-3 rounded-lg border border-[#86BCB2] bg-[#F2F8F6] py-2 pl-3 pr-2">
            <span className="inline-flex h-6 shrink-0 items-center gap-1.5 whitespace-nowrap rounded-full bg-[#17685D] px-2.5 text-[12.5px] font-bold text-white">
              <Layers className="h-3.5 w-3.5" aria-hidden />
              この週は個別設定あり
            </span>
            <span className="min-w-0 text-[12.5px] tabular-nums text-slate-700">
              基本パターンとの差分：
              {diffItems.slice(0, MAX_DIFF_ITEMS).map((item, i) => (
                <span key={`${item.dayLabel}-${item.kind}-${item.start}`}>
                  {i > 0 && ' ／ '}
                  <b className="font-semibold text-slate-900">{formatDiffItem(item)}</b>
                </span>
              ))}
              {diffItems.length > MAX_DIFF_ITEMS && ` ほか${diffItems.length - MAX_DIFF_ITEMS}件`}
            </span>
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="ml-auto h-[30px] shrink-0 cursor-pointer gap-1.5 bg-white px-2.5 text-xs focus-visible:ring-2 focus-visible:ring-[#17685D]"
              disabled={busy}
              onClick={handleResetToPattern}
            >
              <Undo2 className="h-3.5 w-3.5" aria-hidden />
              基本パターンに戻す
            </Button>
          </div>
        ) : (
          <div className="flex items-center gap-2 rounded-lg border border-slate-200 bg-white px-3 py-2.5 text-[12.5px] text-slate-500">
            <Repeat className="h-3.5 w-3.5" aria-hidden />
            この週は基本パターンどおりです
          </div>
        )}

        <WeekGrid
          variant="week"
          headers={headers}
          days={editor.week}
          states={editor.weekStates}
          changed={editor.weekChanged}
          onChange={editor.updateWeek}
          disabled={busy}
        />

        <Legend variant="week" />
        <MessageBanner message={editor.message} />
      </CardContent>

      <div className="flex flex-wrap items-center justify-between gap-4 rounded-b-xl border-t border-slate-200 bg-[#FBFCFD] px-6 py-3.5">
        <label className="flex cursor-pointer items-start gap-2.5 text-[13px]">
          <input
            type="checkbox"
            className="mt-px h-[18px] w-[18px] shrink-0 cursor-pointer rounded accent-[#17685D] focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#17685D] focus-visible:ring-offset-1"
            checked={editor.applyToPattern}
            onChange={(e) => editor.setApplyToPattern(e.target.checked)}
            disabled={editor.saving}
          />
          <span>
            <b className="font-semibold">基本パターンにも反映する</b>
            <small className="mt-px block text-[11.5px] text-slate-500">
              チェックすると、毎週の初期設定もこの週と同じ内容に更新します
            </small>
          </span>
        </label>
        <div className="flex items-center gap-2">
          {editor.weekDirty && <UnsavedBadge />}
          <Button type="button" className={primaryButton} disabled={!canSave} onClick={() => void editor.saveWeek()}>
            {editor.saving ? '保存中...' : 'この週を保存'}
          </Button>
        </div>
      </div>
    </>
  )
}

/* ------------------------------------------------------------------ */
/* 基本パターン編集モード                                               */
/* ------------------------------------------------------------------ */

function PatternMode({ editor }: { editor: ScheduleEditor }) {
  const headers = useMemo<GridHeader[]>(
    () =>
      DISPLAY_DAY_ORDER.map((dow) => ({
        key: `dow-${dow}`,
        weekday: DAY_SHORT_LABELS[dow],
        ariaLabel: `毎週${DAY_SHORT_LABELS[dow]}曜日の 6:00–24:00 を選択／解除`,
      })),
    []
  )

  return (
    <>
      <CardContent className="flex flex-col gap-3.5">
        {editor.loadError && <MessageBanner message={{ type: 'error', text: editor.loadError }} />}

        <div className="flex items-center gap-3 rounded-lg bg-slate-900 py-2.5 pl-3.5 pr-2.5 text-white">
          <span className="flex h-[30px] w-[30px] shrink-0 items-center justify-center rounded-md bg-white/10">
            <Repeat className="h-4 w-4" aria-hidden />
          </span>
          <div className="min-w-0">
            <div className="text-[14.5px] font-bold">基本パターンを編集中</div>
            <div className="mt-px text-xs text-slate-300">
              毎週くり返す初期設定です。個別設定のない週は、この内容で表示されます。
            </div>
          </div>
          <Button
            type="button"
            size="sm"
            className="ml-auto h-[30px] shrink-0 cursor-pointer gap-1.5 border border-white bg-white px-2.5 text-xs text-slate-900 hover:bg-slate-100 focus-visible:ring-2 focus-visible:ring-white focus-visible:ring-offset-2 focus-visible:ring-offset-slate-900"
            onClick={() => editor.setMode('week')}
          >
            <ArrowLeft className="h-3.5 w-3.5" aria-hidden />
            週表示に戻る
          </Button>
        </div>

        <div className="flex items-center gap-2 text-[12.5px] text-slate-600">
          <Info className="h-3.5 w-3.5 shrink-0" aria-hidden />
          {editor.hasSavedExceptions ? (
            <span>
              個別設定のある週（<b className="font-semibold text-slate-900">{formatWeekShortRange(editor.weekStart)}</b>
              ）は、その週の設定が優先されます。
            </span>
          ) : (
            <span>個別設定のある週は、その週の設定が優先されます。</span>
          )}
        </div>

        <WeekGrid
          variant="pattern"
          headers={headers}
          days={editor.patternEditColumns}
          states={editor.patternStates}
          changed={editor.patternChanged}
          onChange={editor.updatePattern}
          disabled={editor.saving}
        />

        <Legend variant="pattern" />
        <MessageBanner message={editor.message} />
      </CardContent>

      <div className="flex flex-wrap items-center justify-between gap-4 rounded-b-xl border-t border-slate-200 bg-[#FBFCFD] px-6 py-3.5">
        <span className="text-[12.5px] tabular-nums text-slate-500">{formatPatternTotal(editor.patternEdit)}</span>
        <div className="flex items-center gap-2">
          {editor.patternDirty && <UnsavedBadge />}
          <Button
            type="button"
            className={primaryButton}
            disabled={!editor.patternDirty || editor.saving}
            onClick={() => void editor.savePattern()}
          >
            {editor.saving ? '保存中...' : '基本パターンを保存'}
          </Button>
        </div>
      </div>
    </>
  )
}
