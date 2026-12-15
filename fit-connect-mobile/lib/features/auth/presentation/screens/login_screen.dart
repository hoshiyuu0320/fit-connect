import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:pocket_buddy/core/theme/app_colors.dart';
import 'package:pocket_buddy/core/theme/app_spacing.dart';
import 'package:pocket_buddy/core/theme/app_text_styles.dart';
import 'package:pocket_buddy/features/auth/data/auth_error_messages.dart';
import 'package:pocket_buddy/features/auth/data/auth_repository.dart';
import 'package:pocket_buddy/features/auth/data/dev_login_config.dart';
import 'package:pocket_buddy/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:pocket_buddy/features/auth/presentation/widgets/email_sent_card.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 認証イベントを受けて LoginScreen を閉じる（ルートまで pop する）べきか判定する。
///
/// gotrue の `onAuthStateChange` は BehaviorSubject 仕様のため、購読開始時に
/// 直近のイベント（残存セッションによる initialSession / tokenRefreshed 等）を
/// 再送する。これに反応すると「セッション残存 + clients 行なし」の状態で
/// LoginScreen を push した瞬間に自動 pop してしまうため、
/// 新規サインイン（signedIn）イベントのみを閉じる対象とする。
bool shouldPopOnAuthEvent(AuthChangeEvent event, Session? session) {
  return event == AuthChangeEvent.signedIn && session != null;
}

class LoginScreen extends StatefulWidget {
  /// 登録フローから来た場合はtrue
  final bool isRegistration;

  /// テスト用に差し替え可能な認証リポジトリ（未指定なら本番の AuthRepository）
  final AuthRepository? authRepository;

