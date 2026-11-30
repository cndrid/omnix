import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/auth_service.dart';
import '../services/supabase_service.dart';

/// Instance [SupabaseService] (sudah di-init di `main()`).
final supabaseServiceProvider = Provider<SupabaseService>((ref) {
  return SupabaseService();
});

/// Layanan auth; dibuat dari klien Supabase yang sudah terinisialisasi.
final authServiceProvider = Provider<AuthService>((ref) {
  final supabase = ref.watch(supabaseServiceProvider);
  return AuthService(supabase.client);
});

/// Stream pengguna yang sedang masuk (null = mode tamu / belum login).
/// Menunggu inisialisasi Supabase di latar belakang (dengan timeout wajar)
/// agar `main()` tidak memblokir `runApp()` saat startup.
final authStateProvider = StreamProvider<User?>((ref) async* {
  final supabase = ref.watch(supabaseServiceProvider);
  try {
    await supabase.ensureInitialized();
    final auth = ref.watch(authServiceProvider);
    yield auth.currentUser;
    yield* auth.authStateChanges;
  } catch (_) {
    yield null;
  }
});

/// True kalau ada pengguna yang sedang masuk.
final isLoggedInProvider = Provider<bool>((ref) {
  return ref.watch(authStateProvider).valueOrNull != null;
});

/// Status proses login/daftar di [AuthController].
enum AuthStatus { idle, loading, error, success }

/// State form auth: status + pesan + penanda khusus.
class AuthState {
  final AuthStatus status;
  final String? message;

  /// True kalau akun baru dibuat tapi email belum dikonfirmasi —
  /// UI menampilkan state "cek email", bukan menganggap pengguna masuk.
  final bool needsEmailConfirmation;

  /// True kalau login berhasil tapi profil gagal disinkronkan ke tabel
  /// `public.users`. Login tetap berhasil; UI boleh menampilkan peringatan
  /// ringan, bukan error.
  final bool profileSyncWarning;

  /// True kalau pesan hanya info non-blocking (mis. link reset terkirim atau
  /// browser OAuth dibuka) — layar tidak perlu ditutup otomatis.
  final bool isInfoOnly;

  const AuthState({
    this.status = AuthStatus.idle,
    this.message,
    this.needsEmailConfirmation = false,
    this.profileSyncWarning = false,
    this.isInfoOnly = false,
  });

  const AuthState.idle() : this();

  const AuthState.loading() : this(status: AuthStatus.loading);

  const AuthState.error(this.message)
      : status = AuthStatus.error,
        needsEmailConfirmation = false,
        profileSyncWarning = false,
        isInfoOnly = false;

  const AuthState.info(this.message)
      : status = AuthStatus.idle,
        needsEmailConfirmation = false,
        profileSyncWarning = false,
        isInfoOnly = true;

  const AuthState.success({
    this.message,
    this.profileSyncWarning = false,
  })  : status = AuthStatus.success,
        needsEmailConfirmation = false,
        isInfoOnly = false;

  const AuthState.needsEmailConfirmation(this.message)
      : status = AuthStatus.success,
        needsEmailConfirmation = true,
        profileSyncWarning = false,
        isInfoOnly = false;

  bool get isLoading => status == AuthStatus.loading;
}

/// Controller login/daftar/keluar & OAuth untuk layar auth.
class AuthController extends StateNotifier<AuthState> {
  final Future<AuthService> Function() _resolveAuthService;
  final void Function()? _onSupabaseReady;

  AuthController({
    AuthService? authService,
    Future<AuthService> Function()? resolveAuthService,
    void Function()? onSupabaseReady,
  })  : assert(authService != null || resolveAuthService != null),
        _resolveAuthService =
            resolveAuthService ?? (() async => authService!),
        _onSupabaseReady = onSupabaseReady,
        super(const AuthState.idle());

  Future<AuthService?> _requireService() async {
    try {
      return await _resolveAuthService();
    } catch (e) {
      debugPrint('[OmniX-auth] _requireService failed: $e');
      state = const AuthState.error(
        'Layanan akun belum siap. Periksa koneksi internet lalu coba lagi.',
      );
      return null;
    }
  }

  /// Kembalikan form auth ke kondisi bersih (dipanggil saat layar dibuka/toggle).
  void resetState() {
    state = const AuthState.idle();
  }

