import { describe, it, expect } from 'vitest'
import { excludeWorkoutCompletionDuplicates, isFromWorkoutCompletion } from '@/lib/workout/exerciseTabRecords'

// 時刻はローカルの年月日から作る。記録の日はローカル時刻で決まる（運動タブの日ごとのまとめ方と同じ）ので、
// どのタイムゾーンで実行しても同じ結果になる
const at = (y: number, m: number, d: number, h = 12, min = 0) => new Date(y, m - 1, d, h, min).toISOString()

// 運動の記録（ExerciseRecord に足される source_message と同じ形）
type SourceMessage = { tags: string[] | null; content: string | null }
type Rec = { id: string; recorded_at: string; source_message?: SourceMessage | null }

type Assignment = {
  assigned_date: string
  finished_at: string | null
  status: 'pending' | 'partial' | 'completed' | 'skipped'
}

/** アプリが送る完了報告（タグと本文） */
const COMPLETION_MESSAGE: SourceMessage = {
  tags: ['#運動:完了'],
  content: '本日のワークアウトプラン「上半身」を達成しました！\n\n🔥 消費カロリー: 280kcal',
}

/** 完了報告から作られた記録（元のメッセージは記録ごとに別のオブジェクト） */
function fromCompletion(id: string, recordedAt: string, message: SourceMessage = COMPLETION_MESSAGE): Rec {
  return {
    id,
    recorded_at: recordedAt,
    source_message: { tags: message.tags && [...message.tags], content: message.content },
  }
}

/** 手で送った #運動 のメッセージから作られた記録（本文に「完了」があるので、アプリはタグ #運動:完了 を付ける） */
function fromManualMessage(id: string, recordedAt: string): Rec {
  return {
    id,
    recorded_at: recordedAt,
    source_message: { tags: ['#運動:完了'], content: '#運動:筋トレ スクワット完了 30分' },
  }
}

/** 手で付けた記録（元のメッセージが無い）。undefined のときは source_message の項目そのものを持たない */
function manual(id: string, recordedAt: string, sourceMessage: null | undefined = null): Rec {
  return sourceMessage === undefined
    ? { id, recorded_at: recordedAt }
    : { id, recorded_at: recordedAt, source_message: sourceMessage }
}

/** 運動タブに読み込まれている割り当て（プラン） */
function plan(
  assignedDate: string,
  finishedAt: string | null = null,
  status: Assignment['status'] = 'completed',
): Assignment {
  return { assigned_date: assignedDate, finished_at: finishedAt, status }
}

const ids = (records: readonly Rec[]) => records.map((r) => r.id)

/** 配列・要素・入れ子まで凍結する（書き換えようとすると strict mode で例外になる） */
function deepFreeze<T>(value: T): T {
  if (value !== null && typeof value === 'object') {
    for (const child of Object.values(value)) deepFreeze(child)
    Object.freeze(value)
  }
  return value
}

describe('isFromWorkoutCompletion', () => {
  it('完了報告から作られた記録だけ true（手で送った #運動:完了 の記録は false）', () => {
    expect(isFromWorkoutCompletion(fromCompletion('c1', at(2026, 12, 5)))).toBe(true)
    expect(isFromWorkoutCompletion(fromManualMessage('t1', at(2026, 12, 5)))).toBe(false)
  })

  it('元のメッセージが無い（手で付けた・読めない）記録は false', () => {
    expect(isFromWorkoutCompletion(manual('m1', at(2026, 12, 5), null))).toBe(false)
    expect(isFromWorkoutCompletion(manual('m2', at(2026, 12, 5), undefined))).toBe(false)
  })
})

