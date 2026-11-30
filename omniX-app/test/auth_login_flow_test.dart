import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omnix_app/providers/auth_provider.dart';
import 'package:omnix_app/services/auth_service.dart';
import 'package:omnix_app/services/supabase_service.dart';
import 'package:omnix_app/views/auth_view.dart';
import 'package:omnix_app/views/widgets/login_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide AuthState;

class _FakeAuthService implements AuthService {
  final List<OAuthProvider> oauthCalls = [];
  final List<String> resetPasswordCalls = [];
  final List<String> resendCalls = [];

  @override
  Stream<User?> get authStateChanges => const Stream<User?>.empty();

  @override
  User? get currentUser => null;

  @override
  Future<void> signOut() async {}

  AuthResult Function({
    required String email,
    required String password,
    String? displayName,
  })? onSignUp;

  AuthResult Function({
    required String email,
    required String password,
  })? onSignIn;

  AuthResult Function(OAuthProvider provider)? onOAuth;

  @override
  Future<AuthResult> signUp({
    required String email,
    required String password,
    String? displayName,
    String? emailRedirectTo,
  }) async {
    if (onSignUp != null) {
      return onSignUp!(
        email: email,
        password: password,
        displayName: displayName,
      );
    }
    return const AuthResult.needsEmailConfirmation(
      message: 'Akun berhasil dibuat. Periksa email kamu untuk konfirmasi akun.',
    );
  }

  @override
  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    if (onSignIn != null) {
      return onSignIn!(email: email, password: password);
    }
    return const AuthResult.success(message: 'Selamat datang kembali!');
  }

  @override
  Future<AuthResult> resendConfirmationEmail({
    required String email,
    String? emailRedirectTo,
  }) async {
    resendCalls.add(email.trim());
    return const AuthResult.needsEmailConfirmation(
      message: 'Email konfirmasi dikirim ulang.',
    );
  }

  @override
  Future<AuthResult> resetPassword({
    required String email,
    String? redirectTo,
  }) async {
    resetPasswordCalls.add(email.trim());
    return const AuthResult.success(
      message: 'Link atur ulang kata sandi sudah dikirim ke email kamu.',
    );
  }

  @override
  Future<AuthResult> signInWithOAuth(
    OAuthProvider provider, {
    String? redirectTo,
    String? scopes,
  }) async {
    oauthCalls.add(provider);
    if (onOAuth != null) return onOAuth!(provider);
    final label = provider == OAuthProvider.google ? 'Google' : 'Spotify';
    return AuthResult.oauthLaunched(
      message:
          'Lanjutkan masuk dengan $label di browser, lalu kembali ke OmniX.',
    );
  }

  @override
  Future<void> ensureUserProfile() async {}
}

