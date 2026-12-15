/// 認証メールのリンク先（Web側で公開しているページ）のURL定数
class AuthLinks {
  AuthLinks._();

  /// パスワード再設定ページ。
  ///
  /// パスワード再設定メールのリンクはこのページを開く（implicit フローで
  /// `#access_token=...&type=recovery` が付く）。Supabase Auth の
  /// Redirect URLs（許可リスト）にも登録が必要。
  static const String passwordResetUrl =
      'https://pocket-buddy.app/reset-password';
}