  const LoginScreen({
    super.key,
    this.isRegistration = false,
    this.authRepository,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isPasswordLoading = false;
  bool _isGoogleLoading = false;
  bool _isAppleLoading = false;
  bool _isDevLoading = false;
  bool _isEmailSent = false;

  /// パスワードでログインするモード（登録フローでは使わない）
  bool _isPasswordMode = false;
  bool _obscurePassword = true;
  String? _emailError;
  String? _passwordError;

  late final AuthRepository _authRepository =
      widget.authRepository ?? AuthRepository();

  // 認証状態監視用
  StreamSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    // 認証状態を監視
    _authSubscription = _authRepository.authStateChanges.listen((data) {
      if (shouldPopOnAuthEvent(data.event, data.session) && mounted) {
        // 認証成功 → スタックをクリアしてルートに戻る
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) return;

    setState(() {
      _isLoading = true;
    });

    try {
      await _authRepository.signInWithEmail(email);
      setState(() {
        _isEmailSent = true;
      });
      if (mounted) {
        // 色の区別は付けない（既定のテーマの SnackBar）。成功は文言で伝える
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('認証リンクをメールで送信しました')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('エラー: ${e.toString()}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  /// パスワード入力モードの切り替え（入力済みのメールアドレスは残す）
  void _setPasswordMode(bool enabled) {
    setState(() {
      _isPasswordMode = enabled;
      _emailError = null;
      _passwordError = null;
      _passwordController.clear();
      _obscurePassword = true;
    });
  }

  /// メールアドレス+パスワードでログイン
  Future<void> _handlePasswordLogin() async {
    if (_isAnyLoading) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text;

    final emailError = email.isEmpty ? 'メールアドレスを入力してください' : null;
    final passwordError = password.isEmpty ? 'パスワードを入力してください' : null;
    if (emailError != null || passwordError != null) {
      setState(() {
        _emailError = emailError;
        _passwordError = passwordError;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _emailError = null;
      _passwordError = null;
      _isPasswordLoading = true;
    });

    try {
      await _authRepository.signInWithPassword(
        email: email,
        password: password,
      );
      // 認証成功 → _authSubscription が検知してナビゲーション
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AuthErrorMessages.forPasswordSignIn(e))),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isPasswordLoading = false;
        });
      }
    }
  }

  /// パスワード再設定画面を開く（入力済みのメールアドレスを引き継ぐ）
  void _openForgotPassword() {
    FocusScope.of(context).unfocus();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ForgotPasswordScreen(
          initialEmail: _emailController.text.trim(),
          authRepository: _authRepository,
        ),
      ),
    );
  }

  Future<void> _handleGoogleLogin() async {
    setState(() {
      _isGoogleLoading = true;
    });

    try {
      final response = await _authRepository.signInWithGoogle();
      if (response == null) {
        // ユーザーがキャンセル — 何もしない
        return;
      }
      // 認証成功 → _authSubscription が検知してナビゲーション
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Google認証エラー: ${e.toString()}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isGoogleLoading = false;
        });
      }
    }
  }

  Future<void> _handleAppleLogin() async {
    setState(() {
      _isAppleLoading = true;
    });

    try {
      final response = await _authRepository.signInWithApple();
      if (response == null) {
        // ユーザーがキャンセル — 何もしない
        return;
      }
      // 認証成功 → _authSubscription が検知してナビゲーション
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Apple認証エラー: ${e.toString()}')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isAppleLoading = false;
        });
      }
    }
  }

  /// 開発用テストログイン（デバッグビルド + dart-define 指定時のみ表示）
  Future<void> _handleDevLogin() async {
    setState(() {
      _isDevLoading = true;
    });

    try {
      await _authRepository.signInWithPasswordForDev();
      // 認証成功 → _authSubscription が検知してナビゲーション
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('テストログインエラー: ${e.toString()}'),
            backgroundColor: AppColors.rose800,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDevLoading = false;
        });
      }
    }
  }

  /// いずれかの認証処理が実行中か
  bool get _isAnyLoading =>
      _isLoading ||
      _isPasswordLoading ||
      _isGoogleLoading ||
      _isAppleLoading ||
      _isDevLoading;

  bool get _showPasswordMode => !widget.isRegistration && _isPasswordMode;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      appBar: widget.isRegistration
          ? AppBar(
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              foregroundColor: colors.textPrimary,
              elevation: 0,
            )
          : null,
      body: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        behavior: HitTestBehavior.opaque,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight - 48,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Spacer(),

                        // Logo / Icon
                        Center(
                          child: Container(
                            width: 80,
                            height: 80,
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.card),
                            ),
                            child: Icon(
                              widget.isRegistration
                                  ? LucideIcons.mail
                                  : LucideIcons.activity,
                              size: 40,
                              color: colors.accent,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),

                        Text(
                          widget.isRegistration ? 'メールアドレス認証' : 'Pocket Buddy',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.isRegistration
                              ? 'アカウント登録のため\nメールアドレスを入力してください'
                              : 'トレーナーとつながって\n目標を達成しよう',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            color: colors.textSecondary,
                            height: 1.5,
                          ),
                        ),

                        const SizedBox(height: 48),

                        if (_isEmailSent) ...[
                          EmailSentCard(email: _emailController.text),
                          const SizedBox(height: 24),
                          TextButton(
                            onPressed: () =>
                                setState(() => _isEmailSent = false),
                            child: const Text('別のメールアドレスを使う'),
                          ),
                        ] else ...[
                          _buildCredentialForm(context),
                          // 登録フロー以外は切り替えボタンの余白があるので詰める
                          SizedBox(
                            height: widget.isRegistration
                                ? AppSpacing.xxl
                                : AppSpacing.lg,
                          ),

                          // 区切り線「または」
                          Row(
                            children: [
                              Expanded(
                                child: Divider(color: colors.border),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16),
                                child: Text(
                                  'または',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.textHint,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Divider(color: colors.border),
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),

                          // Appleでサインインボタン（iOSのみ、App Store Guideline 4.8対応）
                          // Apple HIG準拠: 他のソーシャルログインボタンより上に配置
                          if (Platform.isIOS) ...[
                            _buildAppleSignInButton(context),
                            const SizedBox(height: 12),
                          ],

                          // Googleでログインボタン
                          // 形（角丸 24・最小高さ 48）はテーマの OutlinedButton に任せる
                          OutlinedButton(
                            onPressed:
                                _isAnyLoading ? null : _handleGoogleLogin,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: colors.textPrimary,
                              side: BorderSide(color: colors.border),
                            ),
                            child: _isGoogleLoading
                                ? SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      color: colors.textSecondary,
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SvgPicture.asset(
                                        'assets/images/google_logo.svg',
                                        width: 20,
                                        height: 20,
                                      ),
                                      const SizedBox(width: 12),
                                      Flexible(
                                        child: Text(
                                          'Googleでログイン',
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w500,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                          ),

                          // 開発用テストログイン（リリースビルドでは表示されない）
                          if (DevLoginConfig.isDevLoginAvailable) ...[
                            const SizedBox(height: 24),
                            _buildDevLoginButton(context),
                          ],
                        ],

                        const Spacer(),

                        // Footer
                        Text(
                          widget.isRegistration
                              ? 'メールが届かない場合は\n迷惑メールフォルダをご確認ください'
                              : '続行することで利用規約とプライバシーポリシーに同意したものとみなされます',
                          textAlign: TextAlign.center,
                          style: AppTextStyles.caption(context),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  /// メールアドレス入力・（パスワードモード時）パスワード入力・主ボタン・モード切り替え。
  ///
  /// 既定はログインリンク（OTP）。「パスワードでログイン」で同じメール欄の下に
  /// パスワード欄が出て、主ボタンが「ログイン」になる。
  Widget _buildCredentialForm(BuildContext context) {
    final colors = AppColors.of(context);
    final passwordMode = _showPasswordMode;
    final primaryLoading = passwordMode ? _isPasswordLoading : _isLoading;

    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Email Input
          // 枠・フォーカス色はテーマの InputDecoration（1px separator・フォーカス accent）。
          // 面だけ surface にする（自前の Container で二重に囲まない）
          TextField(
            key: const ValueKey('login_email_field'),
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            textInputAction:
                passwordMode ? TextInputAction.next : TextInputAction.send,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            style: TextStyle(color: colors.textPrimary),
            decoration: InputDecoration(
              filled: true,
              fillColor: colors.surface,
              hintText: 'メールアドレスを入力',
              hintStyle: TextStyle(color: colors.textHint),
              errorText: passwordMode ? _emailError : null,
              prefixIcon: Icon(
                LucideIcons.mail,
                color: colors.textHint,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 16,
              ),
            ),
            onChanged: (_) {
              if (_emailError != null) setState(() => _emailError = null);
            },
            onSubmitted: (_) {
              if (passwordMode) {
                FocusScope.of(context).nextFocus();
              } else {
                _handleLogin();
              }
            },
          ),

          if (passwordMode) ...[
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const ValueKey('login_password_field'),
              controller: _passwordController,
              obscureText: _obscurePassword,
              enableSuggestions: false,
              autocorrect: false,
              keyboardType: TextInputType.visiblePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              style: TextStyle(color: colors.textPrimary),
              decoration: InputDecoration(
                filled: true,
                fillColor: colors.surface,
                hintText: 'パスワードを入力',
                hintStyle: TextStyle(color: colors.textHint),
                errorText: _passwordError,
                prefixIcon: Icon(
                  LucideIcons.lock,
                  color: colors.textHint,
                ),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'パスワードを表示' : 'パスワードを隠す',
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword ? LucideIcons.eye : LucideIcons.eyeOff,
                    color: colors.textSecondary,
                    size: AppSizes.icon,
                  ),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
              ),
              onChanged: (_) {
                if (_passwordError != null) {
                  setState(() => _passwordError = null);
                }
              },
              onSubmitted: (_) => _handlePasswordLogin(),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _isAnyLoading ? null : _openForgotPassword,
                child: const Text('パスワードを忘れた場合'),
              ),
            ),
          ] else
            const SizedBox(height: 16),

          // Login Button
          // 色・形（actionFill・角丸 24・最小高さ 48）はテーマの ElevatedButton
          // （IntrinsicHeight の中では FcButton.block を置けない）。
          // 送信中は無効でも塗りのまま（actionFill + onAction）スピナーを見せる。
          // ほかの認証の処理中だけテーマの無効表示になる
          ElevatedButton(
            onPressed: _isAnyLoading
                ? null
                : (passwordMode ? _handlePasswordLogin : _handleLogin),
            style: primaryLoading
                ? ElevatedButton.styleFrom(
                    disabledBackgroundColor: colors.actionFill,
                    disabledForegroundColor: colors.onAction,
                  )
                : null,
            child: primaryLoading
                ? SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      color: colors.onAction,
                      strokeWidth: 2,
                    ),
                  )
                : Text(
                    passwordMode
                        ? 'ログイン'
                        : (widget.isRegistration ? '認証メールを送信' : 'ログインリンクを送信'),
                  ),
          ),

          // ログイン方法の切り替え（登録フローでは出さない）
          if (!widget.isRegistration) ...[
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed:
                  _isAnyLoading ? null : () => _setPasswordMode(!passwordMode),
              child: Text(passwordMode ? 'ログインリンクでログイン' : 'パスワードでログイン'),
            ),
          ],
        ],
      ),
    );
  }

  /// 開発用テストログインボタン。
  /// 本番の導線と混同しないよう、グレーの控えめなアウトラインと
  /// 「開発用」ラベルで明確に区別する。
  Widget _buildDevLoginButton(BuildContext context) {
    final colors = AppColors.of(context);
    return OutlinedButton(
      onPressed: _isAnyLoading ? null : _handleDevLogin,
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.textSecondary,
        side: BorderSide(color: colors.textHint),
        padding: const EdgeInsets.symmetric(vertical: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        elevation: 0,
      ),
      child: _isDevLoading
          ? SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                color: colors.textSecondary,
                strokeWidth: 2,
              ),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: colors.surfaceDim,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: colors.textHint),
                  ),
                  child: Text(
                    '開発用',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  LucideIcons.wrench,
                  size: 16,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  'テストログイン（開発用）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
    );
  }

  /// Appleデザインガイドライン準拠のサインインボタン。
  /// 高さ・角丸はテーマのボタン（Google ボタンも同じ）に揃える。
  /// ライトテーマでは黒ボタン、ダークテーマでは白ボタン（Appleの推奨スタイル）。
  Widget _buildAppleSignInButton(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = isDark ? Colors.white : Colors.black;
    final foregroundColor = isDark ? Colors.black : Colors.white;

    return ElevatedButton(
      onPressed: _isAnyLoading ? null : _handleAppleLogin,
      // 黒/白は Apple のガイドライン。形（角丸 24・最小高さ 48）はテーマの ElevatedButton に任せる
      style: ElevatedButton.styleFrom(
        backgroundColor: backgroundColor,
        foregroundColor: foregroundColor,
      ),
      child: _isAppleLoading
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                color: foregroundColor,
                strokeWidth: 2,
              ),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.apple,
                  size: 22,
                  color: foregroundColor,
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Text(
                    'Appleでサインイン',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: foregroundColor,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
