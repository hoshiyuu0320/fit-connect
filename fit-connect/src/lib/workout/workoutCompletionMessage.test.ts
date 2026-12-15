import { describe, it, expect } from 'vitest'
import { isWorkoutCompletionMessage } from '@/lib/workout/workoutCompletionMessage'

// Mobile のテスト（fit-connect-mobile/test/features/workout/presentation/workout_completion_message_test.dart）の
// isWorkoutCompletionMessage のグループを、ケースを落とさずに移したもの

/** アプリが完了報告に付けるタグ（Mobile の buildWorkoutCompletionTags） */
const COMPLETION_TAGS = ['#運動:完了']

/**
 * アプリの完了報告の本文の組み立て（Mobile の buildWorkoutCompletionMessage）をそのまま写したもの。
 * Web には組み立ての関数が無いので、テストの中に置く
 */
function buildCompletionContent(
  planTitle: string,
  feedback?: string | null,
  calories?: number | null,
): string {
  const hasCalories = calories != null
  const hasFeedback = feedback != null && feedback !== ''

  let content = `本日のワークアウトプラン「${planTitle}」を達成しました！`
  if (hasCalories || hasFeedback) content += '\n'
  if (hasCalories) content += `\n🔥 消費カロリー: ${calories}kcal`
  if (hasFeedback) content += `\n💬 ${feedback}`
  return content
}

describe('buildCompletionContent（テスト用。アプリの書式を写せているか）', () => {
  it('感想も消費カロリーもなければ1行、どちらかがあれば空行のあとに「🔥」→「💬」の順', () => {
    expect(buildCompletionContent('上半身')).toBe('本日のワークアウトプラン「上半身」を達成しました！')
    expect(buildCompletionContent('上半身', '')).toBe('本日のワークアウトプラン「上半身」を達成しました！')
    expect(buildCompletionContent('上半身', null, 0)).toBe(
      '本日のワークアウトプラン「上半身」を達成しました！\n\n🔥 消費カロリー: 0kcal',
    )
    expect(buildCompletionContent('上半身', 'ラットプルダウンは最後のセットが重かったです。', 280)).toBe(
      '本日のワークアウトプラン「上半身」を達成しました！\n' +
        '\n' +
        '🔥 消費カロリー: 280kcal\n' +
        '💬 ラットプルダウンは最後のセットが重かったです。',
    )
  })
})

describe('isWorkoutCompletionMessage（届いたメッセージが完了報告か。運動のタブで二重を除くのに使う）', () => {
  it('組み立てた完了報告は、感想・消費カロリー・プラン名がどうでも完了報告', () => {
    // 「」を含む名前・空の名前でも崩れない（本文の先頭だけを見る）
    const titles = ['上半身', 'ワークアウトプラン', '「脚」の日', '']
    const feedbacks = [null, '', '良かった', '重かった\n#運動 完了']
    const caloriesList = [null, 0, 280]

    for (const title of titles) {
      for (const feedback of feedbacks) {
        for (const calories of caloriesList) {
          const content = buildCompletionContent(title, feedback, calories)
          expect(isWorkoutCompletionMessage({ tags: COMPLETION_TAGS, content }), content).toBe(true)
        }
      }
    }
  })

  it('2026-02 より前の形（本文の先頭に #運動:完了）も、タグの形を問わず完了報告', () => {
    const content = '#運動:完了 本日のワークアウトプラン「脚の日」を達成しました！'
    for (const tags of [null, [], ['#運動:完了'], ['運動:完了']]) {
      expect(isWorkoutCompletionMessage({ tags, content }), JSON.stringify(tags)).toBe(true)
    }
    // 当時の要件の書式例（プラン名なし）・タグの後ろが改行
    expect(isWorkoutCompletionMessage({ content: '#運動:完了 本日のワークアウトプランを達成しました！' })).toBe(true)
    expect(
      isWorkoutCompletionMessage({ content: '#運動:完了\n本日のワークアウトプラン「脚の日」を達成しました！' }),
    ).toBe(true)
  })

  it('タグが # の無い「運動:完了」・前後に空白があっても、本文が完了報告の形なら完了報告', () => {
    const content = '本日のワークアウトプラン「上半身」を達成しました！'
    expect(isWorkoutCompletionMessage({ tags: ['運動:完了'], content })).toBe(true)
    expect(isWorkoutCompletionMessage({ tags: [' #運動:完了 '], content })).toBe(true)
  })

  it('メッセージ画面で「完了」を含めて送った運動の記録は、タグが #運動:完了 でも完了報告ではない', () => {
    // アプリのタグの付け方（Mobile の parseMessageTags）は、#運動 を含む本文に「完了」があれば
    // 種類を問わず #運動:完了 を付ける。タグだけで決めると、手で送った運動の記録まで除いてしまう。
    // Web には parseMessageTags が無いので、アプリが付けるタグを直に書く。次の3つの本文に #運動:完了 が付くこと（前提）は、
    // Mobile のテスト（workout_completion_message_test.dart の同名のテスト）が parseMessageTags で確かめている
    for (const content of ['#運動:筋トレ スクワット完了 30分', '#運動 ランニング 5km 完了', '#運動:完了 脚の日']) {
      expect(isWorkoutCompletionMessage({ tags: ['#運動:完了'], content }), content).toBe(false)
    }
  })

  it('ほかの記録・タグの無いメッセージ・本文の無いメッセージは完了報告ではない', () => {
    expect(
      isWorkoutCompletionMessage({ tags: ['#運動:筋トレ'], content: '#運動:筋トレ ベンチプレス 60分 350kcal' }),
    ).toBe(false)
    expect(isWorkoutCompletionMessage({ tags: ['#運動:有酸素'], content: '#運動:有酸素 ウォーキング 30分' })).toBe(
      false,
    )
    expect(isWorkoutCompletionMessage({ tags: ['#体重'], content: '#体重 62.4kg' })).toBe(false)
    // 完了報告の本文でも、完了のタグが無いもの（タグ統一の前に送った分。サーバーは記録を作っていない）
    const body = '本日のワークアウトプラン「全身」を達成しました！'
    expect(isWorkoutCompletionMessage({ tags: null, content: body })).toBe(false)
    expect(isWorkoutCompletionMessage({ tags: [], content: body })).toBe(false)
    // 完了のタグがあっても、本文の先頭が完了報告の形でない
    expect(
      isWorkoutCompletionMessage({
        tags: ['#運動:完了'],
        content: '今日は本日のワークアウトプラン「全身」を達成しました！',
      }),
    ).toBe(false)
    expect(isWorkoutCompletionMessage({ tags: ['#運動:完了'], content: null })).toBe(false)
    expect(isWorkoutCompletionMessage()).toBe(false)
  })

  it('タグに文字列でない要素（DB の text[] の NULL）があっても例外を出さず、ほかの要素で決める', () => {
    // Web だけの備え。Mobile は List<String> なので、この形は届かない
    const content = '本日のワークアウトプラン「全身」を達成しました！'
    const withNull = [null, '#運動:完了'] as unknown as string[]
    expect(isWorkoutCompletionMessage({ tags: withNull, content })).toBe(true)
    expect(isWorkoutCompletionMessage({ tags: [null] as unknown as string[], content })).toBe(false)
  })
})