  /// Daftar akun baru. Hasil "cek email" masuk ke state
  /// [AuthState.needsEmailConfirmation], bukan error.
  Future<void> signUp({
    required String email,
    required String password,
    String? displayName,
  }) async {
    state = const AuthState.loading();
    final service = await _requireService();
    if (service == null) return;
    final result = await service.signUp(
      email: email,
      password: password,
      displayName: displayName,
    );
    if (!result.ok) {
      state = AuthState.error(result.message ?? 'Pendaftaran gagal.');
      return;
    }
    if (result.needsEmailConfirmation) {
      state = AuthState.needsEmailConfirmation(result.message);
      return;
    }
    await _finishSuccessfulAuth(service, result.message);
  }

  /// Masuk dengan email + kata sandi.
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    state = const AuthState.loading();
    final service = await _requireService();
    if (service == null) return;
    final result = await service.signIn(
      email: email,
      password: password,
    );
    if (!result.ok) {
      state = AuthState.error(result.message ?? 'Tidak bisa masuk.');
      return;
    }
    await _finishSuccessfulAuth(service, result.message);
  }

  /// Kirim ulang email verifikasi akun.
  Future<void> resendConfirmationEmail(String email) async {
    state = const AuthState.loading();
    final service = await _requireService();
    if (service == null) return;
    final result = await service.resendConfirmationEmail(email: email);
    if (!result.ok) {
      state = AuthState.error(
        result.message ?? 'Gagal mengirim ulang email konfirmasi.',
      );
      return;
    }
    state = AuthState.needsEmailConfirmation(result.message);
  }

  /// Kirim email atur ulang kata sandi.
  Future<void> resetPassword(String email) async {
    state = const AuthState.loading();
    final service = await _requireService();
    if (service == null) return;
    final result = await service.resetPassword(email: email);
    if (!result.ok) {
      state = AuthState.error(
        result.message ?? 'Gagal mengirim link reset kata sandi.',
      );
      return;
    }
    state = AuthState.info(result.message);
  }

  /// Masuk lewat OAuth provider (Google / Spotify).
  Future<void> signInWithOAuth(OAuthProvider provider) async {
    state = const AuthState.loading();
    final service = await _requireService();
    if (service == null) return;
    final result = await service.signInWithOAuth(
      provider,
      scopes: provider == OAuthProvider.spotify ? 'user-read-email' : null,
    );
    if (!result.ok) {
      state = AuthState.error(
        result.message ?? 'Tidak bisa membuka halaman login.',
      );
      return;
    }
    state = AuthState.info(result.message);
  }

  Future<void> signInWithGoogle() => signInWithOAuth(OAuthProvider.google);

  Future<void> signInWithSpotify() => signInWithOAuth(OAuthProvider.spotify);

  /// Sinkronkan profil setelah login OAuth berhasil lewat callback deep link.
  Future<void> syncProfileAfterOAuth() async {
    try {
      final service = await _resolveAuthService();
      await service.ensureUserProfile();
    } catch (_) {
      // Login OAuth tetap dianggap berhasil walau sinkronisasi profil gagal.
    }
  }

  /// Keluar dari akun (kembali ke mode tamu).
  Future<void> signOut() async {
    state = const AuthState.loading();
    final service = await _requireService();
    if (service == null) return;
    try {
      await service.signOut();
      state = const AuthState.idle();
    } catch (_) {
      state = const AuthState.error('Tidak bisa keluar, coba lagi.');
    }
  }

  Future<void> _finishSuccessfulAuth(
    AuthService service,
    String? message,
  ) async {
    try {
      await service.ensureUserProfile();
      _onSupabaseReady?.call();
      state = AuthState.success(message: message);
    } on ProfileSyncException {
      _onSupabaseReady?.call();
      state = AuthState.success(
        message: message,
        profileSyncWarning: true,
      );
    }
  }
}

final authControllerProvider =
    StateNotifierProvider<AuthController, AuthState>((ref) {
  final supabase = ref.watch(supabaseServiceProvider);
  return AuthController(
    resolveAuthService: () async {
      final wasInitialized = supabase.isInitialized;
      await supabase.ensureInitialized(
        timeout: const Duration(seconds: 8),
      );
      if (!wasInitialized) {
        ref.invalidate(authStateProvider);
      }
      return AuthService(supabase.client);
    },
    onSupabaseReady: () => ref.invalidate(authStateProvider),
  );
});
