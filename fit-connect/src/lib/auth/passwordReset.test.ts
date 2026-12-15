import { describe, it, expect } from 'vitest'
import {
  LINK_INVALID_MESSAGE,
  PASSWORD_RESET_REDIRECT_URL,
  isUserNotFoundError,
  mapResetError,
  parseRecoveryParams,
  validateNewPassword,
} from '@/lib/auth/passwordReset'

describe('PASSWORD_RESET_REDIRECT_URL', () => {
  it('本番の /reset-password を指す', () => {
    expect(PASSWORD_RESET_REDIRECT_URL).toBe('https://pocket-buddy.app/reset-password')
  })
})

describe('parseRecoveryParams', () => {
  it('implicit フローのフラグメントからトークンを取り出す', () => {
    const hash =
      '#access_token=AT&expires_at=1&expires_in=3600&refresh_token=RT&token_type=bearer&type=recovery'
    expect(parseRecoveryParams(hash, '')).toEqual({
      kind: 'tokens',
      accessToken: 'AT',
      refreshToken: 'RT',
    })
  })

  it('先頭の # が無くても解析できる', () => {
    expect(parseRecoveryParams('access_token=AT&refresh_token=RT&type=recovery', '')).toEqual({
      kind: 'tokens',
      accessToken: 'AT',
      refreshToken: 'RT',
    })
  })

  it('type が recovery 以外のトークンは受け付けない', () => {
    expect(parseRecoveryParams('#access_token=AT&refresh_token=RT&type=signup', '')).toEqual({
      kind: 'none',
    })
  })

  it('refresh_token が欠けている場合は none', () => {
    expect(parseRecoveryParams('#access_token=AT&type=recovery', '')).toEqual({ kind: 'none' })
  })

  it('PKCE の ?code= を取り出す', () => {
    expect(parseRecoveryParams('', '?code=abc-123')).toEqual({ kind: 'code', code: 'abc-123' })
  })

  it('?token_hash=...&type=recovery を取り出す', () => {
    expect(parseRecoveryParams('', '?token_hash=pkce_xyz&type=recovery')).toEqual({
      kind: 'token_hash',
      tokenHash: 'pkce_xyz',
    })
  })

  it('type が recovery でない token_hash は無視する', () => {
    expect(parseRecoveryParams('', '?token_hash=xyz&type=signup')).toEqual({ kind: 'none' })
  })

  it('フラグメントのエラーを取り出す', () => {
    const hash =
      '#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired'
    expect(parseRecoveryParams(hash, '')).toEqual({
      kind: 'error',
      errorCode: 'otp_expired',
      description: 'Email link is invalid or has expired',
    })
  })

  it('クエリのエラーを取り出す（error_code が無ければ error を使う）', () => {
    expect(parseRecoveryParams('', '?error=access_denied&error_description=denied')).toEqual({
      kind: 'error',
      errorCode: 'access_denied',
      description: 'denied',
    })
  })

  it('エラーはトークンより優先される', () => {
    expect(
      parseRecoveryParams('#access_token=AT&refresh_token=RT&type=recovery', '?error_code=otp_expired'),
    ).toEqual({ kind: 'error', errorCode: 'otp_expired', description: '' })
  })

  it('何も無ければ none', () => {
    expect(parseRecoveryParams('', '')).toEqual({ kind: 'none' })
  })
})

describe('validateNewPassword', () => {
  it('空ならエラー', () => {
    expect(validateNewPassword('', '')).toBe('新しいパスワードを入力してください')
  })

  it('8文字未満はエラー', () => {
    expect(validateNewPassword('1234567', '1234567')).toBe('パスワードは8文字以上で入力してください')
  })

  it('確認用と一致しなければエラー', () => {
    expect(validateNewPassword('password1', 'password2')).toBe('パスワードが一致しません')
  })

  it('8文字以上かつ一致すれば null', () => {
    expect(validateNewPassword('12345678', '12345678')).toBeNull()
  })
})

describe('mapResetError', () => {
  it('otp_expired はリンク期限切れメッセージ', () => {
    expect(mapResetError('otp_expired')).toBe(LINK_INVALID_MESSAGE)
  })

  it('access_denied / flow_state_not_found もリンク無効扱い', () => {
    expect(mapResetError({ code: 'access_denied' })).toBe(LINK_INVALID_MESSAGE)
    expect(mapResetError({ code: 'flow_state_not_found', status: 404 })).toBe(LINK_INVALID_MESSAGE)
  })

  it('メッセージに expired を含む場合もリンク無効扱い', () => {
    expect(mapResetError({ message: 'Token has expired or is invalid' })).toBe(LINK_INVALID_MESSAGE)
  })

  it('same_password', () => {
    expect(mapResetError({ code: 'same_password', status: 422 })).toBe(
      '現在と同じパスワードは使用できません',
    )
  })

  it('weak_password', () => {
    expect(mapResetError({ code: 'weak_password', status: 422 })).toContain('パスワードが簡単すぎます')
  })

  it('レート制限（コード / 429）', () => {
    expect(mapResetError({ code: 'over_email_send_rate_limit' })).toContain('しばらく時間をおいて')
    expect(mapResetError({ status: 429, message: 'Too many requests' })).toContain('しばらく時間をおいて')
  })

  it('不明なエラーは汎用メッセージ', () => {
    expect(mapResetError({ code: 'unexpected_failure', status: 500 })).toBe(
      'エラーが発生しました。時間をおいて再度お試しください。',
    )
    expect(mapResetError(null)).toBe('エラーが発生しました。時間をおいて再度お試しください。')
  })
})

describe('isUserNotFoundError', () => {
  it('user_not_found のみ true', () => {
    expect(isUserNotFoundError({ code: 'user_not_found' })).toBe(true)
    expect(isUserNotFoundError({ code: 'otp_expired' })).toBe(false)
    expect(isUserNotFoundError(null)).toBe(false)
  })
})
