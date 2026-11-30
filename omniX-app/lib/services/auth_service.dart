import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Hasil operasi auth yang ramah UI: tidak pernah melempar exception
/// mentah ke layar — semua kegagalan dibungkus jadi [AuthResult] dengan
/// pesan Bahasa Indonesia.
class AuthResult {
  /// True kalau operasi berhasil (masuk/daftar selesai atau browser OAuth terbuka).
  final bool ok;

  /// True kalau akun berhasil dibuat tapi email belum dikonfirmasi,
  /// sehingga belum ada sesi login. UI harus menampilkan state
  /// "cek email untuk konfirmasi" dan TIDAK menganggap pengguna masuk.
  final bool needsEmailConfirmation;

  /// True kalau halaman OAuth (Google / Spotify) berhasil dibuka di browser
  /// dan menunggu pengguna menyelesaikan login lalu kembali lewat deep link.
  final bool oauthLaunched;

  /// Pesan untuk pengguna: ringkasan sukses, atau pesan error yang
  /// ramah kalau [ok] false.
  final String? message;

  const AuthResult({
    required this.ok,
    this.needsEmailConfirmation = false,
    this.oauthLaunched = false,
    this.message,
  });

  const AuthResult.success({this.message})
      : ok = true,
        needsEmailConfirmation = false,
        oauthLaunched = false;

  const AuthResult.needsEmailConfirmation({this.message})
      : ok = true,
        needsEmailConfirmation = true,
        oauthLaunched = false;

  const AuthResult.oauthLaunched({this.message})
      : ok = true,
        needsEmailConfirmation = false,
        oauthLaunched = true;

  const AuthResult.failure(this.message)
      : ok = false,
        needsEmailConfirmation = false,
        oauthLaunched = false;
}

/// Gagal menyinkronkan profil ke tabel `public.users`.
///
/// Penyebab yang diketahui (M0): skema saat ini TIDAK punya policy
/// INSERT untuk tabel users (hanya select/update/delete), jadi upsert
/// ditolak RLS sampai policy `users_insert` ditambah dari dashboard
/// Supabase. Bukan kegagalan login — pengguna tetap masuk, hanya
/// profilnya belum tersimpan di database.
class ProfileSyncException implements Exception {
  final String message;

  const ProfileSyncException(
      [this.message = 'Profil belum bisa dibuat, coba lagi nanti.']);

  @override
  String toString() => 'ProfileSyncException: $message';
}

/// Layanan autentikasi email + kata sandi & OAuth (Google/Spotify) via Supabase Auth.
class AuthService {
  final SupabaseClient _client;

  AuthService(this._client);

  GoTrueClient get _auth => _client.auth;

  /// Stream perubahan status login; mengembalikan [User] yang sedang
  /// masuk, atau null kalau keluar / mode tamu.
  Stream<User?> get authStateChanges =>
      _auth.onAuthStateChange.map((state) => state.session?.user);

  /// Pengguna yang sedang masuk, atau null kalau mode tamu.
  User? get currentUser => _auth.currentUser;

  /// Daftar akun baru dengan email + kata sandi.
  Future<AuthResult> signUp({
    required String email,
    required String password,
    String? displayName,
    String? emailRedirectTo,
  }) async {
    try {
      final response = await _auth.signUp(
        email: email.trim(),
        password: password,
        emailRedirectTo:
            emailRedirectTo ?? (kIsWeb ? null : supabaseAuthRedirectUrl),
        data: displayName != null && displayName.trim().isNotEmpty
            ? {'display_name': displayName.trim()}
            : null,
      );
      if (response.session != null) {
        return const AuthResult.success(
          message: 'Akun berhasil dibuat. Selamat datang!',
        );
      }
      if (response.user != null) {
        return const AuthResult.needsEmailConfirmation(
          message:
              'Akun berhasil dibuat. Periksa email kamu untuk konfirmasi akun.',
        );
      }
      return const AuthResult.failure(
        'Pendaftaran gagal. Coba lagi.',
      );
    } on AuthException catch (e) {
      return AuthResult.failure(translateAuthException(e));
    } catch (_) {
      return const AuthResult.failure(
        'Tidak bisa terhubung. Periksa koneksi internet kamu.',
      );
    }
  }

