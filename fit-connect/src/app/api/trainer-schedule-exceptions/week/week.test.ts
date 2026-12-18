import { describe, it, expect, vi, beforeEach } from 'vitest'
import { NextRequest } from 'next/server'

type Call = { method: string; args: unknown[] }
type ChainRecord = { table: string; calls: Call[] }
type Result = { data?: unknown; error: unknown }

const mocks = vi.hoisted(() => ({
  requireTrainer: vi.fn(),
  // from() ごとに、呼ばれたメソッドと引数の記録
  chains: [] as Array<{ table: string; calls: Array<{ method: string; args: unknown[] }> }>,
  // await されたときに返す結果のキュー（from() の呼び出し順）
  results: [] as Array<{ data?: unknown; error: unknown }>,
}))

vi.mock('@/lib/api/guards', () => ({
  requireTrainer: mocks.requireTrainer,
}))

vi.mock('@/lib/supabaseAdmin', () => ({
  supabaseAdmin: {
    from: (table: string) => {
      const record: ChainRecord = { table, calls: [] }
      mocks.chains.push(record)
      const result: Result = mocks.results.shift() ?? { data: null, error: null }
      const builder: Record<string, unknown> = {}
      for (const method of ['select', 'insert', 'delete', 'eq', 'in', 'order']) {
        builder[method] = (...args: unknown[]) => {
          record.calls.push({ method, args })
          return builder
        }
      }
      builder.then = (resolve: (v: unknown) => unknown, reject: (r: unknown) => unknown) =>
        Promise.resolve(result).then(resolve, reject)
      return builder
    },
  },
}))

import { PUT, DELETE } from '@/app/api/trainer-schedule-exceptions/week/route'

const AS_TRAINER = { user: { id: 'trainer-1' }, response: null }
const UNAUTHORIZED = async () => {
  const { NextResponse } = await import('next/server')
  return {
    user: null,
    response: NextResponse.json({ error: 'UNAUTHORIZED' }, { status: 401 }),
  }
}

const WEEK = [
  '2027-01-04', // 月
  '2027-01-05', // 火
  '2027-01-06',
  '2027-01-07',
  '2027-01-08',
  '2027-01-09',
  '2027-01-10', // 日
]

type Iv = { start_time: string; end_time: string }
/** 7 日分の days。overrides に無い日は区間なし */
const weekDays = (overrides: Record<string, Iv[]> = {}) =>
  WEEK.map((date) => ({ date, intervals: overrides[date] ?? [] }))

const putRequest = (body: string) =>
  new NextRequest('http://localhost/api/trainer-schedule-exceptions/week', {
    method: 'PUT',
    body,
    headers: { 'Content-Type': 'application/json' },
  })
const putJson = (body: unknown) => putRequest(JSON.stringify(body))
const deleteRequest = (query: string) =>
  new NextRequest(`http://localhost/api/trainer-schedule-exceptions/week${query}`, {
    method: 'DELETE',
  })

const firstMethods = () => mocks.chains.map((c) => `${c.table}.${c.calls[0]?.method}`)
const argsOf = (i: number, method: string) =>
  mocks.chains[i].calls.find((c) => c.method === method)?.args

// 基本パターン: 月 09:00-12:00、火 09:00-10:00
const PATTERN = [
  { id: 's1', day_of_week: 1, start_time: '09:00:00', end_time: '12:00:00', is_available: true },
  { id: 's2', day_of_week: 2, start_time: '09:00:00', end_time: '10:00:00', is_available: true },
]

beforeEach(() => {
  mocks.requireTrainer.mockReset()
  mocks.requireTrainer.mockResolvedValue(AS_TRAINER)
  mocks.chains.length = 0
  mocks.results = []
})

