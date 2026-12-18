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

// 'off' = 休み（終日 or 時間帯）、'custom' = その日だけ稼働する時間帯（時間帯必須）
export type TrainerScheduleExceptionKind = 'off' | 'custom'

// 日付単位の例外。その日の稼働 = 曜日の区間 − off ＋ custom（終日 off は丸ごと休み）
export type TrainerScheduleException = {
  id: string
  trainer_id: string
  exception_date: string      // "YYYY-MM-DD"
  start_time: string | null   // "HH:mm:ss"（null = 終日。kind='off' のみ）
  end_time: string | null     // "HH:mm:ss"（"24:00:00" 可。null = 終日。kind='off' のみ）
  kind: TrainerScheduleExceptionKind
  created_at: string
  updated_at: string
}
