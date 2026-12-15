import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:pocket_buddy/core/theme/app_colors.dart';
import 'package:pocket_buddy/core/theme/app_spacing.dart';
import 'package:pocket_buddy/core/theme/app_text_styles.dart';
import 'package:pocket_buddy/core/theme/app_theme.dart';
import 'package:pocket_buddy/features/auth/data/auth_error_messages.dart';
import 'package:pocket_buddy/features/auth/data/auth_repository.dart';

/// 送信完了時に表示する案内文（アカウントの有無は明かさない）
const String passwordResetSentMessage =
    'パスワード再設定用のメールを送信しました。メール内のリンクから新しいパスワードを設定し、アプリに戻ってログインしてください。';

/// パスワード再設定メールの送信画面（ログイン画面の「パスワードを忘れた場合」から開く）。
///
/// メール内のリンクは Web の再設定ページ（AuthLinks.passwordResetUrl）を開く。
/// 新しいパスワードを設定したら、アプリに戻ってパスワードでログインしてもらう。
class ForgotPasswordScreen extends StatefulWidget {
  /// ログイン画面で入力済みのメールアドレス（初期値）
  final String initialEmail;

  /// テスト用に差し替え可能な認証リポジトリ
  final AuthRepository? authRepository;

  const ForgotPasswordScreen({
    super.key,
    this.initialEmail = '',
    this.authRepository,
  });

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final TextEditingController _emailController =
      TextEditingController(text: widget.initialEmail);
  late final AuthRepository _authRepository =
      widget.authRepository ?? AuthRepository();

  bool _isSending = false;
  bool _isSent = false;
  String? _emailError;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _handleSend() async {
    if (_isSending) return;
    final email = _emailController.text.trim();
    final error = _validateEmail(email);
    if (error != null) {
      setState(() => _emailError = error);
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _emailError = null;
      _isSending = true;
    });

    try {
      await _authRepository.sendPasswordResetEmail(email);
      if (mounted) setState(() => _isSent = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorMessages.forPasswordReset(e))),
        );
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  static String? _validateEmail(String email) {
    if (email.isEmpty) return 'メールアドレスを入力してください';
    if (!email.contains('@')) return 'メールアドレスの形式が正しくありません';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        foregroundColor: colors.textPrimary,
        elevation: 0,
      ),
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.opaque,
        child: SafeArea(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'パスワードの再設定',
                  style: AppTextStyles.sectionHeading(context),
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  '登録しているメールアドレスを入力してください。パスワード再設定用のリンクをお送りします。',
                  style: AppTextStyles.supplement(context),
                ),
                const SizedBox(height: AppSpacing.xxl),
                if (_isSent) _buildSentView(context) else _buildForm(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.send,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          enabled: !_isSending,
          style: TextStyle(color: colors.textPrimary),
          decoration: InputDecoration(
            filled: true,
            fillColor: colors.surface,
            hintText: 'メールアドレスを入力',
            hintStyle: TextStyle(color: colors.textHint),
            errorText: _emailError,
            prefixIcon: Icon(LucideIcons.mail, color: colors.textHint),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.lg,
            ),
          ),
          onChanged: (_) {
            if (_emailError != null) setState(() => _emailError = null);
          },
          onSubmitted: (_) => _handleSend(),
        ),
        const SizedBox(height: AppSpacing.lg),
        // 色・形はテーマの ElevatedButton。送信中は塗りのままスピナーを見せる
        ElevatedButton(
          onPressed: _isSending ? null : _handleSend,
          style: _isSending
              ? ElevatedButton.styleFrom(
                  disabledBackgroundColor: colors.actionFill,
                  disabledForegroundColor: colors.onAction,
                )
              : null,
          child: _isSending
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: colors.onAction,
                    strokeWidth: 2,
                  ),
                )
              : const Text('再設定メールを送信'),
        ),
      ],
    );
  }

  Widget _buildSentView(BuildContext context) {
    final colors = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.cardPadding),
          decoration: BoxDecoration(
            color: colors.successTint,
            borderRadius: BorderRadius.circular(AppRadius.card),
          ),
          child: Column(
            children: [
              Icon(LucideIcons.mailCheck, size: 40, color: colors.success),
              const SizedBox(height: AppSpacing.md),
              Text(
                passwordResetSentMessage,
                textAlign: TextAlign.center,
                style: AppTextStyles.body(context),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'メールが届かない場合は、迷惑メールフォルダもご確認ください。',
                textAlign: TextAlign.center,
                style: AppTextStyles.supplement(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xxl),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('ログイン画面に戻る'),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextButton(
          onPressed: () => setState(() => _isSent = false),
          child: const Text('別のメールアドレスで送り直す'),
        ),
      ],
    );
  }
}

// ============================================
// Previews
// ============================================

@Preview(name: 'ForgotPasswordScreen - Light')
Widget previewForgotPasswordScreenLight() {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: const ForgotPasswordScreen(initialEmail: 'user@example.com'),
  );
}

@Preview(name: 'ForgotPasswordScreen - Dark')
Widget previewForgotPasswordScreenDark() {
  return MaterialApp(
    theme: AppTheme.darkTheme,
    home: const ForgotPasswordScreen(initialEmail: 'user@example.com'),
  );
}