describe('PUT /api/trainer-schedule-exceptions/week（検証）', () => {
  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockReset()
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await PUT(putJson({ week_start: WEEK[0], days: weekDays(), apply_to_pattern: false }))
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it('不正な JSON は 400', async () => {
    const res = await PUT(putRequest('{not json'))
    expect(res.status).toBe(400)
    expect(mocks.chains).toHaveLength(0)
  })

  const base = { week_start: WEEK[0], days: weekDays(), apply_to_pattern: false }
  it.each([
    ['body が null', null],
    ['week_start なし', { ...base, week_start: undefined }],
    ['week_start が月曜でない', { ...base, week_start: '2027-01-05' }],
    ['week_start が不正', { ...base, week_start: '2027-02-30' }],
    ['apply_to_pattern なし', { ...base, apply_to_pattern: undefined }],
    ['apply_to_pattern が文字列', { ...base, apply_to_pattern: 'true' }],
    ['days が配列でない', { ...base, days: {} }],
    ['days が 6 日', { ...base, days: weekDays().slice(0, 6) }],
    ['別の週の日付', { ...base, days: [...weekDays().slice(0, 6), { date: '2027-01-11', intervals: [] }] }],
    ['日付の重複', { ...base, days: [...weekDays().slice(0, 6), { date: WEEK[0], intervals: [] }] }],
    ['intervals が配列でない', { ...base, days: weekDays().map((d, i) => (i === 0 ? { ...d, intervals: null } : d)) }],
    ['30 分刻みでない', { ...base, days: weekDays({ [WEEK[0]]: [{ start_time: '09:15', end_time: '10:00' }] }) }],
    ['24:00 を超える', { ...base, days: weekDays({ [WEEK[0]]: [{ start_time: '23:00', end_time: '24:30' }] }) }],
    ['start >= end', { ...base, days: weekDays({ [WEEK[0]]: [{ start_time: '10:00', end_time: '10:00' }] }) }],
    ['時刻が文字列でない', { ...base, days: weekDays({ [WEEK[0]]: [{ start_time: 9, end_time: '10:00' } as unknown as Iv] }) }],
  ])('%s は 400 で DB に触れない', async (_name, body) => {
    const res = await PUT(putJson(body))
    expect(res.status).toBe(400)
    expect(typeof (await res.json()).error).toBe('string')
    expect(mocks.chains).toHaveLength(0)
  })
})