describe('excludeWorkoutCompletionDuplicates（運動タブに並べる運動の記録）', () => {
  it('完了報告から作られた記録は、同じ日のプランがあれば除く', () => {
    const record = fromCompletion('c1', at(2026, 12, 5, 19, 30))
    // アプリで当日に完了した割り当て（finished_at も同じ日）
    expect(excludeWorkoutCompletionDuplicates([record], [plan('2026-12-05', at(2026, 12, 5, 19, 29))])).toEqual([])
    // assigned_date が同じなら、finished_at が無くても除く
    expect(excludeWorkoutCompletionDuplicates([record], [plan('2026-12-05')])).toEqual([])
  })

  it('手で送った #運動 のメッセージから作られた記録は、タグが #運動:完了 で同じ日のプランがあっても残す', () => {
    const record = fromManualMessage('t1', at(2026, 12, 5, 8))
    expect(excludeWorkoutCompletionDuplicates([record], [plan('2026-12-05', at(2026, 12, 5, 19))])).toEqual([
      record,
    ])
  })

  it('手で付けた記録（元のメッセージが null・項目が無い）は、同じ日のプランがあっても残す', () => {
    const records = [manual('m1', at(2026, 12, 5, 7), null), manual('m2', at(2026, 12, 5, 8), undefined)]
    expect(excludeWorkoutCompletionDuplicates(records, [plan('2026-12-05', at(2026, 12, 5, 19))])).toEqual(records)
  })

  it('完了報告の記録でも、その日のプランが読み込まれていなければ残す（30日より前の月・プランを消した）', () => {
    const record = fromCompletion('c1', at(2026, 10, 1, 19))
    // 割り当ては直近30日しか読まないので、10月のプランは無い（プランを消して割り当てが CASCADE で消えたときも同じ）
    expect(excludeWorkoutCompletionDuplicates([record], [])).toEqual([record])
    // プランが別の日にだけある
    expect(
      excludeWorkoutCompletionDuplicates(
        [record],
        [plan('2026-12-05', at(2026, 12, 5, 19)), plan('2026-10-02'), plan('2026-09-30', at(2026, 9, 30, 20))],
      ),
    ).toEqual([record])
  })

  it('日の境目はローカル時刻の日付で決める（前の日の 23:59 は別の日、0:00 からは同じ日）', () => {
    const lateNight = fromCompletion('c1', at(2026, 12, 5, 23, 59))
    const midnight = fromCompletion('c2', at(2026, 12, 6, 0, 0))
    expect(ids(excludeWorkoutCompletionDuplicates([lateNight, midnight], [plan('2026-12-06')]))).toEqual(['c1'])
    expect(ids(excludeWorkoutCompletionDuplicates([lateNight, midnight], [plan('2026-12-05')]))).toEqual(['c2'])
  })

  it('期限を過ぎてから完了した割り当て（assigned_date は2日前、finished_at が記録と同じ日）でも除く', () => {
    const record = fromCompletion('c1', at(2026, 12, 5, 20, 1))
    const overdue = plan('2026-12-03', at(2026, 12, 5, 20, 0))
    expect(excludeWorkoutCompletionDuplicates([record], [overdue])).toEqual([])
  })

  it('古い形（本文の先頭が #運動:完了、タグは空）の完了報告の記録も、同じ日のプランがあれば除く', () => {
    const record = fromCompletion('c1', at(2026, 1, 20, 19), {
      tags: [],
      content: '#運動:完了 本日のワークアウトプラン「脚の日」を達成しました！',
    })
    expect(excludeWorkoutCompletionDuplicates([record], [plan('2026-01-20')])).toEqual([])
  })

  it('完了のタグが無い完了報告の本文（タグは空）の記録は、同じ日のプランがあっても残す', () => {
    const record = fromCompletion('c1', at(2026, 12, 5, 19), {
      tags: [],
      content: '本日のワークアウトプラン「全身」を達成しました！',
    })
    expect(excludeWorkoutCompletionDuplicates([record], [plan('2026-12-05')])).toEqual([record])
  })

  it.each(['pending', 'partial', 'skipped', 'completed'] as const)(
    'プランの状態が %s でも、同じ日にあれば除く（状態は見ない）',
    (status) => {
      const record = fromCompletion('c1', at(2026, 12, 5, 19))
      expect(excludeWorkoutCompletionDuplicates([record], [plan('2026-12-05', null, status)])).toEqual([])
    },
  )

  it('混ざった入力でも、残る記録の並び順を保ち、入力の配列も要素も書き換えない', () => {
    const records = deepFreeze([
      manual('m1', at(2026, 12, 6, 9)), // 残す（手で付けた）
      fromCompletion('c1', at(2026, 12, 5, 20)), // 除く（12/5 のプラン）
      fromManualMessage('t1', at(2026, 12, 5, 8)), // 残す（手で送った #運動）
      fromCompletion('c2', at(2026, 10, 2, 19)), // 残す（プランが読み込まれていない日）
      manual('m2', at(2026, 12, 3, 7), undefined), // 残す（手で付けた）
      fromCompletion('c3', at(2026, 12, 3, 21)), // 除く（12/1 のプランを 12/3 に完了）
      fromCompletion('c4', at(2026, 12, 2, 18)), // 残す（12/2 はプランの日ではない。12/1〜12/3 の間でも範囲では見ない）
    ])
    const assignments = deepFreeze([
      plan('2026-12-05', at(2026, 12, 5, 19, 59)),
      plan('2026-12-01', at(2026, 12, 3, 20, 59)),
    ])
    const recordsBefore = structuredClone(records)
    const assignmentsBefore = structuredClone(assignments)

    const result = excludeWorkoutCompletionDuplicates(records, assignments)

    expect(ids(result)).toEqual(['m1', 't1', 'c2', 'm2', 'c4'])
    expect(result).not.toBe(records)
    // 残った要素は入力と同じもの（写しにしない）
    expect(result[0]).toBe(records[0])
    expect(records).toEqual(recordsBefore)
    expect(assignments).toEqual(assignmentsBefore)
  })

  it('記録が空なら空の配列。割り当てが空なら記録はすべて残る（新しい配列で）', () => {
    expect(excludeWorkoutCompletionDuplicates([], [])).toEqual([])
    expect(excludeWorkoutCompletionDuplicates([], [plan('2026-12-05')])).toEqual([])

    const records = [
      fromCompletion('c1', at(2026, 12, 5, 19)),
      manual('m1', at(2026, 12, 5, 7)),
      fromManualMessage('t1', at(2026, 12, 4)),
    ]
    const result = excludeWorkoutCompletionDuplicates(records, [])
    expect(result).toEqual(records)
    expect(result).not.toBe(records)
  })

  it('日時として読めない recorded_at・finished_at があっても例外を出さない（読めない記録は残す）', () => {
    const broken = fromCompletion('c1', 'not-a-date')
    const record = fromCompletion('c2', at(2026, 12, 5, 19))
    // finished_at が読めなくても assigned_date の日は使う
    expect(
      ids(excludeWorkoutCompletionDuplicates([broken, record], [plan('2026-12-05', 'not-a-date')])),
    ).toEqual(['c1'])
  })
})
