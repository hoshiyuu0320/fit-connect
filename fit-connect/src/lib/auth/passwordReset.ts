import { createClient, type SupabaseClient } from '@supabase/supabase-js';

/**
 * パスワード再設定メールのリンク先。
 * Web（トレーナー）・Mobile（クライアント）どちらから再設定を要求しても、
 * メール内リンクはこの Web ページに着地する。
 * ※ Supabase Dashboard > Authentication > URL Configuration の Redirect URLs に登録が必要。
 */
export const PASSWORD_RESET_REDIRECT_URL = 'https://pocket-buddy.app/reset-password';

/** パスワードの最小文字数（supabase/config.toml の既定 6 文字より厳しめに 8 文字） */
export const MIN_PASSWORD_LENGTH = 8;

export type RecoveryParams =
  | { kind: 'tokens'; accessToken: string; refreshToken: string }
  | { kind: 'code'; code: string }
  | { kind: 'token_hash'; tokenHash: string }
  | { kind: 'error'; errorCode: string; description: string }
  | { kind: 'none' };

function toParams(raw: string, prefix: string): URLSearchParams {
  const trimmed = raw.startsWith(prefix) ? raw.slice(prefix.length) : raw;
  return new URLSearchParams(trimmed);
}

/**
 * 再設定リンクの URL（hash / search）からリカバリ情報を取り出す。
 *
 * - implicit フロー: `#access_token=...&refresh_token=...&type=recovery`
 * - PKCE フロー（同一ブラウザのみ有効）: `?code=...`
 * - TokenHash テンプレート: `?token_hash=...&type=recovery`
 * - エラー: `#error=...&error_code=...&error_description=...`（query の場合もある）
 */
export function parseRecoveryParams(hash: string, search: string): RecoveryParams {
  const hashParams = toParams(hash ?? '', '#');
  const searchParams = toParams(search ?? '', '?');

  const error =
    hashParams.get('error') ??
    hashParams.get('error_code') ??
    searchParams.get('error') ??
    searchParams.get('error_code');
  if (error) {
    const hashHasError = Boolean(hashParams.get('error') ?? hashParams.get('error_code'));
    const source = hashHasError ? hashParams : searchParams;
    return {
      kind: 'error',
      errorCode: source.get('error_code') ?? source.get('error') ?? 'unknown_error',
      description: source.get('error_description') ?? '',
    };
  }

  const accessToken = hashParams.get('access_token');
  const refreshToken = hashParams.get('refresh_token');
  const hashType = hashParams.get('type');
  if (hashType === 'recovery' && accessToken && refreshToken) {
    return { kind: 'tokens', accessToken, refreshToken };
  }

  const tokenHash = searchParams.get('token_hash');
  if (tokenHash && searchParams.get('type') === 'recovery') {
    return { kind: 'token_hash', tokenHash };
  }

  const code = searchParams.get('code');
  if (code) {
    return { kind: 'code', code };
  }

  return { kind: 'none' };
}

/** 新しいパスワードの入力チェック。問題なければ null を返す。 */
export function validateNewPassword(password: string, confirm: string): string | null {
  if (!password) {
    return '新しいパスワードを入力してください';
  }
  if (password.length < MIN_PASSWORD_LENGTH) {
    return `パスワードは${MIN_PASSWORD_LENGTH}文字以上で入力してください`;
  }
  if (password !== confirm) {
    return 'パスワードが一致しません';
  }
  return null;
}

export const LINK_INVALID_MESSAGE =
  'リンクの有効期限が切れているか、すでに使用されています。もう一度再設定メールを送信してください。';

const GENERIC_ERROR_MESSAGE = 'エラーが発生しました。時間をおいて再度お試しください。';

const LINK_INVALID_CODES = new Set([
  'otp_expired',
  'access_denied',
  'flow_state_expired',
  'flow_state_not_found',
  'bad_code_verifier',
  'bad_jwt',
  'session_not_found',
  'session_expired',
  'refresh_token_not_found',
  'refresh_token_already_used',
  'invalid_grant',
]);

type ErrorLike = { code?: unknown; status?: unknown; message?: unknown } | null | undefined;

/** Supabase Auth のエラー（またはエラーコード文字列）をユーザー向けの日本語メッセージに変換する。 */
export function mapResetError(error: ErrorLike | string): string {
  const err: ErrorLike = typeof error === 'string' ? { code: error } : error;
  const code = typeof err?.code === 'string' ? err.code : '';
  const status = typeof err?.status === 'number' ? err.status : undefined;
  const message = typeof err?.message === 'string' ? err.message.toLowerCase() : '';

  if (code === 'same_password' || message.includes('should be different from the old password')) {
    return '現在と同じパスワードは使用できません';
  }
  if (code === 'weak_password' || message.includes('password should be')) {
    return 'パスワードが簡単すぎます。より長く、推測されにくいパスワードを設定してください';
  }
  if (
    code === 'over_email_send_rate_limit' ||
    code === 'over_request_rate_limit' ||
    status === 429 ||
    message.includes('rate limit')
  ) {
    return '短時間にリクエストが集中しています。しばらく時間をおいてから再度お試しください';
  }
  if (code === 'email_address_invalid' || code === 'validation_failed') {
    return 'メールアドレスの形式が正しくありません';
  }
  if (
    LINK_INVALID_CODES.has(code) ||
    message.includes('expired') ||
    (message.includes('invalid') && message.includes('token'))
  ) {
    return LINK_INVALID_MESSAGE;
  }
  if (code === 'reauthentication_needed') {
    return 'セキュリティのため再認証が必要です。もう一度再設定メールを送信してください。';
  }
  return GENERIC_ERROR_MESSAGE;
}

/** アカウントの存在を明かさないため、成功扱いにするエラーかどうか */
export function isUserNotFoundError(error: ErrorLike): boolean {
  return typeof error?.code === 'string' && error.code === 'user_not_found';
}

let implicitClient: SupabaseClient | null = null;

/**
 * 再設定メール送信専用の implicit フロークライアント。
 * PKCE だとリンクを要求したブラウザでしか開けない（code verifier が必要）ため、
 * メールリンクが URL フラグメントにトークンを載せる implicit フローを使う。
 * セッションは保持しない。
 */
function getImplicitClient(): SupabaseClient {
  if (!implicitClient) {
    implicitClient = createClient(
      process.env.NEXT_PUBLIC_SUPABASE_URL!,
      process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
      {
        auth: {
          flowType: 'implicit',
          persistSession: false,
          autoRefreshToken: false,
          detectSessionInUrl: false,
        },
      },
    );
  }
  return implicitClient;
}

/**
 * パスワード再設定メールを送信する。
 * 成功時（およびアカウントが存在しない場合）は null、失敗時はユーザー向けメッセージを返す。
 */
export async function requestPasswordResetEmail(email: string): Promise<string | null> {
  try {
    const { error } = await getImplicitClient().auth.resetPasswordForEmail(email.trim(), {
      redirectTo: PASSWORD_RESET_REDIRECT_URL,
    });
    if (!error || isUserNotFoundError(error)) return null;
    return mapResetError(error);
  } catch {
    return GENERIC_ERROR_MESSAGE;
  }
}
