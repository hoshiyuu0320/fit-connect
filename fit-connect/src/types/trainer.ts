export type Trainer = {
  id: string
  name: string
  email: string
  // profile-images バケットの `パス#元ファイル名` 形式で保存へ移行済み。
  // レガシー行はフルURL、Google OAuth 由来の外部URL（lh3.googleusercontent.com）も共存する。
  // 表示は src/lib/supabase/storagePaths.ts のヘルパー経由で行うこと。
  profile_image_url: string | null
  subscription_plan: 'free' | 'pro' | 'business'
  trial_ends_at: string | null
  // 予約の設定（20261218000300。NOT NULL DEFAULT。古い select の結果に無い場合があるので optional）
  booking_session_minutes?: number
  booking_buffer_minutes?: number
  booking_cancel_deadline_hours?: number
  booking_window_weeks?: number
  created_at: string
  updated_at: string
}

export type UpdateTrainerParams = {
  id: string
  name?: string
  email?: string
  profileImageUrl?: string | null  // パス保存へ移行（レガシー行はフルURL共存）
}

/** 予約の設定（trainers の booking_* 列）。値は DB の CHECK と同じ集合 */
export type BookingSettings = {
  booking_session_minutes: number       // 30 / 45 / 60 / 90 / 120
  booking_buffer_minutes: number        // 0 / 5 / 10 / 15 / 30
  booking_cancel_deadline_hours: number // 12 / 24 / 48 / 72
  booking_window_weeks: number          // 1〜12（#148 では表示のみ・API から変更不可）
}

/** PUT /api/trainers/booking-settings の body（booking_window_weeks は受け付けない） */
export type UpdateBookingSettingsParams = Pick<
  BookingSettings,
  'booking_session_minutes' | 'booking_buffer_minutes' | 'booking_cancel_deadline_hours'
>
