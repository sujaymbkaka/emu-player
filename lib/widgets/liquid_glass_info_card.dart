import 'dart:ui' as ui;

import 'package:flutter/material.dart';

class LiquidGlassInfoCard extends StatefulWidget {
  const LiquidGlassInfoCard({
    required this.child,
    required this.primaryColor,
    required this.secondaryColor,
    this.onTap,
    this.batterySaver = false,
    this.reduceEffects = false,
    super.key,
  });

  final Widget child;
  final VoidCallback? onTap;
  final Color? primaryColor;
  final Color? secondaryColor;
  final bool batterySaver;
  final bool reduceEffects;

  @override
  State<LiquidGlassInfoCard> createState() => _LiquidGlassInfoCardState();
}

class _LiquidGlassInfoCardState extends State<LiquidGlassInfoCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _radius = BorderRadius.all(Radius.circular(20));
  static const _fallbackPrimary = Color(0xFF552C83);
  static const _fallbackSecondary = Color(0xFF171126);

  late final AnimationController _reflectionController;
  bool _pressed = false;
  bool _hovered = false;
  bool _lifecycleResumed = true;
  bool _tickerEnabled = true;

  bool get _reducedMotion =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reflectionController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _updateReflection();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleResumed = state == AppLifecycleState.resumed;
    _updateReflection();
  }

  @override
  void didUpdateWidget(covariant LiquidGlassInfoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.batterySaver != widget.batterySaver ||
        oldWidget.reduceEffects != widget.reduceEffects) {
      _updateReflection();
    }
  }

  void _updateReflection() {
    final shouldAnimate = !widget.batterySaver &&
        !widget.reduceEffects &&
        !_reducedMotion &&
        _lifecycleResumed &&
        _tickerEnabled;
    if (!shouldAnimate) {
      _reflectionController.stop();
    } else if (!_reflectionController.isAnimating) {
      _reflectionController.repeat();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reflectionController.dispose();
    super.dispose();
  }

  Widget _backgroundLayer({
    required Color primary,
    required Color secondary,
    required bool highlighted,
    required bool reducedMotion,
    required bool isDark,
  }) {
    final decoration = BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Color.lerp(primary, Colors.white, .10)!
                    .withValues(alpha: highlighted ? .42 : .32),
                Color.lerp(secondary, const Color(0xFF100B1D), .2)!
                    .withValues(alpha: .74),
                Color.lerp(primary, const Color(0xFF130F20), .72)!
                    .withValues(alpha: .82),
              ]
            : [
                Color.lerp(primary, Colors.white, .88)!
                    .withValues(alpha: highlighted ? .96 : .9),
                Color.lerp(secondary, Colors.white, .94)!
                    .withValues(alpha: .96),
                Color.lerp(primary, Colors.white, .82)!.withValues(alpha: .92),
              ],
        stops: const [0, .48, 1],
      ),
    );

    if (widget.reduceEffects) {
      return DecoratedBox(decoration: decoration);
    }

    return BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: AnimatedContainer(
        duration: Duration(milliseconds: reducedMotion ? 0 : 800),
        curve: Curves.easeInOutCubic,
        decoration: decoration,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primaryColor ?? _fallbackPrimary;
    final secondary = widget.secondaryColor ?? _fallbackSecondary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reducedMotion = _reducedMotion;
    final highlighted = _hovered || _pressed;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed && !reducedMotion ? .985 : 1,
          duration: Duration(milliseconds: reducedMotion ? 0 : 180),
          curve: Curves.easeOutCubic,
          child: Material(
            color: Colors.transparent,
            elevation: highlighted ? 8 : 4,
            shadowColor: primary.withValues(alpha: highlighted ? .36 : .22),
            shape: RoundedRectangleBorder(
              borderRadius: _radius,
              side: BorderSide(
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: highlighted ? .24 : .12),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: _backgroundLayer(
                    primary: primary,
                    secondary: secondary,
                    highlighted: highlighted,
                    reducedMotion: reducedMotion,
                    isDark: isDark,
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _reflectionController,
                      builder: (context, _) => CustomPaint(
                        painter: _GlassReflectionPainter(
                          progress: _reflectionController.value,
                          color: primary,
                          intensity: _pressed
                              ? .24
                              : _hovered
                                  ? .20
                                  : .13,
                          animate: !reducedMotion &&
                              !widget.batterySaver &&
                              !widget.reduceEffects,
                        ),
                      ),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: widget.onTap == null
                      ? widget.child
                      : InkWell(
                          onTap: widget.onTap,
                          borderRadius: _radius,
                          splashColor: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: .12),
                          highlightColor: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: .045),
                          child: widget.child,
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

class _GlassReflectionPainter extends CustomPainter {
  const _GlassReflectionPainter({
    required this.progress,
    required this.color,
    required this.intensity,
    required this.animate,
  });

  final double progress;
  final Color color;
  final double intensity;
  final bool animate;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-.8, -1.4),
        radius: 1.3,
        colors: [
          Colors.white.withValues(alpha: intensity * .72),
          color.withValues(alpha: intensity * .22),
          Colors.transparent,
        ],
        stops: const [0, .42, 1],
      ).createShader(bounds);
    canvas.drawRect(bounds, glow);

    final sweep =
        animate ? ((progress * 1.8) - .4) * size.width : .2 * size.width;
    final reflection = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.transparent,
          Colors.white.withValues(alpha: intensity * .5),
          Colors.transparent,
        ],
        stops: const [0, .5, 1],
      ).createShader(
        Rect.fromLTWH(
            sweep - size.width * .35, 0, size.width * .7, size.height),
      );
    canvas.save();
    canvas.clipRect(bounds);
    canvas.rotate(-.08);
    canvas.drawRect(bounds, reflection);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlassReflectionPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.intensity != intensity ||
      oldDelegate.animate != animate;
}
