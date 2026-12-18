'use client'

import { useEffect, useState } from 'react'
import { useRouter } from 'next/navigation'
import { supabase } from '@/lib/supabase'
import { getTrainerDetail } from '@/lib/supabase/getTrainerDetail'
import { useUserStore } from '@/store/userStore'
import { useTriageBadgeStore } from '@/store/triageBadgeStore'
import { ProfileSection } from '@/components/settings/ProfileSection'
import { ScheduleSection } from '@/components/settings/schedule/ScheduleSection'
import { BookingSettingsSection } from '@/components/settings/schedule/BookingSettingsSection'
import { NotificationSection } from '@/components/settings/NotificationSection'
import { BillingSection } from '@/components/settings/BillingSection'
import { AccountSection } from '@/components/settings/AccountSection'
import type { Trainer } from '@/types/trainer'

export default function SettingsPage() {
  const router = useRouter()
  const [trainer, setTrainer] = useState<Trainer | null>(null)
  const [loading, setLoading] = useState(true)

  useEffect(() => {
    const fetchTrainerData = async () => {
      setLoading(true)

      try {
        const {
          data: { user },
        } = await supabase.auth.getUser()

        if (!user) {
          router.push('/login')
          return
        }

        const trainerData = await getTrainerDetail(user.id)
        setTrainer(trainerData)
      } catch (error) {
        console.error('設定ページデータ取得エラー:', error)
        router.push('/login')
      } finally {
        setLoading(false)
      }
    }

    fetchTrainerData()
  }, [router])

  if (loading) {
    return (
      <div className="flex items-center justify-center h-[calc(100vh-48px)]">
        <div className="animate-spin rounded-full h-12 w-12 border-4 border-blue-600 border-t-transparent"></div>
      </div>
    )
  }

  if (!trainer) {
    return (
      <div className="flex items-center justify-center h-[calc(100vh-48px)]">
        <div className="text-gray-600">設定情報を読み込めませんでした</div>
      </div>
    )
  }

  const handleUpdate = async () => {
    const {
      data: { user },
    } = await supabase.auth.getUser()
    if (user) {
      const trainerData = await getTrainerDetail(user.id)
      setTrainer(trainerData)
    }
  }

  const handleLogout = async () => {
    await supabase.auth.signOut()
    useUserStore.getState().clearUser()
    // クライアント側の遷移ではストアが残るので、次にログインしたアカウントに前の「今日の対応」の人数を出さない
    useTriageBadgeStore.getState().reset()
    router.push('/login')
  }

  return (
    <main className="h-[calc(100vh-48px)] overflow-y-auto bg-gray-50">
      {/* 設定列の中身を 896px にする（p-6 の左右 24px を足して 944px） */}
      <div className="max-w-[944px] mx-auto p-6 space-y-6">
        {/* ヘッダー */}
        <div className="mb-8">
          <h1 className="text-2xl font-bold text-gray-900">設定</h1>
        </div>

        {/* プロフィール情報 */}
        <ProfileSection trainer={trainer} onUpdate={handleUpdate} />

        {/* 対応スケジュール */}
        <ScheduleSection trainer={trainer} />

        {/* 予約設定 */}
        <BookingSettingsSection />

        {/* 通知設定 */}
        <NotificationSection trainerId={trainer.id} />

        {/* プラン・お支払い */}
        <BillingSection />

        {/* アカウント管理 */}
        <AccountSection onLogout={handleLogout} />
      </div>
    </main>
  )
}