void main() {
  group('AuthController lazy initialization & safety', () {
    test('does not resolve AuthService eagerly and handles init failure gracefully',
        () async {
      var resolveCalls = 0;
      final controller = AuthController(
        resolveAuthService: () async {
          resolveCalls++;
          throw StateError('Supabase init offline');
        },
      );
      addTearDown(controller.dispose);

      expect(resolveCalls, 0);

      await controller.signIn(email: 'user@example.com', password: 'secret');
      expect(resolveCalls, 1);
      expect(controller.state.status, AuthStatus.error);
      expect(controller.state.message, contains('Layanan akun belum siap'));
    });
  });

  group('AuthService.translateAuthException', () {
    test('translates provider disabled and common auth errors to Indonesian', () {
      expect(
        AuthService.translateAuthException(
          const AuthException(
            'Unsupported provider: provider is not enabled',
            code: 'provider_disabled',
          ),
        ),
        'Login dengan provider ini belum diaktifkan di server Supabase.',
      );
      expect(
        AuthService.translateAuthException(
          const AuthException('Email not confirmed', code: 'email_not_confirmed'),
        ),
        'Periksa email kamu untuk konfirmasi akun.',
      );
      expect(
        AuthService.translateAuthException(
          const AuthException(
            'Invalid login credentials',
            code: 'invalid_credentials',
          ),
        ),
        'Email atau kata sandi salah.',
      );
      expect(
        AuthService.translateAuthException(
          const AuthException('User already registered', code: 'user_already_exists'),
        ),
        'Email ini sudah terdaftar, coba masuk.',
      );
    });
  });

  group('AuthView fixes & Google/Spotify OAuth', () {
    testWidgets(
      'renders Google & Spotify buttons, triggers OAuth without getting stuck loading, and supports forgot password',
      (tester) async {
        final fakeAuth = _FakeAuthService();
        final controller = AuthController(authService: fakeAuth);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith((_) => controller),
              authStateProvider.overrideWith((_) => Stream.value(null)),
            ],
            child: const MaterialApp(home: AuthView()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Lanjutkan dengan Google'), findsOneWidget);
        expect(find.text('Lanjutkan dengan Spotify'), findsOneWidget);

        await tester.ensureVisible(find.text('Lanjutkan dengan Google'));
        await tester.tap(find.text('Lanjutkan dengan Google'));
        await tester.pumpAndSettle();

        expect(fakeAuth.oauthCalls, [OAuthProvider.google]);
        expect(controller.state.isLoading, isFalse);
        expect(
          find.textContaining('Lanjutkan masuk dengan Google di browser'),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Lanjutkan dengan Spotify'));
        await tester.tap(find.text('Lanjutkan dengan Spotify'));
        await tester.pumpAndSettle();

        expect(
          fakeAuth.oauthCalls,
          [OAuthProvider.google, OAuthProvider.spotify],
        );

        await tester.ensureVisible(find.byType(TextFormField).first);
        await tester.enterText(
          find.byType(TextFormField).first,
          'pendengar@example.com',
        );
        await tester.ensureVisible(find.text('Lupa kata sandi?'));
        await tester.tap(find.text('Lupa kata sandi?'));
        await tester.pumpAndSettle();

        expect(fakeAuth.resetPasswordCalls, ['pendengar@example.com']);
        expect(
          find.text('Link atur ulang kata sandi sudah dikirim ke email kamu.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Kembali Masuk resets needsEmailConfirmation and restores login form, plus supports resend',
      (tester) async {
        final fakeAuth = _FakeAuthService();
        final controller = AuthController(authService: fakeAuth);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith((_) => controller),
              authStateProvider.overrideWith((_) => Stream.value(null)),
            ],
            child: const MaterialApp(home: AuthView(initialIsSignUp: true)),
          ),
        );
        await tester.pumpAndSettle();

        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'Budi');
        await tester.enterText(fields.at(1), 'budi@example.com');
        await tester.enterText(fields.at(2), 'password123');

        await tester.ensureVisible(find.text('Daftar Sekarang'));
        await tester.tap(find.text('Daftar Sekarang'));
        await tester.pumpAndSettle();

        expect(find.text('Periksa email kamu'), findsOneWidget);
        expect(find.text('Kirim ulang email konfirmasi'), findsOneWidget);

        await tester.tap(find.text('Kirim ulang email konfirmasi'));
        await tester.pumpAndSettle();
        expect(fakeAuth.resendCalls, ['budi@example.com']);

        await tester.tap(find.text('Kembali Masuk'));
        await tester.pumpAndSettle();

        expect(find.text('Periksa email kamu'), findsNothing);
        expect(find.text('Masuk Sekarang'), findsOneWidget);
      },
    );
  });

  group('showLoginSheet Google/Spotify OAuth', () {
    testWidgets('shows Google and Spotify buttons alongside Masuk',
        (tester) async {
      final fakeAuth = _FakeAuthService();
      final controller = AuthController(authService: fakeAuth);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith((_) => controller),
            authStateProvider.overrideWith((_) => Stream.value(null)),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showLoginSheet(context: context),
                  child: const Text('Buka Login'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Login'));
      await tester.pumpAndSettle();

      expect(find.text('Masuk untuk menyimpan'), findsOneWidget);
      expect(find.text('Google'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);

      await tester.ensureVisible(find.text('Google'));
      await tester.tap(find.text('Google'));
      await tester.pumpAndSettle();

      expect(fakeAuth.oauthCalls, [OAuthProvider.google]);
    });
  });

  group('SupabaseService initialization check', () {
    test('reports isInitialized=false before init and initializes client cleanly',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      final service = SupabaseService();
      expect(service.isInitialized, isFalse);
      expect(() => service.client, throwsStateError);

      await service.ensureInitialized();
      addTearDown(() async {
        if (Supabase.instance.isInitialized) {
          await Supabase.instance.dispose();
        }
      });

      expect(service.isInitialized, isTrue);
      expect(service.client, isNotNull);
    });
  });
}
