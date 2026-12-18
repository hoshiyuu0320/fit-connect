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

import { GET, PUT } from '@/app/api/trainer-schedules/route'

const AS_TRAINER = { user: { id: 'trainer-1' }, response: null }
const UNAUTHORIZED = async () => {
  const { NextResponse } = await import('next/server')
  return {
    user: null,
    response: NextResponse.json({ error: 'UNAUTHORIZED' }, { status: 401 }),
  }
}

const putRequest = (body: string) =>
  new NextRequest('http://localhost/api/trainer-schedules', {
    method: 'PUT',
    body,
    headers: { 'Content-Type': 'application/json' },
  })
const putJson = (body: unknown) => putRequest(JSON.stringify(body))

const methodsOf = (i: number) => mocks.chains[i].calls.map((c) => c.method)
const argsOf = (i: number, method: string) =>
  mocks.chains[i].calls.find((c) => c.method === method)?.args

beforeEach(() => {
  mocks.requireTrainer.mockReset()
  mocks.chains.length = 0
  mocks.results = []
})

describe('GET /api/trainer-schedules', () => {
  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await GET()
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it('day_of_week → start_time 昇順で取得し { data } を返す', async () => {
    mocks.requireTrainer.mockResolvedValue(AS_TRAINER)
    mocks.results = [{ data: [{ id: 'a' }], error: null }]
    const res = await GET()
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ data: [{ id: 'a' }] })
    const orders = mocks.chains[0].calls.filter((c) => c.method === 'order')
    expect(orders.map((c) => c.args)).toEqual([
      ['day_of_week', { ascending: true }],
      ['start_time', { ascending: true }],
    ])
    expect(argsOf(0, 'eq')).toEqual(['trainer_id', 'trainer-1'])
  })

  it('DB エラーは 500', async () => {
    mocks.requireTrainer.mockResolvedValue(AS_TRAINER)
    mocks.results = [{ data: null, error: { message: 'boom' } }]
    const res = await GET()
    expect(res.status).toBe(500)
  })
})

describe('PUT /api/trainer-schedules', () => {
  beforeEach(() => {
    mocks.requireTrainer.mockResolvedValue(AS_TRAINER)
  })

  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockReset()
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await PUT(putJson({ schedules: [] }))
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it('不正な JSON は 400', async () => {
    const res = await PUT(putRequest('{not json'))
    expect(res.status).toBe(400)
    expect(mocks.chains).toHaveLength(0)
  })

  it.each([[{}], [{ schedules: 'x' }], [null], [[]]])(
    'schedules が配列でなければ 400（%j）',
    async (body) => {
      const res = await PUT(putJson(body))
      expect(res.status).toBe(400)
      expect(mocks.chains).toHaveLength(0)
    }
  )

  it('検証エラーは 400 で DB に触れない', async () => {
    const res = await PUT(
      putJson({
        schedules: [
          { day_of_week: 1, start_time: '10:00', end_time: '09:00', is_available: true },
        ],
      })
    )
    expect(res.status).toBe(400)
    expect((await res.json()).error).toContain('schedules[0]')
    expect(mocks.chains).toHaveLength(0)
  })

  it('既存 id 取得 → 結合済み行を insert → 旧 id を delete', async () => {
    mocks.results = [
      { data: [{ id: 'old-1' }, { id: 'old-2' }], error: null },
      {
        data: [
          { id: 'n2', day_of_week: 2, start_time: '09:00:00' },
          { id: 'n1', day_of_week: 1, start_time: '09:00:00' },
        ],
        error: null,
      },
      { error: null },
    ]
    const res = await PUT(
      putJson({
        schedules: [
          { day_of_week: 1, start_time: '09:00', end_time: '12:00', is_available: true },
          { day_of_week: 1, start_time: '12:00', end_time: '13:00', is_available: true },
          { day_of_week: 2, start_time: '09:00', end_time: '24:00', is_available: true },
          { day_of_week: 0, start_time: '09:00', end_time: '18:00', is_available: false },
        ],
      })
    )
    expect(res.status).toBe(200)
    const json = await res.json()
    expect(json.status).toBe('ok')
    expect(json.data.map((r: { id: string }) => r.id)).toEqual(['n1', 'n2'])

    expect(mocks.chains).toHaveLength(3)
    expect(methodsOf(0)[0]).toBe('select')
    expect(argsOf(0, 'eq')).toEqual(['trainer_id', 'trainer-1'])

    expect(methodsOf(1)[0]).toBe('insert')
    expect(argsOf(1, 'insert')).toEqual([
      [
        { day_of_week: 1, start_time: '09:00:00', end_time: '13:00:00', is_available: true, trainer_id: 'trainer-1' },
        { day_of_week: 2, start_time: '09:00:00', end_time: '24:00:00', is_available: true, trainer_id: 'trainer-1' },
      ],
    ])

    expect(methodsOf(2)[0]).toBe('delete')
    expect(argsOf(2, 'eq')).toEqual(['trainer_id', 'trainer-1'])
    expect(argsOf(2, 'in')).toEqual(['id', ['old-1', 'old-2']])
  })

  it('全曜日休業なら insert せず既存を delete する', async () => {
    mocks.results = [{ data: [{ id: 'old-1' }], error: null }, { error: null }]
    const res = await PUT(
      putJson({
        schedules: [
          { day_of_week: 1, start_time: '09:00', end_time: '18:00', is_available: false },
        ],
      })
    )
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'ok', data: [] })
    expect(mocks.chains.map((c) => c.calls[0].method)).toEqual(['select', 'delete'])
  })

  it('insert 失敗なら既存行を消さずに 500', async () => {
    mocks.results = [
      { data: [{ id: 'old-1' }], error: null },
      { data: null, error: { message: 'insert failed' } },
    ]
    const res = await PUT(
      putJson({
        schedules: [
          { day_of_week: 1, start_time: '09:00', end_time: '18:00', is_available: true },
        ],
      })
    )
    expect(res.status).toBe(500)
    expect(mocks.chains.map((c) => c.calls[0].method)).toEqual(['select', 'insert'])
  })

  it('旧行の delete 失敗なら新規行の削除を試みて 500', async () => {
    mocks.results = [
      { data: [{ id: 'old-1' }], error: null },
      { data: [{ id: 'n1', day_of_week: 1, start_time: '09:00:00' }], error: null },
      { error: { message: 'delete failed' } },
      { error: null },
    ]
    const res = await PUT(
      putJson({
        schedules: [
          { day_of_week: 1, start_time: '09:00', end_time: '18:00', is_available: true },
        ],
      })
    )
    expect(res.status).toBe(500)
    expect(mocks.chains).toHaveLength(4)
    expect(argsOf(3, 'in')).toEqual(['id', ['n1']])
  })
})
