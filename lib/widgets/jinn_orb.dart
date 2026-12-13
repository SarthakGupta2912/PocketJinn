// What is this file for?
// A small animated orb that shows what Jinn is doing. It is drawn with
// CustomPaint, so it needs no extra package and works in light and dark mode.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';

/// The moods the orb can show.
enum JinnOrbState {
  idle,
  listening,
  thinking,
  speaking,
  happy,
  confused,
  error,
}

/// A round, responsive, animated status orb.
class JinnOrb extends StatefulWidget {
  const JinnOrb({
    super.key,
    required this.state,
    this.level = 0,
    this.size = 160,
  });

  /// What Jinn is doing right now.
  final JinnOrbState state;

  /// Speaking volume from 0 to 1; only used in the speaking state.
  final double level;

  /// Preferred diameter. The orb shrinks on narrow screens.
  final double size;

  @override
  State<JinnOrb> createState() => _JinnOrbState();
}

class _JinnOrbState extends State<JinnOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _durationFor(widget.state),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant JinnOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      _controller.duration = _durationFor(widget.state);
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Each state has its own rhythm, from slow idle breathing to an error shake.
  Duration _durationFor(JinnOrbState state) => switch (state) {
    JinnOrbState.idle => const Duration(seconds: 3),
    JinnOrbState.listening => const Duration(milliseconds: 1400),
    JinnOrbState.thinking => const Duration(milliseconds: 2200),
    JinnOrbState.speaking => const Duration(milliseconds: 1200),
    JinnOrbState.happy => const Duration(milliseconds: 900),
    JinnOrbState.confused => const Duration(milliseconds: 1500),
    JinnOrbState.error => const Duration(milliseconds: 700),
  };

  /// Distinct colors, with brighter versions for dark backgrounds.
  Color _colorFor(JinnOrbState state, ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return switch (state) {
      JinnOrbState.idle => scheme.primary,
      JinnOrbState.listening =>
        dark ? AppColors.successGreenDark : AppColors.successGreen,
      JinnOrbState.thinking =>
        dark ? AppColors.warningAmberDark : AppColors.warningAmber,
      JinnOrbState.speaking => scheme.primary,
      JinnOrbState.happy =>
        dark ? AppColors.successGreenDark : AppColors.successGreen,
      JinnOrbState.confused =>
        dark ? AppColors.warningAmberDark : AppColors.warningAmber,
      JinnOrbState.error =>
        dark ? AppColors.dangerRedDark : AppColors.dangerRed,
    };
  }

  @override
  Widget build(BuildContext context) {
    final Color color = _colorFor(widget.state, Theme.of(context).colorScheme);
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double diameter =
            constraints.maxWidth > 0 && constraints.maxWidth < widget.size
            ? constraints.maxWidth
            : widget.size;
        return AnimatedContainer(
          width: diameter,
          height: diameter,
          duration: const Duration(milliseconds: 300),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: AppOpacity.softFill),
          ),
          child: AnimatedBuilder(
            animation: _controller,
            builder: (BuildContext context, Widget? child) {
              return CustomPaint(
                painter: JinnOrbPainter(
                  progress: _controller.value,
                  state: widget.state,
                  level: widget.level,
                  color: color,
                ),
                child: child,
              );
            },
          ),
        );
      },
    );
  }
}

/// Draws the orb body, glow and a few small motion marks.
class JinnOrbPainter extends CustomPainter {
  const JinnOrbPainter({
    required this.progress,
    required this.state,
    required this.level,
    required this.color,
  });

  /// Current position in the animation, from 0 to 1.
  final double progress;

  /// Mood being drawn.
  final JinnOrbState state;

  /// Speaking level, from 0 to 1.
  final double level;

  /// Main color for this mood.
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = size.center(Offset.zero);
    final double baseRadius = size.width * 0.34;
    final double angle = progress * math.pi * 2;

    final double safeLevel = level.clamp(0.0, 1.0).toDouble();

