import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';

/// Titik masuk tunggal ke Supabase untuk aplikasi.
///
/// Dipanggil sekali dari `main()` sebelum `runApp` (lihat cuplikan di
/// laporan M0). [initialize] aman dipanggil berulang: panggilan kedua
/// dan seterusnya langsung kembali tanpa menginisialisasi ulang.
class SupabaseService {
  bool _initialized = false;
  Future<void>? _initFuture;

  /// Inisialisasi Supabase. Aman dipanggil berulang: panggilan bersamaan
  /// berbagi satu Future yang sama dan tidak menginisialisasi ulang.
  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    if (_initFuture != null) return _initFuture!;
    if (_globallyInitialized) {
      _initialized = true;
      return Future<void>.value();
    }
    return _initFuture ??= _runInitialize();
  }

  Future<void> _runInitialize() async {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: supabasePublishableKey,
      );
      _initialized = true;
    } catch (e) {
      _initFuture = null;
      rethrow;
    }
  }

  /// Pastikan Supabase siap sebelum membaca sesi/auth tanpa memblokir
  /// selamanya jika jaringan lambat.
  Future<void> ensureInitialized({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (_initialized) return;
    if (_initFuture != null) {
      await _initFuture!.timeout(timeout);
      return;
    }
    if (_globallyInitialized) {
      _initialized = true;
      return;
    }
    await initialize().timeout(timeout);
  }

  /// Apakah klien global sudah di-init (oleh instance mana pun).
  /// `Supabase.instance` hanya memakai `assert` (hilang di release build),
  /// jadi WAJIB mengecek `isInitialized` secara eksplisit.
  bool get _globallyInitialized {
    try {
      return Supabase.instance.isInitialized;
    } catch (_) {
      return false;
    }
  }

  /// Apakah [initialize] sudah berhasil dipanggil.
  bool get isInitialized => _initialized || _globallyInitialized;

  /// Klien Supabase yang sudah terinisialisasi.
  ///
  /// Melempar [StateError] kalau [initialize] belum dipanggil — pemanggil
  /// (mis. provider) hanya boleh membaca ini setelah `main()` selesai
  /// menginisialisasi. Instance yang tidak di-init sendiri tetap bisa
  /// membaca klien global yang sudah di-init instance lain.
  SupabaseClient get client {
    if (!_initialized && !_globallyInitialized) {
      throw StateError(
        'Supabase belum diinisialisasi. Panggil '
        'SupabaseService.initialize() di main() sebelum runApp.',
      );
    }
    try {
      return Supabase.instance.client;
    } on Error {
      throw StateError(
        'Supabase belum diinisialisasi. Panggil '
        'SupabaseService.initialize() di main() sebelum runApp.',
      );
    }
  }

  /// Klien Auth (GoTrue) — pintu masuk login/daftar/keluar.
  GoTrueClient get auth => client.auth;

  /// True kalau ada sesi login aktif (pengguna sudah masuk).
  bool get isLoggedIn => auth.currentUser != null;

  /// UID pengguna yang sedang masuk, atau null kalau mode tamu.
  String? get userId => auth.currentUser?.id;

  /// Email pengguna yang sedang masuk, atau null kalau mode tamu.
  String? get userEmail => auth.currentUser?.email;
}
