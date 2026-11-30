import 'package:flutter/material.dart';

import '../../theme/omnix_theme.dart';
import 'liquid_glass_box.dart';

/// Pembungkus aksi bubble dengan efek pantul elastis (spring pop) dan
/// cincin ripple ungu transparan saat ditekan atau diketuk.
class SpringBubbleTap extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final Color rippleColor;
  final bool enableRipple;
  final BorderRadius? borderRadius;

  const SpringBubbleTap({
    super.key,
    required this.child,
    this.onTap,
    this.rippleColor = const Color(0xFF7C5CFF),
    this.enableRipple = true,
    this.borderRadius,
  });

  @override
  State<SpringBubbleTap> createState() => _SpringBubbleTapState();
}

class _SpringBubbleTapState extends State<SpringBubbleTap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _popScale;
  late final Animation<double> _ringScale;
  late final Animation<double> _ringOpacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );
    _popScale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.86)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 25,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.86, end: 1.11)
            .chain(CurveTween(curve: Curves.easeOutBack)),
        weight: 37,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.11, end: 0.97)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 22,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.97, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 16,
      ),
    ]).animate(_controller);

    _ringScale = Tween<double>(begin: 0.92, end: 1.46).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _ringOpacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween<double>(begin: 0.55, end: 0.25), weight: 40),
      TweenSequenceItem(tween: Tween<double>(begin: 0.25, end: 0.0), weight: 60),
    ]).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _triggerMotion() {
    if (!mounted) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    _controller.forward(from: 0.0);
  }

  void _handleTap() {
    _triggerMotion();
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final Widget animatedChild = Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        if (widget.enableRipple)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  if (_controller.isCompleted || _controller.isDismissed) {
                    return const SizedBox.shrink();
                  }
                  final opacity = _ringOpacity.value.clamp(0.0, 1.0);
                  if (opacity <= 0.01) return const SizedBox.shrink();
                  return Transform.scale(
                    scale: _ringScale.value,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius:
                            widget.borderRadius ?? BorderRadius.circular(999),
                        border: Border.all(
                          color: widget.rippleColor.withValues(alpha: opacity),
                          width: 2,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final scale = (_controller.isAnimating) ? _popScale.value : 1.0;
            return Transform.scale(scale: scale, child: child);
          },
          child: widget.child,
        ),
      ],
    );

    if (widget.onTap != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _handleTap,
        child: animatedChild,
      );
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _triggerMotion(),
      child: animatedChild,
    );
  }
}

/// Bilah kapsul kaca dengan bubble geser elastis (*gel squish* horizontal
/// dan *overshoot* halus) untuk navbar bawah maupun dock pemutar.
class ElasticSlidingBubbleBar extends StatefulWidget {
  final int itemCount;
  final int selectedIndex;
  final Color bubbleColor;
  final GlassTier glassTier;
  final double height;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final bool elevatedShadow;
  final Widget Function(
    BuildContext context,
    int index,
    bool isSelected,
    Animation<double> hopAnimation,
  ) itemBuilder;
  final ValueChanged<int> onSelect;

  const ElasticSlidingBubbleBar({
    super.key,
    required this.itemCount,
    required this.selectedIndex,
    required this.bubbleColor,
    required this.itemBuilder,
    required this.onSelect,
    this.glassTier = GlassTier.glass1,
    this.height = OmniXTokens.minTouchTarget,
    this.padding = const EdgeInsets.all(6),
    this.borderRadius = OmniXTokens.radiusNavbar,
    this.elevatedShadow = true,
  });

  @override
  State<ElasticSlidingBubbleBar> createState() =>
      _ElasticSlidingBubbleBarState();
}

class _ElasticSlidingBubbleBarState extends State<ElasticSlidingBubbleBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _squishX;
  late final Animation<double> _squishY;
  late final Animation<double> _hopAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      value: 1.0,
    );
    _squishX = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.18)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 32,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.18, end: 0.94)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 36,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.94, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 32,
      ),
    ]).animate(_controller);

    _squishY = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.84)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 32,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.84, end: 1.07)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 36,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.07, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 32,
      ),
    ]).animate(_controller);

    _hopAnimation = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 40,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: -0.22)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 35,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: -0.22, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 25,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant ElasticSlidingBubbleBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      final reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!reduceMotion) {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final clampedIndex = widget.selectedIndex.clamp(0, widget.itemCount - 1);

    return LiquidGlassBox(
      tier: widget.glassTier,
      borderRadius: widget.borderRadius,
      elevatedShadow: widget.elevatedShadow,
      padding: widget.padding,
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final slotWidth = constraints.maxWidth / widget.itemCount;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 360),
                  curve: Curves.easeOutBack,
                  left: slotWidth * clampedIndex,
                  top: 0,
                  bottom: 0,
                  width: slotWidth,
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        final sx =
                            _controller.isAnimating ? _squishX.value : 1.0;
                        final sy =
                            _controller.isAnimating ? _squishY.value : 1.0;
                        return Transform.scale(
                          scaleX: sx,
                          scaleY: sy,
                          child: child,
                        );
                      },
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: widget.bubbleColor,
                          borderRadius: BorderRadius.circular(
                            OmniXTokens.radiusPill,
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.28),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: widget.bubbleColor.withValues(alpha: 0.38),
                              blurRadius: 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (int i = 0; i < widget.itemCount; i++)
                      Expanded(
                        child: widget.itemBuilder(
                          context,
                          i,
                          i == clampedIndex,
                          _hopAnimation,
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Efek mendarat lembut (*pill settle*) untuk baris lagu aktif maupun
/// mini player saat lagu berganti.
class SpringPillSettle extends StatefulWidget {
  final Widget child;
  final Object? triggerKey;

  const SpringPillSettle({
    super.key,
    required this.child,
    required this.triggerKey,
  });

  @override
  State<SpringPillSettle> createState() => _SpringPillSettleState();
}

class _SpringPillSettleState extends State<SpringPillSettle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _dy;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1.0,
    );
    _scale = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 0.96, end: 1.015)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 65,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.015, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 35,
      ),
    ]).animate(_controller);
    _dy = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 4.0, end: -1.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 65,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: -1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 35,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant SpringPillSettle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.triggerKey != widget.triggerKey) {
      final reduceMotion =
          MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (!reduceMotion) {
        _controller.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        if (!_controller.isAnimating) return child!;
        return Transform.translate(
          offset: Offset(0, _dy.value),
          child: Transform.scale(scale: _scale.value, child: child),
        );
      },
      child: widget.child,
    );
  }
}
