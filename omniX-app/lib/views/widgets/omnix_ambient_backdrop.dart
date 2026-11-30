import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../theme/omnix_theme.dart';

/// Latar belakang solid bersih untuk seluruh halaman OmniX (tanpa blur berat
/// agar tetap mulus dan hemat GPU/baterai di HP spek minimum).
class OmniXAmbientBackdrop extends ConsumerWidget {
  final Widget child;

  const OmniXAmbientBackdrop({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ColoredBox(
      color: isDark ? OmniXTokens.darkCanvas : OmniXTokens.lightCanvas,
      child: child,
    );
  }
}
