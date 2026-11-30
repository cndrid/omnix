import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import '../providers/auth_provider.dart';
import '../theme/omnix_theme.dart';
import 'widgets/bubble_motion.dart';

/// S02 Layar Masuk & Daftar di atas smoked frosted glass dengan Vinyl Crest.
class AuthView extends ConsumerStatefulWidget {
  final bool initialIsSignUp;
  final VoidCallback? onAuthenticated;

  const AuthView({
    super.key,
    this.initialIsSignUp = false,
    this.onAuthenticated,
  });

  @override
  ConsumerState<AuthView> createState() => _AuthViewState();
}

class _AuthViewState extends ConsumerState<AuthView> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _displayNameController = TextEditingController();

  late bool _isSignUp = widget.initialIsSignUp;
  bool _obscurePassword = true;
  bool _handledAuthPop = false;

  static final _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(authControllerProvider.notifier).resetState();
      }
    });
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  void _toggleMode() {
    ref.read(authControllerProvider.notifier).resetState();
    setState(() => _isSignUp = !_isSignUp);
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final controller = ref.read(authControllerProvider.notifier);
    if (_isSignUp) {
      await controller.signUp(
        email: _emailController.text,
        password: _passwordController.text,
        displayName: _displayNameController.text.trim().isEmpty
            ? null
            : _displayNameController.text.trim(),
      );
    } else {
      await controller.signIn(
        email: _emailController.text,
        password: _passwordController.text,
      );
    }
    if (!mounted) return;
    final state = ref.read(authControllerProvider);
    if (!_handledAuthPop &&
        state.status == AuthStatus.success &&
        !state.needsEmailConfirmation) {
      _handledAuthPop = true;
      widget.onAuthenticated?.call();
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _forgotPassword() async {
    final email = _emailController.text.trim();
    if (!_emailRegex.hasMatch(email)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Isi alamat email yang valid terlebih dulu.'),
        ),
      );
      return;
    }
    await ref.read(authControllerProvider.notifier).resetPassword(email);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final authState = ref.watch(authControllerProvider);
    final isLoading = authState.isLoading;
    final accentText =
        isDark ? const Color(0xFFA5B4FC) : const Color(0xFF5B3DF5);
    const pillAccent = Color(0xFF7C5CFF);

    ref.listen<AsyncValue<User?>>(authStateProvider, (previous, next) {
      if (_handledAuthPop) return;
      if (previous?.valueOrNull == null && next.valueOrNull != null) {
        _handledAuthPop = true;
        unawaited(
          ref.read(authControllerProvider.notifier).syncProfileAfterOAuth(),
        );
        widget.onAuthenticated?.call();
        if (mounted) {
          Navigator.of(context).pop(true);
        }
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: [
          TextButton(
            onPressed: isLoading
                ? null
                : () => Navigator.of(context).pop(true),
            child: Text(
              'Mode Tamu',
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Compact Vinyl Crest
                Center(
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        center: Alignment(-0.3, -0.35),
                        colors: [
                          Color(0xFF2D2C34),
                          Color(0xFF141418),
                          Color(0xFF09090C),
                        ],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.36),
                          blurRadius: 24,
                          offset: const Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: pillAccent,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.35),
                            width: 1.5,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Color(0xFF141418),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  _isSignUp ? 'Buat Akun OmniX' : 'Masuk ke OmniX',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: accentText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _isSignUp
                      ? 'Buat akun untuk menyimpan lagu, playlist, dan riwayat putar.'
                      : 'Sinkronkan lagu disukai, playlist, dan riwayat putar Anda.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: OmniXTokens.typeSm,
                  ),
                ),
                const SizedBox(height: 22),

                if (authState.needsEmailConfirmation) ...[
                  _InfoCard(
                    icon: Icons.mark_email_read_outlined,
                    title: 'Periksa email kamu',
                    body: authState.message ??
                        'Periksa email kamu untuk konfirmasi akun.',
                  ),
                  const SizedBox(height: 14),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: isLoading
                        ? null
                        : () => ref
                            .read(authControllerProvider.notifier)
                            .resendConfirmationEmail(_emailController.text),
                    child: const Text('Kirim ulang email konfirmasi'),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      shape: const StadiumBorder(),
                      backgroundColor: pillAccent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: isLoading
                        ? null
                        : () {
                            ref
                                .read(authControllerProvider.notifier)
                                .resetState();
                            setState(() => _isSignUp = false);
                          },
                    child: const Text(
                      'Kembali Masuk',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ] else
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(
                        alpha: isDark ? 0.09 : 0.68,
                      ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.18)
                            : Colors.white.withValues(alpha: 0.88),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_isSignUp) ...[
                          TextFormField(
                            controller: _displayNameController,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.words,
                            enabled: !isLoading,
                            decoration: const InputDecoration(
                              labelText: 'Nama tampil',
                              hintText: 'Nama yang dilihat pengguna lain',
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Isi nama tampil kamu.';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 14),
                        ],
                        TextFormField(
                          controller: _emailController,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          enabled: !isLoading,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            hintText: 'nama@email.com',
                          ),
                          validator: (value) {
                            final email = value?.trim() ?? '';
                            if (email.isEmpty) {
                              return 'Isi alamat email kamu.';
                            }
                            if (!_emailRegex.hasMatch(email)) {
                              return 'Alamat email tidak valid.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          enabled: !isLoading,
                          onFieldSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: 'Kata sandi',
                            hintText: 'Minimal 6 karakter',
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Tampilkan kata sandi'
                                  : 'Sembunyikan kata sandi',
                              onPressed: () {
                                setState(
                                  () => _obscurePassword = !_obscurePassword,
                                );
                              },
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          validator: (value) {
                            if (value == null || value.isEmpty) {
                              return 'Isi kata sandi kamu.';
                            }
                            if (value.length < 6) {
                              return 'Kata sandi minimal 6 karakter.';
                            }
                            return null;
                          },
                        ),
                        if (!_isSignUp)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: isLoading ? null : _forgotPassword,
                              child: const Text('Lupa kata sandi?'),
                            ),
                          )
                        else
                          const SizedBox(height: 14),
                        if (authState.isInfoOnly && authState.message != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: pillAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: pillAccent.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              authState.message!,
                              style: TextStyle(
                                color: scheme.onSurface,
                                fontSize: OmniXTokens.typeSm,
                              ),
                            ),
                          ),
                        if (authState.status == AuthStatus.error &&
                            authState.message != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              authState.message!,
                              style: TextStyle(
                                color: scheme.error,
                                fontSize: OmniXTokens.typeSm,
                              ),
                            ),
                          ),
                        SpringBubbleTap(
                          rippleColor: pillAccent,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              shape: const StadiumBorder(),
                              backgroundColor: pillAccent,
                              foregroundColor: Colors.white,
                            ),
                            onPressed: isLoading ? null : _submit,
                            child: isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    _isSignUp
                                        ? 'Daftar Sekarang'
                                        : 'Masuk Sekarang',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: Divider(
                                color: scheme.outline.withValues(alpha: 0.6),
                              ),
                            ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                'atau lanjutkan dengan',
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                  fontSize: OmniXTokens.typeXs,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Divider(
                                color: scheme.outline.withValues(alpha: 0.6),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: isLoading
                              ? null
                              : () => ref
                                  .read(authControllerProvider.notifier)
                                  .signInWithGoogle(),
                          icon: const Icon(Icons.g_mobiledata_rounded, size: 24),
                          label: const Text(
                            'Lanjutkan dengan Google',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(46),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: isLoading
                              ? null
                              : () => ref
                                  .read(authControllerProvider.notifier)
                                  .signInWithSpotify(),
                          icon: const Icon(
                            Icons.graphic_eq_rounded,
                            size: 20,
                            color: Color(0xFF1DB954),
                          ),
                          label: const Text(
                            'Lanjutkan dengan Spotify',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: isLoading ? null : _toggleMode,
                          child: Text(
                            _isSignUp
                                ? 'Sudah punya akun? Masuk'
                                : 'Belum punya akun? Daftar',
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 18),
                TextButton(
                  onPressed: isLoading
                      ? null
                      : () => Navigator.of(context).pop(true),
                  child: Text(
                    'Lanjut tanpa akun (Mode Tamu)',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      decoration: TextDecoration.underline,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (authState.profileSyncWarning) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Catatan: profil kamu belum tersimpan di server, tapi kamu sudah masuk.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: OmniXTokens.typeSm,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: isDark ? 0.09 : 0.72),
        borderRadius: BorderRadius.circular(OmniXTokens.radiusCard),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.18)
              : scheme.outline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 28, color: OmniXTokens.successGreen),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: scheme.onSurface,
              fontSize: OmniXTokens.typeLg,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: OmniXTokens.typeBase,
            ),
          ),
        ],
      ),
    );
  }
}
