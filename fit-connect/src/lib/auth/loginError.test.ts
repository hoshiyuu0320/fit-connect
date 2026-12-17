import { describe, it, expect } from 'vitest'
import {
  GOOGLE_LOGIN_FAILED_MESSAGE,
  INVALID_CREDENTIALS_MESSAGE,
  LOGIN_FAILED_MESSAGE,
  isInvalidCredentialsError,
  mapLoginError,
} from '@/lib/auth/loginError'

const authApiError = {
  name: 'AuthApiError',
  status: 400,
  code: 'invalid_credentials',
  message: 'Invalid login credentials',
}

describe('メッセージ定数', () => {
  it('認証情報エラーはどちらが誤りかを明かさない', () => {
    expect(INVALID_CREDENTIALS_MESSAGE).toBe('メールアドレスまたはパスワードが違います')
  })

  it('汎用・Google の失敗メッセージ', () => {
    expect(LOGIN_FAILED_MESSAGE).toBe('ログインに失敗しました。時間をおいて再度お試しください')
    expect(GOOGLE_LOGIN_FAILED_MESSAGE).toBe(
      'Googleログインに失敗しました。時間をおいて再度お試しください',
    )
  })
})

describe('isInvalidCredentialsError', () => {
  it('AuthApiError 形式（code: invalid_credentials）を true と判定する', () => {
    expect(isInvalidCredentialsError(authApiError)).toBe(true)
  })

  it('code なし・メッセージのみの旧形式も true と判定する（大文字小文字を区別しない）', () => {
    expect(isInvalidCredentialsError({ status: 400, message: 'Invalid login credentials' })).toBe(
      true,
    )
    expect(isInvalidCredentialsError({ message: 'INVALID LOGIN CREDENTIALS' })).toBe(true)
  })

  it('user_not_found も列挙対策として true と判定する', () => {
    expect(isInvalidCredentialsError({ code: 'user_not_found', status: 404 })).toBe(true)
  })

  it('status 400 だけでは true にしない', () => {
    expect(isInvalidCredentialsError({ status: 400 })).toBe(false)
    expect(isInvalidCredentialsError({ status: 400, code: 'validation_failed', message: 'x' })).toBe(
      false,
    )
  })

  it('null / undefined / 例外オブジェクトは false', () => {
    expect(isInvalidCredentialsError(null)).toBe(false)
    expect(isInvalidCredentialsError(undefined)).toBe(false)
    expect(isInvalidCredentialsError(new TypeError('Failed to fetch'))).toBe(false)
  })
})

describe('mapLoginError', () => {
  it('認証情報の誤り → INVALID_CREDENTIALS_MESSAGE', () => {
    expect(mapLoginError(authApiError)).toBe(INVALID_CREDENTIALS_MESSAGE)
    expect(mapLoginError({ status: 400, message: 'Invalid login credentials' })).toBe(
      INVALID_CREDENTIALS_MESSAGE,
    )
    expect(mapLoginError({ code: 'user_not_found' })).toBe(INVALID_CREDENTIALS_MESSAGE)
  })

  it('email_not_confirmed → メール確認の案内', () => {
    expect(
      mapLoginError({ name: 'AuthApiError', status: 400, code: 'email_not_confirmed', message: 'Email not confirmed' }),
    ).toBe('メールアドレスの確認が完了していません。登録時に届いたメールをご確認ください')
  })

  it('レート制限 → 時間をおく案内', () => {
    const expected =
      '短時間にログインの試行が集中しています。しばらく時間をおいてから再度お試しください'
    expect(mapLoginError({ code: 'over_request_rate_limit', status: 429 })).toBe(expected)
    expect(mapLoginError({ status: 429 })).toBe(expected)
    expect(mapLoginError({ message: 'Request rate limit reached' })).toBe(expected)
  })

  it('ネットワークエラー（TypeError）→ LOGIN_FAILED_MESSAGE', () => {
    expect(mapLoginError(new TypeError('Failed to fetch'))).toBe(LOGIN_FAILED_MESSAGE)
  })

  it('status 400 のみ・未知のエラー → LOGIN_FAILED_MESSAGE', () => {
    expect(mapLoginError({ status: 400 })).toBe(LOGIN_FAILED_MESSAGE)
    expect(mapLoginError({ status: 500, code: 'unexpected_failure', message: 'boom' })).toBe(
      LOGIN_FAILED_MESSAGE,
    )
    expect(mapLoginError('some string')).toBe(LOGIN_FAILED_MESSAGE)
  })

  it('null / undefined → LOGIN_FAILED_MESSAGE', () => {
    expect(mapLoginError(null)).toBe(LOGIN_FAILED_MESSAGE)
    expect(mapLoginError(undefined)).toBe(LOGIN_FAILED_MESSAGE)
  })
})
