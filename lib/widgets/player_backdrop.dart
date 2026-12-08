import 'dart:math' as math;

import 'package:flutter/material.dart';

class PlayerBackdrop extends StatefulWidget {
  const PlayerBackdrop({
    required this.accent,
    required this.enabled,
    required this.batterySaver,
    required this.amoled,
    super.key,
  });

  final Color accent;
  final bool enabled;
  final bool batterySaver;
  final bool amoled;

  @override
  State<PlayerBackdrop> createState() => _PlayerBackdropState();
}

class _PlayerBackdropState extends State<PlayerBackdrop>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  bool get _shouldAnimate =>
      widget.enabled &&
      !widget.batterySaver &&
      _lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    );
    _updateAnimation();
  }

  @override
  void didUpdateWidget(covariant PlayerBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.batterySaver != widget.batterySaver) {
      _updateAnimation();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    _updateAnimation();
  }

  void _updateAnimation() {
    if (_shouldAnimate) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.amoled
        ? Colors.black
        : Theme.of(context).colorScheme.surface;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 700),
      decoration: BoxDecoration(
        color: base,
        gradient: widget.amoled
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  Color.lerp(base, widget.accent, .20)!,
                  base,
                  Color.lerp(base, widget.accent, .10)!,
                ],
              ),
      ),
      child: _shouldAnimate
          ? AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _ParticlePainter(
                  progress: _controller.value,
                  color: widget.accent,
                ),
                child: const SizedBox.expand(),
              ),
            )
          : const SizedBox.expand(),
    );
  }
}

class _ParticlePainter extends CustomPainter {
  const _ParticlePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color.withValues(alpha: .10);
    for (var index = 0; index < 9; index++) {
      final phase = progress * math.pi * 2 + index * 1.37;
      final x = size.width * (.12 + (index % 3) * .34) +
          math.sin(phase) * size.width * .035;
      final y = size.height * (.10 + (index % 4) * .25) +
          math.cos(phase * .7) * size.height * .025;
      canvas.drawCircle(Offset(x, y), 5 + (index % 3) * 2, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
