import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum GlassTier {
  glass1,
  glass2,
  glass3,
}

/// Kontainer permukaan solid bertingkat (pengganti Liquid Glass agar ringan
/// di perangkat spek minimum tanpa BackdropFilter blur).
class LiquidGlassBox extends ConsumerWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final GlassTier tier;
  final bool elevatedShadow;
  final Color? tintColor;

  const LiquidGlassBox({
    super.key,
    required this.child,
    required this.borderRadius,
    this.padding,
    this.tier = GlassTier.glass1,
    this.elevatedShadow = false,
    this.tintColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    final Color baseSurface = switch (tier) {
      GlassTier.glass1 || GlassTier.glass2 => scheme.surface,
      GlassTier.glass3 => scheme.surfaceContainerHighest,
    };

    final Color effectiveFill = tintColor == null
        ? baseSurface
        : Color.alphaBlend(
            tintColor!.withValues(alpha: isDark ? 0.16 : 0.10),
            baseSurface,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: effectiveFill,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: scheme.outline, width: 1),
          boxShadow: elevatedShadow
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ]
              : null,
        ),
        child: child,
      ),
    );
  }
}