describe('PUT /api/trainer-schedule-exceptions/week（apply_to_pattern=false）', () => {
  it('基本パターンとの差分を 7 日分の例外として置き換える（insert → 旧 id を delete）', async () => {
    mocks.results = [
      { data: PATTERN, error: null }, // trainer_schedules（パターン）
      { data: [{ id: 'old-1' }, { id: 'old-2' }], error: null }, // 既存の例外 id
      {
        data: [
          { id: 'n3', exception_date: '2027-01-05', start_time: '09:00:00', kind: 'off' },
          { id: 'n2', exception_date: '2027-01-04', start_time: '15:00:00', kind: 'custom' },
          { id: 'n1', exception_date: '2027-01-04', start_time: '09:00:00', kind: 'off' },
        ],
        error: null,
      },
      { error: null }, // 旧 id の delete
    ]
    const res = await PUT(
      putJson({
        week_start: WEEK[0],
        // 順不同で送ってよい。月: 10:00-12:00 と 15:00-16:00（接する区間は結合）、火: なし、水: 同じ（パターン無し）
        days: [...weekDays({
          [WEEK[0]]: [
            { start_time: '15:00', end_time: '15:30' },
            { start_time: '10:00', end_time: '12:00' },
            { start_time: '15:30:00', end_time: '16:00:00' },
          ],
        })].reverse(),
        apply_to_pattern: false,
      })
    )
    expect(res.status).toBe(200)
    const json = await res.json()
    expect(json.status).toBe('ok')
    expect(json.data.schedules).toEqual(PATTERN)
    expect(json.data.exceptions.map((r: { id: string }) => r.id)).toEqual(['n1', 'n2', 'n3'])

    expect(firstMethods()).toEqual([
      'trainer_schedules.select',
      'trainer_schedule_exceptions.select',
      'trainer_schedule_exceptions.insert',
      'trainer_schedule_exceptions.delete',
    ])
    expect(argsOf(0, 'eq')).toEqual(['trainer_id', 'trainer-1'])

    // 既存の例外は 7 日分を kind を問わず対象にする
    expect(argsOf(1, 'eq')).toEqual(['trainer_id', 'trainer-1'])
    expect(argsOf(1, 'in')).toEqual(['exception_date', WEEK])

    expect(argsOf(2, 'insert')).toEqual([
      [
        { exception_date: '2027-01-04', start_time: '09:00:00', end_time: '10:00:00', kind: 'off', trainer_id: 'trainer-1' },
        { exception_date: '2027-01-04', start_time: '15:00:00', end_time: '16:00:00', kind: 'custom', trainer_id: 'trainer-1' },
        { exception_date: '2027-01-05', start_time: '09:00:00', end_time: '10:00:00', kind: 'off', trainer_id: 'trainer-1' },
      ],
    ])

    expect(argsOf(3, 'eq')).toEqual(['trainer_id', 'trainer-1'])
    expect(argsOf(3, 'in')).toEqual(['id', ['old-1', 'old-2']])
  })

  it('パターンと同じ週なら insert せず、既存の例外を消すだけ', async () => {
    mocks.results = [
      { data: PATTERN, error: null },
      { data: [{ id: 'old-1' }], error: null },
      { error: null },
    ]
    const res = await PUT(
      putJson({
        week_start: WEEK[0],
        days: weekDays({
          [WEEK[0]]: [{ start_time: '09:00', end_time: '12:00' }],
          [WEEK[1]]: [{ start_time: '09:00', end_time: '10:00' }],
        }),
        apply_to_pattern: false,
      })
    )
    expect(res.status).toBe(200)
    expect((await res.json()).data.exceptions).toEqual([])
    expect(firstMethods()).toEqual([
      'trainer_schedules.select',
      'trainer_schedule_exceptions.select',
      'trainer_schedule_exceptions.delete',
    ])
  })

  it('既存の例外が無く差分も無ければ select だけ', async () => {
    mocks.results = [{ data: [], error: null }, { data: [], error: null }]
    const res = await PUT(putJson({ week_start: WEEK[0], days: weekDays(), apply_to_pattern: false }))
    expect(res.status).toBe(200)
    expect(firstMethods()).toEqual(['trainer_schedules.select', 'trainer_schedule_exceptions.select'])
  })

  it('24:00 終端の custom を書ける', async () => {
    mocks.results = [
      { data: [], error: null },
      { data: [], error: null },
      { data: [{ id: 'n1', exception_date: '2027-01-10', start_time: '22:00:00' }], error: null },
    ]
    const res = await PUT(
      putJson({
        week_start: WEEK[0],
        days: weekDays({ [WEEK[6]]: [{ start_time: '22:00', end_time: '24:00' }] }),
        apply_to_pattern: false,
      })
    )
    expect(res.status).toBe(200)
    expect(argsOf(2, 'insert')).toEqual([
      [{ exception_date: '2027-01-10', start_time: '22:00:00', end_time: '24:00:00', kind: 'custom', trainer_id: 'trainer-1' }],
    ])
  })

  it('パターンの取得に失敗したら 500 で例外に触れない', async () => {
    mocks.results = [{ data: null, error: { message: 'boom' } }]
    const res = await PUT(putJson({ week_start: WEEK[0], days: weekDays(), apply_to_pattern: false }))
    expect(res.status).toBe(500)
    expect(mocks.chains).toHaveLength(1)
  })

  it('insert 失敗なら既存の例外を消さずに 500', async () => {
    mocks.results = [
      { data: PATTERN, error: null },
      { data: [{ id: 'old-1' }], error: null },
      { data: null, error: { message: 'insert failed' } },
    ]
    const res = await PUT(putJson({ week_start: WEEK[0], days: weekDays(), apply_to_pattern: false }))
    expect(res.status).toBe(500)
    expect(firstMethods()).toEqual([
      'trainer_schedules.select',
      'trainer_schedule_exceptions.select',
      'trainer_schedule_exceptions.insert',
    ])
  })

  it('旧行の delete 失敗なら新規行の削除を試みて 500', async () => {
    mocks.results = [
      { data: PATTERN, error: null },
      { data: [{ id: 'old-1' }], error: null },
      { data: [{ id: 'n1', exception_date: '2027-01-04', start_time: '09:00:00' }], error: null },
      { error: { message: 'delete failed' } },
      { error: null },
    ]
    const res = await PUT(putJson({ week_start: WEEK[0], days: weekDays(), apply_to_pattern: false }))
    expect(res.status).toBe(500)
    expect(mocks.chains).toHaveLength(5)
    expect(argsOf(4, 'eq')).toEqual(['trainer_id', 'trainer-1'])
    expect(argsOf(4, 'in')).toEqual(['id', ['n1']])
  })
})

