import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/omnix_theme.dart';
import 'auth_view.dart';
import 'widgets/bubble_motion.dart';

/// S01 Layar sambut / Mode Tamu (gaya Vinyl Hero di atas smoked frosted glass).
///
/// Menampilkan 3 slide pengenalan singkat, ilustrasi piringan vinyl interaktif
/// dengan logo OmniX di tengah, kredit pembuat `by cndr.id`, tombol MULAI sebagai
/// tamu, serta tombol Masuk / Daftar yang membuka [AuthView].
class WelcomeView extends StatefulWidget {
  final VoidCallback onContinueAsGuest;

  const WelcomeView({
    super.key,
    required this.onContinueAsGuest,
  });

  @override
  State<WelcomeView> createState() => _WelcomeViewState();
}

class _WelcomeViewState extends State<WelcomeView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController;
  int _slideIndex = 0;

  static const List<(String, String)> _slides = [
    (
      'Enjoy With omniX',
      'Dengarkan lagu resmi, susun playlist sendiri, dan nikmati audio tanpa batas.',
    ),
    (
      'Putar Offline di Mana Saja',
      'Unduh lagu ke perangkat agar tetap menemani saat jaringan terputus.',
    ),
    (
      'Lirik Sinkron Real-Time',
      'Ikuti setiap bait lagu dengan piringan vinyl interaktif dan mode fokus.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _spinController.stop();
    } else if (!_spinController.isAnimating) {
      _spinController.repeat();
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  Future<void> _openAuth(BuildContext context) async {
    final entered = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => const AuthView(),
      ),
    );
    if (entered == true) {
      widget.onContinueAsGuest();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final (headline, subtitle) = _slides[_slideIndex];
    final accentText =
        isDark ? const Color(0xFFA5B4FC) : const Color(0xFF5B3DF5);
    const pillAccent = Color(0xFF7C5CFF);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'by cndr.id',
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              GestureDetector(
                onHorizontalDragEnd: (details) {
                  final vx = details.primaryVelocity ?? 0;
                  if (vx < -180) {
                    setState(() => _slideIndex = (_slideIndex + 1) % 3);
                  } else if (vx > 180) {
                    setState(() => _slideIndex = (_slideIndex + 2) % 3);
                  }
                },
                child: Column(
                  children: [
                    AnimatedSwitcher(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      child: Column(
                        key: ValueKey('welcome_slide_$_slideIndex'),
                        children: [
                          Text(
                            headline,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              color: accentText,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text(
                              subtitle,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: scheme.onSurfaceVariant,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (int i = 0; i < _slides.length; i++) ...[
                          Semantics(
                            button: true,
                            label: 'Slide pengenalan ${i + 1}',
                            selected: i == _slideIndex,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => setState(() => _slideIndex = i),
                              child: Padding(
                                padding: const EdgeInsets.all(6),
                                child: AnimatedContainer(
                                  duration: reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 320),
                                  curve: Curves.easeOutBack,
                                  height: 8,
                                  width: i == _slideIndex ? 22 : 8,
                                  decoration: BoxDecoration(
                                    color: i == _slideIndex
                                        ? pillAccent
                                        : scheme.onSurfaceVariant
                                            .withValues(alpha: 0.4),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Center(
                child: Builder(
                  builder: (context) {
                    final vinylSize =
                        (MediaQuery.sizeOf(context).height * 0.28)
                            .clamp(164.0, 224.0);
                    return AnimatedBuilder(
                      animation: _spinController,
                      builder: (context, child) {
                        return Transform.rotate(
                          angle: reduceMotion
                              ? 0
                              : _spinController.value * 2 * math.pi,
                          child: child,
                        );
                      },
                      child: _VinylHeroDisc(size: vinylSize),
                    );
                  },
                ),
              ),
              const Spacer(),
              Row(
                children: [
                  Expanded(
                    child: SpringBubbleTap(
                      enableRipple: false,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52),
                          shape: const StadiumBorder(),
                          backgroundColor: Colors.white.withValues(
                            alpha: isDark ? 0.10 : 0.72,
                          ),
                          side: BorderSide(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.22)
                                : scheme.outline,
                          ),
                          foregroundColor: scheme.onSurface,
                        ),
                        onPressed: () => _openAuth(context),
                        child: const Text(
                          'Masuk / Daftar',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SpringBubbleTap(
                    rippleColor: pillAccent,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(126, 52),
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        shape: const StadiumBorder(),
                        backgroundColor: pillAccent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: widget.onContinueAsGuest,
                      icon: const Text(
                        'MULAI',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      label: const Icon(Icons.arrow_forward_rounded, size: 18),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Mode tamu langsung memutar lagu tanpa akun. Masuk hanya untuk sinkronisasi koleksi.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: OmniXTokens.typeXs,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _VinylHeroDisc extends StatelessWidget {
  final double size;

  const _VinylHeroDisc({required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          center: Alignment(-0.3, -0.35),
          colors: [
            Color(0xFF2D2C34),
            Color(0xFF141418),
            Color(0xFF09090C),
          ],
          stops: [0.0, 0.58, 1.0],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.18),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 36,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _VinylGroovePainter(),
        child: Center(
          child: Container(
            width: size * 0.36,
            height: size * 0.36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF7C5CFF), Color(0xFF4338CA)],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.30),
                width: 2,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.asset(
                    'assets/images/logo.png',
                    width: size * 0.14,
                    height: size * 0.14,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const Text(
                      'OmniX',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF141418),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _VinylGroovePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = Colors.white.withValues(alpha: 0.06);
    final maxR = size.width / 2 - 4;
    final minR = size.width * 0.22;
    for (double r = minR; r < maxR; r += 5.5) {
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