  /// Masuk dengan email + kata sandi.
  Future<AuthResult> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await _auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      if (response.session != null) {
        return const AuthResult.success(message: 'Selamat datang kembali!');
      }
      return const AuthResult.failure(
        'Periksa email kamu untuk konfirmasi akun.',
      );
    } on AuthException catch (e) {
      return AuthResult.failure(translateAuthException(e));
    } catch (_) {
      return const AuthResult.failure(
        'Tidak bisa terhubung. Periksa koneksi internet kamu.',
      );
    }
  }

  /// Kirim ulang email verifikasi akun.
  Future<AuthResult> resendConfirmationEmail({
    required String email,
    String? emailRedirectTo,
  }) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      return const AuthResult.failure('Isi alamat email kamu terlebih dulu.');
    }
    try {
      await _auth.resend(
        type: OtpType.signup,
        email: trimmed,
        emailRedirectTo:
            emailRedirectTo ?? (kIsWeb ? null : supabaseAuthRedirectUrl),
      );
      return const AuthResult.needsEmailConfirmation(
        message:
            'Email konfirmasi dikirim ulang. Periksa kotak masuk atau folder spam.',
      );
    } on AuthException catch (e) {
      return AuthResult.failure(translateAuthException(e));
    } catch (_) {
      return const AuthResult.failure(
        'Tidak bisa mengirim ulang email konfirmasi. Periksa koneksi internet kamu.',
      );
    }
  }

  /// Kirim email atur ulang kata sandi.
  Future<AuthResult> resetPassword({
    required String email,
    String? redirectTo,
  }) async {
    final trimmed = email.trim();
    if (trimmed.isEmpty) {
      return const AuthResult.failure('Isi alamat email kamu terlebih dulu.');
    }
    try {
      await _auth.resetPasswordForEmail(
        trimmed,
        redirectTo: redirectTo ?? (kIsWeb ? null : supabaseAuthRedirectUrl),
      );
      return const AuthResult.success(
        message: 'Link atur ulang kata sandi sudah dikirim ke email kamu.',
      );
    } on AuthException catch (e) {
      return AuthResult.failure(translateAuthException(e));
    } catch (_) {
      return const AuthResult.failure(
        'Tidak bisa mengirim link reset kata sandi. Periksa koneksi internet kamu.',
      );
    }
  }

  /// Masuk lewat OAuth provider (Google atau Spotify).
  Future<AuthResult> signInWithOAuth(
    OAuthProvider provider, {
    String? redirectTo,
    String? scopes,
  }) async {
    try {
      final launched = await _auth.signInWithOAuth(
        provider,
        redirectTo: redirectTo ?? (kIsWeb ? null : supabaseAuthRedirectUrl),
        scopes: scopes,
        authScreenLaunchMode: LaunchMode.externalApplication,
      );
      if (!launched) {
        return const AuthResult.failure(
          'Browser tidak bisa dibuka untuk login. Pastikan ada aplikasi browser terpasang.',
        );
      }
      final label = switch (provider) {
        OAuthProvider.google => 'Google',
        OAuthProvider.spotify => 'Spotify',
        _ => provider.name,
      };
      return AuthResult.oauthLaunched(
        message:
            'Lanjutkan masuk dengan $label di browser, lalu kembali ke OmniX.',
      );
    } on AuthException catch (e) {
      return AuthResult.failure(translateAuthException(e));
    } catch (_) {
      return const AuthResult.failure(
        'Gagal membuka halaman login. Periksa koneksi internet kamu.',
      );
    }
  }

  /// Keluar dari akun (kembali ke mode tamu).
  Future<void> signOut() async {
    await _auth.signOut();
  }

  /// Buat / perbarui baris profil di tabel `public.users` untuk pengguna
  /// yang sedang masuk (id = auth uid, email, display_name).
  Future<void> ensureUserProfile() async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const ProfileSyncException(
        'Profil belum bisa dibuat: belum ada pengguna yang masuk.',
      );
    }
    try {
      await _client.from('users').upsert({
        'id': user.id,
        'email': user.email,
        'display_name':
            user.userMetadata?['display_name'] as String? ??
                user.userMetadata?['full_name'] as String? ??
                user.userMetadata?['name'] as String? ??
                '',
      });
    } on PostgrestException catch (e) {
      // Penolakan RLS (policy INSERT belum ada) mendarat di sini.
      throw ProfileSyncException(
        'Profil belum bisa dibuat (${e.code ?? 'akses ditolak'}). '
        'Login tetap berhasil.',
      );
    } catch (_) {
      throw const ProfileSyncException();
    }
  }

  /// Terjemahkan error mentah GoTrue ke pesan Bahasa Indonesia yang ramah.
  static String translateAuthException(AuthException e) {
    final code = e.code ?? '';
    final raw = e.message.toLowerCase();
    if (code == 'provider_disabled' ||
        raw.contains('provider is not enabled') ||
        raw.contains('unsupported provider')) {
      return 'Login dengan provider ini belum diaktifkan di server Supabase.';
    }
    if (code == 'signup_disabled' || raw.contains('signups not allowed')) {
      return 'Pendaftaran akun baru sedang dinonaktifkan.';
    }
    if (code == 'email_not_confirmed' ||
        raw.contains('email not confirmed')) {
      return 'Periksa email kamu untuk konfirmasi akun.';
    }
    if (code == 'invalid_credentials' ||
        raw.contains('invalid login credentials')) {
      return 'Email atau kata sandi salah.';
    }
    if (code == 'user_already_exists' ||
        code == 'email_exists' ||
        raw.contains('already registered') ||
        raw.contains('already exists')) {
      return 'Email ini sudah terdaftar, coba masuk.';
    }
    if (code == 'weak_password' || raw.contains('password')) {
      return 'Kata sandi terlalu pendek, minimal 6 karakter.';
    }
    if (code == 'invalid_email' || raw.contains('invalid email')) {
      return 'Alamat email tidak valid.';
    }
    if (code == 'over_email_send_rate_limit' ||
        raw.contains('rate limit')) {
      return 'Terlalu banyak percobaan. Tunggu sebentar lalu coba lagi.';
    }
    return 'Terjadi kesalahan, coba lagi.';
  }
}
