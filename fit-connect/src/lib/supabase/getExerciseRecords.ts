import { supabase } from '@/lib/supabase'
import type { ExerciseRecord, GetExerciseRecordsParams, GetExerciseRecordsResult } from '@/types/client'

export const getExerciseRecords = async ({
  clientId,
  limit = 20,
  offset = 0,
  withSourceMessage = false,
}: GetExerciseRecordsParams): Promise<GetExerciseRecordsResult> => {
  // withSourceMessage のときは元のメッセージ（タグと本文）も embed する。
  // FK は exercise_records.message_id → messages.id の1本。トレーナーが RLS で読めるのは
  // 自分が送受信したメッセージだけなので、読めない行の source_message は null になる。
  // レポート画面など他の呼び出しは embed しない（データを増やさないため）
  const columns = withSourceMessage ? '*, source_message:messages(tags, content)' : '*'

  const { data, error, count } = await supabase
    .from('exercise_records')
    // columns は2通りのどちらかで、supabase-js は文字列の和の型を解析できないので、行の型を明示する
    .select<string, ExerciseRecord>(columns, { count: 'exact' })
    .eq('client_id', clientId)
    .order('recorded_at', { ascending: false })
    .range(offset, offset + limit - 1)

  if (error) {
    console.error('運動記録取得エラー：', error)
    throw error
  }

  return {
    data: data || [],
    count: count || 0,
  }
}
