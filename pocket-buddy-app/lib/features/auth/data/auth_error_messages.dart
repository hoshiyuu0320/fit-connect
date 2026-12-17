import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// 認証エラーをユーザー向けの日本語メッセージに変換する。
///
/// 生の例外文言（英語・内部情報）は見せない。
class AuthErrorMessages {
  AuthErrorMessages._();

  static const String invalidCredentials = 'メールアドレスまたはパスワードが正しくありません';
  static const String emailNotConfirmed =
      'メールアドレスの確認が完了していません。届いた確認メールのリンクを開いてください';
  static const String network = '通信できませんでした。電波の良い場所でもう一度お試しください';
  static const String rateLimited = '短時間に何度も試行されました。しばらく待ってからもう一度お試しください';
  static const String passwordLoginFailed = 'ログインできませんでした。時間をおいてもう一度お試しください';
  static const String passwordResetFailed = 'メールを送信できませんでした。時間をおいてもう一度お試しください';

  static bool _isNetworkError(Object error) =>
      error is AuthRetryableFetchException ||
      error is SocketException ||
      error is TimeoutException ||
      error is HandshakeException;

  static bool _isRateLimited(AuthException error) =>
      error.statusCode == '429' ||
      error.code == 'over_request_rate_limit' ||
      error.code == 'over_email_send_rate_limit';

  /// パスワードログインの失敗メッセージ
  static String forPasswordSignIn(Object error) {
    if (_isNetworkError(error)) return network;
    if (error is AuthException) {
      if (error.code == 'invalid_credentials') return invalidCredentials;
      if (error.code == 'email_not_confirmed') return emailNotConfirmed;
      if (_isRateLimited(error)) return rateLimited;
      // 古い Auth サーバーは code を返さず 400 + "Invalid login credentials"
      if (error.statusCode == '400' &&
          error.message.toLowerCase().contains('invalid login credentials')) {
        return invalidCredentials;
      }
    }
    return passwordLoginFailed;
  }

  /// パスワード再設定メール送信の失敗メッセージ。
  /// アカウントの有無が分かる文言は返さない。
  static String forPasswordReset(Object error) {
    if (_isNetworkError(error)) return network;
    if (error is AuthException && _isRateLimited(error)) return rateLimited;
    return passwordResetFailed;
  }
}
