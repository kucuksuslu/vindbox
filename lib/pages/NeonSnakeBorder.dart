// NeonSnakeBorder - Animated snake neon border (white highlight removed)
// Save as: lib/widgets/neon_snake_border.dart

import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class NeonSnakeBorder extends StatefulWidget {
  final List<Color> colors;
  final double strokeWidth;
  final double cornerRadius;
  final double headFraction; // fraction of total path length occupied by head
  final double segmentFraction; // fraction for repeated segments
  final double headThickness;
  final Duration duration;
  final Widget child;

  const NeonSnakeBorder({
    Key? key,
    required this.colors,
    this.strokeWidth = 3.0,
    this.cornerRadius = 24.0,
    this.headFraction = 0.12,
    this.segmentFraction = 0.05,
    this.headThickness = 6.0,
    this.duration = const Duration(seconds: 3),
    required this.child,
  })  : assert(colors.length >= 2),
        assert(headFraction > 0 && headFraction < 0.5),
        assert(segmentFraction > 0 && segmentFraction < 0.5),
        super(key: key);

  @override
  State<NeonSnakeBorder> createState() => _NeonSnakeBorderState();
}

class _NeonSnakeBorderState extends State<NeonSnakeBorder> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)..repeat();
  }

  @override
  void didUpdateWidget(covariant NeonSnakeBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
      _controller
        ..reset()
        ..repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  EdgeInsets _paddingForGlow() {
    final pad = math.max(widget.strokeWidth, widget.headThickness) * 0.7;
    return EdgeInsets.all(pad);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _paddingForGlow(),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            // draw on top of the child so the glow isn't hidden
            foregroundPainter: _NeonSnakePainter(
              progress: _controller.value,
              colors: widget.colors,
              strokeWidth: widget.strokeWidth,
              cornerRadius: widget.cornerRadius,
              headFraction: widget.headFraction,
              segmentFraction: widget.segmentFraction,
              headThickness: widget.headThickness,
            ),
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _NeonSnakePainter extends CustomPainter {
  final double progress; // 0..1
  final List<Color> colors;
  final double strokeWidth;
  final double cornerRadius;
  final double headFraction;
  final double segmentFraction;
  final double headThickness;

  _NeonSnakePainter({
    required this.progress,
    required this.colors,
    required this.strokeWidth,
    required this.cornerRadius,
    required this.headFraction,
    required this.segmentFraction,
    required this.headThickness,
  });

  Color _lerp(Color a, Color b, double t) => Color.lerp(a, b, t.clamp(0.0, 1.0)) ?? a;

  double _progressForLength(double length) {
    return ((progress % 1.0) * length) % length;
  }

  // draw wrapped segment helper
  void _drawSegmentWithOffset(ui.PathMetric metric, Canvas canvas, double start, double end, double offset, Paint paint) {
    final len = metric.length;
    double s = (start + offset) % len;
    if (s < 0) s += len;
    double e = (end + offset) % len;
    if (e < 0) e += len;

    if (e >= s) {
      final p = metric.extractPath(s, e);
      canvas.drawPath(p, paint);
    } else {
      final p1 = metric.extractPath(s, len);
      final p2 = metric.extractPath(0, e);
      canvas.drawPath(p1, paint);
      canvas.drawPath(p2, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final inset = math.max(headThickness, strokeWidth) / 2 + 1.0;
    final rect = Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2);
    if (rect.width <= 0 || rect.height <= 0) return;

    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(cornerRadius));
    final path = Path()..addRRect(rrect);

    final List<ui.PathMetric> metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final ui.PathMetric metric = metrics.first;
    final length = metric.length;
    if (length <= 0) return;

    final offset = _progressForLength(length);

    // base glow layers
    for (int i = 0; i < 3; i++) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth + (3 - i) * 1.4
        ..color = _lerp(colors[0], colors[1], i / 3).withOpacity(0.08 + i * 0.06)
        ..strokeCap = StrokeCap.round;
      if (i == 0) paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
      canvas.drawPath(path, paint);
    }

    // moving segments
    final segLen = (segmentFraction * length).clamp(1.0, length * 0.5);
    final gap = segLen * 0.6;
    double rawStart = 0.0;
    int idx = 0;
    while (rawStart < length + segLen) {
      final rawEnd = rawStart + segLen;
      final t = ((rawStart / length) % 1.0 + 1.0) % 1.0;
      final color = _lerp(colors[0], colors[1], (0.15 + 0.85 * t) % 1.0).withOpacity(0.9);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth * (0.75 + 0.25 * (idx % 2))
        ..strokeCap = StrokeCap.round
        ..color = color;
      if (idx % 3 == 0) paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

      _drawSegmentWithOffset(metric, canvas, rawStart, rawEnd, offset, paint);

      rawStart += segLen + gap;
      idx++;
    }

    // head (bright segment)
    final headLen = (headFraction * length).clamp(6.0, length * 0.5);
    final headStart = (offset - headLen * 0.5) % length;
    double hs = headStart;
    double he = headStart + headLen;
    if (hs < 0) hs += length;


    if (he <= length) {
      final headPath = metric.extractPath(hs, he);
      
     
    } else {
      final headPath1 = metric.extractPath(hs, length);
      final headPath2 = metric.extractPath(0, he - length);
   

    }

    // NOTE: white highlight dot + halo removed as requested.
  }

  @override
  bool shouldRepaint(covariant _NeonSnakePainter old) {
    return old.progress != progress ||
        old.colors != colors ||
        old.strokeWidth != strokeWidth ||
        old.cornerRadius != cornerRadius ||
        old.headFraction != headFraction ||
        old.segmentFraction != segmentFraction ||
        old.headThickness != headThickness;
  }
}