describe('PUT /api/trainer-schedule-exceptions/week（apply_to_pattern=true）', () => {
  it('基本パターンを週の内容で置き換え、その週の例外を削除する', async () => {
    const inserted = [
      { id: 'p2', day_of_week: 1, start_time: '10:00:00' },
      { id: 'p1', day_of_week: 0, start_time: '22:00:00' },
    ]
    mocks.results = [
      { data: [{ id: 's1' }, { id: 's2' }], error: null }, // 既存パターン id
      { data: inserted, error: null }, // insert
      { error: null }, // 旧パターンの delete
      { error: null }, // 週の例外の delete
    ]
    const res = await PUT(
      putJson({
        week_start: WEEK[0],
        days: weekDays({
          [WEEK[0]]: [{ start_time: '10:00', end_time: '12:00' }],
          [WEEK[6]]: [{ start_time: '22:00', end_time: '24:00' }],
        }),
        apply_to_pattern: true,
      })
    )
    expect(res.status).toBe(200)
    const json = await res.json()
    expect(json).toEqual({
      status: 'ok',
      data: {
        schedules: [
          { id: 'p1', day_of_week: 0, start_time: '22:00:00' },
          { id: 'p2', day_of_week: 1, start_time: '10:00:00' },
        ],
        exceptions: [],
      },
    })

    expect(firstMethods()).toEqual([
      'trainer_schedules.select',
      'trainer_schedules.insert',
      'trainer_schedules.delete',
      'trainer_schedule_exceptions.delete',
    ])
    // 曜日 → 開始の昇順（日曜 = 0 が先頭）
    expect(argsOf(1, 'insert')).toEqual([
      [
        { day_of_week: 0, start_time: '22:00:00', end_time: '24:00:00', is_available: true, trainer_id: 'trainer-1' },
        { day_of_week: 1, start_time: '10:00:00', end_time: '12:00:00', is_available: true, trainer_id: 'trainer-1' },
      ],
    ])
    expect(argsOf(2, 'in')).toEqual(['id', ['s1', 's2']])
    expect(argsOf(3, 'eq')).toEqual(['trainer_id', 'trainer-1'])
    expect(argsOf(3, 'in')).toEqual(['exception_date', WEEK])
  })

  it('全日なしなら insert せず、パターンと例外を消す', async () => {
    mocks.results = [{ data: [{ id: 's1' }], error: null }, { error: null }, { error: null }]
    const res = await PUT(putJson({ week_start: WEEK[0], days: weekDays(), apply_to_pattern: true }))
    expect(res.status).toBe(200)
    expect((await res.json()).data).toEqual({ schedules: [], exceptions: [] })
    expect(firstMethods()).toEqual([
      'trainer_schedules.select',
      'trainer_schedules.delete',
      'trainer_schedule_exceptions.delete',
    ])
  })

  it('パターンの置き換えに失敗したら 500 で例外に触れない', async () => {
    mocks.results = [
      { data: [{ id: 's1' }], error: null },
      { data: null, error: { message: 'insert failed' } },
    ]
    const res = await PUT(
      putJson({
        week_start: WEEK[0],
        days: weekDays({ [WEEK[0]]: [{ start_time: '10:00', end_time: '12:00' }] }),
        apply_to_pattern: true,
      })
    )
    expect(res.status).toBe(500)
    expect(mocks.chains.some((c) => c.table === 'trainer_schedule_exceptions')).toBe(false)
  })

  it('例外の削除に失敗したら 500（パターンは更新済みと伝える）', async () => {
    mocks.results = [
      { data: [], error: null },
      { data: [{ id: 'p1', day_of_week: 1, start_time: '10:00:00' }], error: null },
      { error: { message: 'delete failed' } },
    ]
    const res = await PUT(
      putJson({
        week_start: WEEK[0],
        days: weekDays({ [WEEK[0]]: [{ start_time: '10:00', end_time: '12:00' }] }),
        apply_to_pattern: true,
      })
    )
    expect(res.status).toBe(500)
    expect((await res.json()).error).toContain('基本パターンは更新しました')
  })
})

describe('DELETE /api/trainer-schedule-exceptions/week', () => {
  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockReset()
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await DELETE(deleteRequest(`?week_start=${WEEK[0]}`))
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it.each([[''], ['?week_start=2027-01-05'], ['?week_start=2027-13-01'], ['?week_start=x']])(
    'week_start が不正・月曜でなければ 400（%s）',
    async (query) => {
      const res = await DELETE(deleteRequest(query))
      expect(res.status).toBe(400)
      expect(mocks.chains).toHaveLength(0)
    }
  )

  it('その週 7 日の自分の例外を削除する', async () => {
    mocks.results = [{ error: null }]
    const res = await DELETE(deleteRequest(`?week_start=${WEEK[0]}`))
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'ok' })
    expect(firstMethods()).toEqual(['trainer_schedule_exceptions.delete'])
    expect(argsOf(0, 'eq')).toEqual(['trainer_id', 'trainer-1'])
    expect(argsOf(0, 'in')).toEqual(['exception_date', WEEK])
  })

  it('年をまたぐ週', async () => {
    mocks.results = [{ error: null }]
    const res = await DELETE(deleteRequest('?week_start=2026-12-28'))
    expect(res.status).toBe(200)
    expect(argsOf(0, 'in')).toEqual([
      'exception_date',
      ['2026-12-28', '2026-12-29', '2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02', '2027-01-03'],
    ])
  })

  it('DB エラーは 500', async () => {
    mocks.results = [{ error: { message: 'boom' } }]
    const res = await DELETE(deleteRequest(`?week_start=${WEEK[0]}`))
    expect(res.status).toBe(500)
  })
})
