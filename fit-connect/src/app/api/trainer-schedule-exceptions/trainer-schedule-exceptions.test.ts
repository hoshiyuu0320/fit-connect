import { describe, it, expect, vi, beforeEach } from 'vitest'
import { NextRequest } from 'next/server'

type Call = { method: string; args: unknown[] }
type ChainRecord = { table: string; calls: Call[] }
type Result = { data?: unknown; error: unknown }

const mocks = vi.hoisted(() => ({
  requireTrainer: vi.fn(),
  chains: [] as Array<{ table: string; calls: Array<{ method: string; args: unknown[] }> }>,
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
      for (const method of ['select', 'eq', 'gte', 'lte', 'order']) {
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

import { GET } from '@/app/api/trainer-schedule-exceptions/route'

const AS_TRAINER = { user: { id: 'trainer-1' }, response: null }
const UNAUTHORIZED = async () => {
  const { NextResponse } = await import('next/server')
  return {
    user: null,
    response: NextResponse.json({ error: 'UNAUTHORIZED' }, { status: 401 }),
  }
}

const getRequest = (query: string) =>
  new NextRequest(`http://localhost/api/trainer-schedule-exceptions${query}`)

const callsOf = (i: number, method: string) =>
  mocks.chains[i].calls.filter((c) => c.method === method).map((c) => c.args)

beforeEach(() => {
  mocks.requireTrainer.mockReset()
  mocks.requireTrainer.mockResolvedValue(AS_TRAINER)
  mocks.chains.length = 0
  mocks.results = []
})

describe('GET /api/trainer-schedule-exceptions', () => {
  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockReset()
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await GET(getRequest('?from=2027-01-04&to=2027-01-10'))
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it.each([
    [''],
    ['?from=2027-01-04'],
    ['?to=2027-01-10'],
    ['?from=2027-1-4&to=2027-01-10'],
    ['?from=2027-02-30&to=2027-03-01'],
    ['?from=2027-01-04&to=tomorrow'],
  ])('日付が不正なら 400（%s）', async (query) => {
    const res = await GET(getRequest(query))
    expect(res.status).toBe(400)
    expect(mocks.chains).toHaveLength(0)
  })

  it('from > to は 400', async () => {
    const res = await GET(getRequest('?from=2027-01-10&to=2027-01-04'))
    expect(res.status).toBe(400)
    expect(mocks.chains).toHaveLength(0)
  })

  it('62 日（両端含む）までは通り、63 日は 400', async () => {
    mocks.results = [{ data: [], error: null }]
    const ok = await GET(getRequest('?from=2027-01-01&to=2027-03-03'))
    expect(ok.status).toBe(200)

    const ng = await GET(getRequest('?from=2027-01-01&to=2027-03-04'))
    expect(ng.status).toBe(400)
    expect(mocks.chains).toHaveLength(1)
  })

  it('自分の行を期間で絞り、日付 → 開始時刻の順で { data } を返す', async () => {
    const rows = [{ id: 'e1' }, { id: 'e2' }]
    mocks.results = [{ data: rows, error: null }]
    const res = await GET(getRequest('?from=2027-01-04&to=2027-01-10'))
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ data: rows })

    expect(mocks.chains[0].table).toBe('trainer_schedule_exceptions')
    expect(callsOf(0, 'eq')).toEqual([['trainer_id', 'trainer-1']])
    expect(callsOf(0, 'gte')).toEqual([['exception_date', '2027-01-04']])
    expect(callsOf(0, 'lte')).toEqual([['exception_date', '2027-01-10']])
    expect(callsOf(0, 'order')).toEqual([
      ['exception_date', { ascending: true }],
      ['start_time', { ascending: true }],
    ])
  })

  it('同じ日（from = to）も取得できる', async () => {
    mocks.results = [{ data: null, error: null }]
    const res = await GET(getRequest('?from=2027-01-04&to=2027-01-04'))
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ data: [] })
  })

  it('DB エラーは 500', async () => {
    mocks.results = [{ data: null, error: { message: 'boom' } }]
    const res = await GET(getRequest('?from=2027-01-04&to=2027-01-10'))
    expect(res.status).toBe(500)
  })
})
