// 1曜日に複数行（受付時間帯）を持てる。休業日は行なし。
// end_time は "24:00:00" を取りうる
export type TrainerSchedule = {
  id: string
  trainer_id: string
  day_of_week: number    // 0=日, 1=月, ..., 6=土
  start_time: string     // "HH:mm:ss"
  end_time: string       // "HH:mm:ss"
  is_available: boolean
  created_at: string
  updated_at: string
}

export type UpsertScheduleItem = {
  day_of_week: number
  start_time: string
  end_time: string
  is_available: boolean
}

export type ScheduleFormItem = {
  dayOfWeek: number
  label: string
  isAvailable: boolean
  startTime: string
  endTime: string
}

export type TrainerScheduleExceptionKind = 'off'

// 日付単位の例外（休業日など）
export type TrainerScheduleException = {
  id: string
  trainer_id: string
  exception_date: string      // "YYYY-MM-DD"
  start_time: string | null   // "HH:mm:ss"（null = 終日）
  end_time: string | null     // "HH:mm:ss"（null = 終日）
  kind: TrainerScheduleExceptionKind
  created_at: string
  updated_at: string
}
