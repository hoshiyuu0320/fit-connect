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

vi.mock('@/lib/api/guards', async () => {
  const { NextResponse } = await import('next/server')
  return {
    requireTrainer: mocks.requireTrainer,
    notFoundResponse: () => NextResponse.json({ error: 'NOT_FOUND' }, { status: 404 }),
  }
})

vi.mock('@/lib/supabaseAdmin', () => ({
  supabaseAdmin: {
    from: (table: string) => {
      const record: ChainRecord = { table, calls: [] }
      mocks.chains.push(record)
      const result: Result = mocks.results.shift() ?? { data: null, error: null }
      const builder: Record<string, unknown> = {}
      for (const method of ['select', 'update', 'eq']) {
        builder[method] = (...args: unknown[]) => {
          record.calls.push({ method, args })
          return builder
        }
      }
      builder.maybeSingle = () => {
        record.calls.push({ method: 'maybeSingle', args: [] })
        return Promise.resolve(result)
      }
      return builder
    },
  },
}))

import { GET, PUT } from '@/app/api/trainers/booking-settings/route'

const AS_TRAINER = { user: { id: 'trainer-1' }, response: null }
const UNAUTHORIZED = async () => {
  const { NextResponse } = await import('next/server')
  return {
    user: null,
    response: NextResponse.json({ error: 'UNAUTHORIZED' }, { status: 401 }),
  }
}
const SETTINGS = {
  booking_session_minutes: 60,
  booking_buffer_minutes: 0,
  booking_cancel_deadline_hours: 24,
  booking_window_weeks: 4,
}
const COLUMNS =
  'booking_session_minutes, booking_buffer_minutes, booking_cancel_deadline_hours, booking_window_weeks'

const putRequest = (body: string) =>
  new NextRequest('http://localhost/api/trainers/booking-settings', {
    method: 'PUT',
    body,
    headers: { 'Content-Type': 'application/json' },
  })
const putJson = (body: unknown) => putRequest(JSON.stringify(body))
const argsOf = (i: number, method: string) =>
  mocks.chains[i].calls.find((c) => c.method === method)?.args

beforeEach(() => {
  mocks.requireTrainer.mockReset()
  mocks.requireTrainer.mockResolvedValue(AS_TRAINER)
  mocks.chains.length = 0
  mocks.results = []
})

describe('GET /api/trainers/booking-settings', () => {
  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockReset()
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await GET()
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it('自分の行の 4 項目を { data } で返す', async () => {
    mocks.results = [{ data: SETTINGS, error: null }]
    const res = await GET()
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ data: SETTINGS })
    expect(mocks.chains[0].table).toBe('trainers')
    expect(argsOf(0, 'select')).toEqual([COLUMNS])
    expect(argsOf(0, 'eq')).toEqual(['id', 'trainer-1'])
  })

  it('行が無ければ 404', async () => {
    mocks.results = [{ data: null, error: null }]
    const res = await GET()
    expect(res.status).toBe(404)
  })

  it('DB エラーは 500', async () => {
    mocks.results = [{ data: null, error: { message: 'boom' } }]
    const res = await GET()
    expect(res.status).toBe(500)
  })
})

describe('PUT /api/trainers/booking-settings', () => {
  it('未認証なら 401 で DB に触れない', async () => {
    mocks.requireTrainer.mockReset()
    mocks.requireTrainer.mockImplementation(UNAUTHORIZED)
    const res = await PUT(putJson({ booking_session_minutes: 90 }))
    expect(res.status).toBe(401)
    expect(mocks.chains).toHaveLength(0)
  })

  it('不正な JSON は 400', async () => {
    const res = await PUT(putRequest('{not json'))
    expect(res.status).toBe(400)
    expect(mocks.chains).toHaveLength(0)
  })

  it.each([
    [{ booking_session_minutes: 50 }],
    [{ booking_session_minutes: '60' }],
    [{ booking_buffer_minutes: 20 }],
    [{ booking_cancel_deadline_hours: 36 }],
    [{ booking_session_minutes: 60, booking_buffer_minutes: -5 }],
    [{}],
    [{ booking_window_weeks: 8 }],
    [null],
    [[]],
  ])('検証エラーは 400 で DB に触れない（%j）', async (body) => {
    const res = await PUT(putJson(body))
    expect(res.status).toBe(400)
    expect(mocks.chains).toHaveLength(0)
  })

  it('3 項目を更新し、更新後の 4 項目を返す（booking_window_weeks は無視）', async () => {
    const updated = {
      booking_session_minutes: 90,
      booking_buffer_minutes: 15,
      booking_cancel_deadline_hours: 48,
      booking_window_weeks: 4,
    }
    mocks.results = [{ data: updated, error: null }]
    const res = await PUT(
      putJson({
        booking_session_minutes: 90,
        booking_buffer_minutes: 15,
        booking_cancel_deadline_hours: 48,
        booking_window_weeks: 12,
      })
    )
    expect(res.status).toBe(200)
    expect(await res.json()).toEqual({ status: 'ok', data: updated })

    expect(mocks.chains).toHaveLength(1)
    expect(mocks.chains[0].table).toBe('trainers')
    const [patch] = argsOf(0, 'update') as [Record<string, unknown>]
    expect(patch).toMatchObject({
      booking_session_minutes: 90,
      booking_buffer_minutes: 15,
      booking_cancel_deadline_hours: 48,
    })
    expect(patch).not.toHaveProperty('booking_window_weeks')
    expect(typeof patch.updated_at).toBe('string')
    expect(argsOf(0, 'eq')).toEqual(['id', 'trainer-1'])
    expect(argsOf(0, 'select')).toEqual([COLUMNS])
  })

  it('部分更新（1 項目だけ）', async () => {
    mocks.results = [{ data: { ...SETTINGS, booking_buffer_minutes: 10 }, error: null }]
    const res = await PUT(putJson({ booking_buffer_minutes: 10 }))
    expect(res.status).toBe(200)
    const [patch] = argsOf(0, 'update') as [Record<string, unknown>]
    expect(Object.keys(patch).sort()).toEqual(['booking_buffer_minutes', 'updated_at'])
  })

  it('行が無ければ 404', async () => {
    mocks.results = [{ data: null, error: null }]
    const res = await PUT(putJson({ booking_session_minutes: 30 }))
    expect(res.status).toBe(404)
  })

  it('DB エラーは 500', async () => {
    mocks.results = [{ data: null, error: { message: 'boom' } }]
    const res = await PUT(putJson({ booking_session_minutes: 30 }))
    expect(res.status).toBe(500)
  })
})
