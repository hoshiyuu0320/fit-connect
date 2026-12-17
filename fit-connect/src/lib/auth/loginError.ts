/**
 * ログイン失敗時のユーザー向けメッセージ。
 * メールアドレス・パスワードのどちらが誤っているかは明かさない（アカウント列挙対策）。
 */
export const INVALID_CREDENTIALS_MESSAGE = 'メールアドレスまたはパスワードが違います';

export const LOGIN_FAILED_MESSAGE = 'ログインに失敗しました。時間をおいて再度お試しください';

export const GOOGLE_LOGIN_FAILED_MESSAGE =
  'Googleログインに失敗しました。時間をおいて再度お試しください';

const EMAIL_NOT_CONFIRMED_MESSAGE =
  'メールアドレスの確認が完了していません。登録時に届いたメールをご確認ください';

const RATE_LIMIT_MESSAGE =
  '短時間にログインの試行が集中しています。しばらく時間をおいてから再度お試しください';

type ErrorLike = { code?: unknown; status?: unknown; message?: unknown } | null | undefined;

function normalize(error: unknown): { code: string; status: number | undefined; message: string } {
  const err = (typeof error === 'object' && error !== null ? error : null) as ErrorLike;
  return {
    code: typeof err?.code === 'string' ? err.code : '',
    status: typeof err?.status === 'number' ? err.status : undefined,
    message: typeof err?.message === 'string' ? err.message.toLowerCase() : '',
  };
}

/**
 * 認証情報（メールアドレス / パスワード）の誤りによるエラーかどうか。
 * - 新しい GoTrue: code === 'invalid_credentials'
 * - 古い GoTrue: status 400 + message 'Invalid login credentials'（code なしの場合あり）
 * - user_not_found も列挙対策として同じ扱いにする
 * ※ status 400 だけでは判定しない（他のバリデーションエラーも 400 のため）
 */
export function isInvalidCredentialsError(error: unknown): boolean {
  const { code, message } = normalize(error);
  return (
    code === 'invalid_credentials' ||
    code === 'user_not_found' ||
    message.includes('invalid login credentials')
  );
}

/** signInWithPassword のエラー（または投げられた例外）をユーザー向けの日本語メッセージに変換する。 */
export function mapLoginError(error: unknown): string {
  if (isInvalidCredentialsError(error)) {
    return INVALID_CREDENTIALS_MESSAGE;
  }
  const { code, status, message } = normalize(error);
  if (code === 'email_not_confirmed' || message.includes('email not confirmed')) {
    return EMAIL_NOT_CONFIRMED_MESSAGE;
  }
  if (code === 'over_request_rate_limit' || status === 429 || message.includes('rate limit')) {
    return RATE_LIMIT_MESSAGE;
  }
  return LOGIN_FAILED_MESSAGE;
}