    // A switch expression keeps each mood's motion in one obvious place.
    final ({double radius, Offset offset}) motion = switch (state) {
      JinnOrbState.idle => (
        radius: baseRadius * (1 + 0.04 * math.sin(angle)),
        offset: Offset.zero,
      ),
      JinnOrbState.listening => (
        // The level is the user's voice while listening, so the orb swells
        // as they speak and settles as the ending pause builds.
        radius:
            baseRadius * (1 + 0.09 * math.sin(angle * 2) + 0.12 * safeLevel),
        offset: Offset.zero,
      ),
      JinnOrbState.thinking => (
        radius: baseRadius * (0.97 + 0.03 * math.sin(angle)),
        offset: Offset.zero,
      ),
      JinnOrbState.speaking => (
        radius: baseRadius * (1 + 0.22 * safeLevel + 0.02 * math.sin(angle)),
        offset: Offset.zero,
      ),
      JinnOrbState.happy => (
        radius: baseRadius * (1 + 0.06 * math.sin(angle).abs()),
        offset: Offset(0, -baseRadius * 0.12 * math.sin(angle).abs()),
      ),
      JinnOrbState.confused => (
        radius: baseRadius * (0.98 + 0.02 * math.cos(angle * 2)),
        offset: Offset(baseRadius * 0.06 * math.sin(angle * 3), 0),
      ),
      JinnOrbState.error => (
        radius: baseRadius * (0.97 + 0.02 * math.sin(angle * 3)),
        offset: Offset(baseRadius * 0.05 * math.sin(angle * 4), 0),
      ),
    };

    final double radius = motion.radius;
    final Offset drawnCenter = center + motion.offset;

    // Soft outer glow.
    final Paint glow = Paint()
      ..color = color.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(drawnCenter, radius * 1.28, glow);

    // Main body with a simple light-to-dark radial fill.
    final Rect circle = Rect.fromCircle(center: drawnCenter, radius: radius);
    final Gradient gradient = RadialGradient(
      colors: <Color>[
        color.withValues(alpha: 0.98),
        color.withValues(alpha: 0.70),
        color.withValues(alpha: 0.28),
      ],
      stops: const <double>[0, 0.55, 1],
    );
    final Paint body = Paint()..shader = gradient.createShader(circle);
    canvas.drawCircle(drawnCenter, radius, body);

    // Thin rim and a small white shine so it reads as a sphere.
    final Paint rim = Paint()
      ..color = color.withValues(alpha: AppOpacity.softBorder + 0.45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.018;
    canvas.drawCircle(drawnCenter, radius, rim);

    final Paint shine = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      drawnCenter + Offset(-radius * 0.32, -radius * 0.34),
      radius * 0.11,
      shine,
    );

    // Listening and thinking get three orbiting dots.
    if (state == JinnOrbState.listening || state == JinnOrbState.thinking) {
      final double spin = state == JinnOrbState.thinking ? angle : -angle;
      for (var i = 0; i < 3; i++) {
        final double dotAngle = spin + (i * math.pi * 2 / 3);
        final Offset dot =
            drawnCenter +
            Offset(
              math.cos(dotAngle) * radius * 1.16,
              math.sin(dotAngle) * radius * 1.16,
            );
        canvas.drawCircle(dot, size.width * 0.028, rim);
      }
    }

    // Happy gets two tiny eye dots, error gets a small warning bar.
    if (state == JinnOrbState.happy) {
      final Paint eye = Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.fill;
      canvas.drawCircle(
        drawnCenter + Offset(-radius * 0.28, -radius * 0.05),
        radius * 0.07,
        eye,
      );
      canvas.drawCircle(
        drawnCenter + Offset(radius * 0.28, -radius * 0.05),
        radius * 0.07,
        eye,
      );
    }
    if (state == JinnOrbState.error) {
      final Paint bar = Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = size.width * 0.035
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        drawnCenter + Offset(0, -radius * 0.42),
        drawnCenter + Offset(0, radius * 0.12),
        bar,
      );
      canvas.drawCircle(
        drawnCenter + Offset(0, radius * 0.32),
        size.width * 0.022,
        bar..style = PaintingStyle.fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant JinnOrbPainter oldPainter) {
    return oldPainter.progress != progress ||
        oldPainter.state != state ||
        oldPainter.level != level ||
        oldPainter.color != color;
  }
}
