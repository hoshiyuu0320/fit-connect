import { NextRequest, NextResponse } from 'next/server'
import { requireTrainer } from '@/lib/api/guards'
import { addDays, isValidDateString } from '@/lib/schedule/exceptions'
import { getTrainerScheduleExceptions } from '@/lib/supabase/getTrainerScheduleExceptions'

/** 1回で取得できる日数（from〜to の両端を含む） */
const MAX_RANGE_DAYS = 62

/**
 * 日付単位の例外を期間で取得する。
 * query: from=YYYY-MM-DD&to=YYYY-MM-DD（両端含む。from <= to、最大 62 日）
 * → { data: TrainerScheduleException[] }（exception_date → start_time 昇順）
 */
export async function GET(request: NextRequest) {
  const auth = await requireTrainer()
  if (auth.response) return auth.response
  const trainerId = auth.user.id

  const from = request.nextUrl.searchParams.get('from')
  const to = request.nextUrl.searchParams.get('to')
  if (!isValidDateString(from) || !isValidDateString(to)) {
    return NextResponse.json(
      { error: 'from / to は YYYY-MM-DD 形式の日付で指定してください' },
      { status: 400 }
    )
  }
  if (from > to) {
    return NextResponse.json(
      { error: 'from は to 以前の日付にしてください' },
      { status: 400 }
    )
  }
  if (addDays(from, MAX_RANGE_DAYS - 1) < to) {
    return NextResponse.json(
      { error: `期間は ${MAX_RANGE_DAYS} 日以内で指定してください` },
      { status: 400 }
    )
  }

  try {
    const data = await getTrainerScheduleExceptions(trainerId, from, to)
    return NextResponse.json({ data })
  } catch {
    return NextResponse.json(
      { error: 'Failed to fetch schedule exceptions' },
      { status: 500 }
    )
  }
}
