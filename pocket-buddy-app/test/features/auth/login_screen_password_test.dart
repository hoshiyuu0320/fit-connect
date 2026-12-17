import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:pocket_buddy/core/theme/app_theme.dart';
import 'package:pocket_buddy/features/auth/data/auth_error_messages.dart';
import 'package:pocket_buddy/features/auth/data/auth_repository.dart';
import 'package:pocket_buddy/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:pocket_buddy/features/auth/presentation/screens/login_screen.dart';

/// 通信しない AuthRepository の差し替え。呼ばれた引数を記録する。
class _FakeAuthRepository implements AuthRepository {
  final _authController = StreamController<AuthState>.broadcast();

  final List<(String, String)> passwordSignIns = [];
  final List<String> resetEmails = [];
  Object? signInError;
  Object? resetError;

  @override
  Stream<AuthState> get authStateChanges => _authController.stream;

  @override
  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    passwordSignIns.add((email, password));
    if (signInError != null) throw signInError!;
    return AuthResponse();
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    resetEmails.add(email);
    if (resetError != null) throw resetError!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());

  void dispose() => _authController.close();
}

void main() {
  late _FakeAuthRepository repo;

  setUp(() {
    repo = _FakeAuthRepository();
  });

  tearDown(() => repo.dispose());

  Future<void> pumpLogin(
    WidgetTester tester, {
    bool isRegistration = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: LoginScreen(
          isRegistration: isRegistration,
          authRepository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final finder = find.text(text);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  final emailField = find.byKey(const ValueKey('login_email_field'));
  final passwordField = find.byKey(const ValueKey('login_password_field'));

  group('LoginScreen パスワードログイン', () {
    testWidgets('既定はログインリンク。切り替えるとパスワード欄と再設定リンクが出る', (tester) async {
      await pumpLogin(tester);

      expect(find.text('ログインリンクを送信'), findsOneWidget);
      expect(passwordField, findsNothing);
      expect(find.text('パスワードを忘れた場合'), findsNothing);

      await tapText(tester, 'パスワードでログイン');

      expect(passwordField, findsOneWidget);
      expect(find.text('パスワードを忘れた場合'), findsOneWidget);
      expect(find.text('ログイン'), findsOneWidget);
      expect(find.text('ログインリンクを送信'), findsNothing);
      expect(find.byTooltip('パスワードを表示'), findsOneWidget);

      // 表示/非表示の切り替え
      await tester.tap(find.byTooltip('パスワードを表示'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('パスワードを隠す'), findsOneWidget);

      // ログインリンクに戻す
      await tapText(tester, 'ログインリンクでログイン');
      expect(passwordField, findsNothing);
      expect(find.text('ログインリンクを送信'), findsOneWidget);
    });

    testWidgets('登録フローではパスワードログインを出さない', (tester) async {
      await pumpLogin(tester, isRegistration: true);

      expect(find.text('認証メールを送信'), findsOneWidget);
      expect(find.text('パスワードでログイン'), findsNothing);
    });

    testWidgets('未入力で送信すると項目の下にエラーが出て、リポジトリは呼ばれない', (tester) async {
      await pumpLogin(tester);
      await tapText(tester, 'パスワードでログイン');

      await tapText(tester, 'ログイン');

      expect(find.text('メールアドレスを入力してください'), findsOneWidget);
      expect(find.text('パスワードを入力してください'), findsOneWidget);
      expect(repo.passwordSignIns, isEmpty);

      // メールだけ入れてもパスワードのエラーは残り、呼ばれない
      await tester.enterText(emailField, 'review@pocket-buddy.app');
      await tapText(tester, 'ログイン');
      expect(find.text('メールアドレスを入力してください'), findsNothing);
      expect(find.text('パスワードを入力してください'), findsOneWidget);
      expect(repo.passwordSignIns, isEmpty);
    });

    testWidgets('入力して送信すると前後の空白を除いたメールでログインする', (tester) async {
      await pumpLogin(tester);
      await tapText(tester, 'パスワードでログイン');

      await tester.enterText(emailField, '  review@pocket-buddy.app  ');
      await tester.enterText(passwordField, 'secret-pass');
      await tapText(tester, 'ログイン');

      expect(
          repo.passwordSignIns, [('review@pocket-buddy.app', 'secret-pass')]);
    });

    testWidgets('認証情報の誤りはわかりやすい日本語で伝える（生の例外文言は出さない）', (tester) async {
      repo.signInError = const AuthException(
        'Invalid login credentials',
        statusCode: '400',
        code: 'invalid_credentials',
      );
      await pumpLogin(tester);
      await tapText(tester, 'パスワードでログイン');

      await tester.enterText(emailField, 'review@pocket-buddy.app');
      await tester.enterText(passwordField, 'wrong');
      await tapText(tester, 'ログイン');

      expect(find.text(AuthErrorMessages.invalidCredentials), findsOneWidget);
      expect(find.textContaining('Invalid login credentials'), findsNothing);
    });
  });

  group('パスワード再設定', () {
    testWidgets('ログイン画面で入力したメールを引き継ぎ、そのメールで再設定メールを送る', (tester) async {
      await pumpLogin(tester);
      await tapText(tester, 'パスワードでログイン');
      await tester.enterText(emailField, ' user@example.com ');

      await tapText(tester, 'パスワードを忘れた場合');

      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
      expect(find.text('user@example.com'), findsOneWidget);

      await tapText(tester, '再設定メールを送信');

      expect(repo.resetEmails, ['user@example.com']);
      expect(find.text(passwordResetSentMessage), findsOneWidget);

      // ログイン画面に戻れる
      await tapText(tester, 'ログイン画面に戻る');
      expect(find.byType(ForgotPasswordScreen), findsNothing);
      expect(find.byType(LoginScreen), findsOneWidget);
    });

    testWidgets('別のメールに書き換えて送ると、そのメールで送る', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ForgotPasswordScreen(authRepository: repo),
        ),
      );

      await tapText(tester, '再設定メールを送信');
      expect(find.text('メールアドレスを入力してください'), findsOneWidget);
      expect(repo.resetEmails, isEmpty);

      await tester.enterText(find.byType(TextField), 'other@example.com');
      await tapText(tester, '再設定メールを送信');

      expect(repo.resetEmails, ['other@example.com']);
      expect(find.text(passwordResetSentMessage), findsOneWidget);
    });

    testWidgets('送信回数の制限は日本語で伝える', (tester) async {
      repo.resetError = const AuthException(
        'email rate limit exceeded',
        statusCode: '429',
        code: 'over_email_send_rate_limit',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ForgotPasswordScreen(
            initialEmail: 'user@example.com',
            authRepository: repo,
          ),
        ),
      );

      await tapText(tester, '再設定メールを送信');

      expect(find.text(AuthErrorMessages.rateLimited), findsOneWidget);
      expect(find.text(passwordResetSentMessage), findsNothing);
    });
  });

  group('AuthErrorMessages', () {
    test('ネットワークエラー', () {
      expect(
        AuthErrorMessages.forPasswordSignIn(
          AuthRetryableFetchException(message: 'SocketException'),
        ),
        AuthErrorMessages.network,
      );
    });

    test('メール未確認', () {
      expect(
        AuthErrorMessages.forPasswordSignIn(
          const AuthException('Email not confirmed',
              statusCode: '400', code: 'email_not_confirmed'),
        ),
        AuthErrorMessages.emailNotConfirmed,
      );
    });

    test('code なしの古い形式の認証情報エラー', () {
      expect(
        AuthErrorMessages.forPasswordSignIn(
          const AuthException('Invalid login credentials', statusCode: '400'),
        ),
        AuthErrorMessages.invalidCredentials,
      );
    });

    test('再設定の未知のエラーはアカウントの有無を明かさない汎用文言', () {
      expect(
        AuthErrorMessages.forPasswordReset(
          const AuthException('User not found', statusCode: '404'),
        ),
        AuthErrorMessages.passwordResetFailed,
      );
    });
  });
}
