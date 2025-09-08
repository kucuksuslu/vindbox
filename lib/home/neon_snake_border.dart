import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

/// A small, self-contained widget that paints an animated "neon snake"
/// that travels the rounded-rect perimeter of its child.
///
/// Usage:
/// NeonSnakeBorder(
///   // colors optional — defaults are now more strongly blue
///   child: ElevatedButton(...),
/// )
class NeonSnakeBorder extends StatefulWidget {
  final Widget child;
  final List<Color> colors;
  final double strokeWidth;
  final double cornerRadius;
  final double headFraction; // fraction of perimeter used for head
  final double segmentFraction; // fraction used for bright tail (smaller)
  final double headThickness;
  final Duration duration;

  const NeonSnakeBorder({
    Key? key,
    required this.child,
    // Updated default colors to deeper / more saturated blue tones
    this.colors = const [Color(0xFF0EA5FF), Color(0xFF003F8A)],
    this.strokeWidth = 4.0,
    this.cornerRadius = 20.0,
    this.headFraction = 0.12,
    this.segmentFraction = 0.06,
    this.headThickness = 6.0,
    this.duration = const Duration(seconds: 3),
  }) : super(key: key);

  @override
  State<NeonSnakeBorder> createState() => _NeonSnakeBorderState();
}

class _NeonSnakeBorderState extends State<NeonSnakeBorder> with SingleTickerProviderStateMixin {
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: widget.duration)..repeat();
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      builder: (context, _) {
        return CustomPaint(
          foregroundPainter: _NeonSnakePainter(
            progress: _anim.value,
            colors: widget.colors,
            strokeWidth: widget.strokeWidth,
            cornerRadius: widget.cornerRadius,
            headFraction: widget.headFraction,
            segmentFraction: widget.segmentFraction,
            headThickness: widget.headThickness,
          ),
          child: widget.child,
        );
      },
    );
  }
}

class _NeonSnakePainter extends CustomPainter {
  final double progress; // 0..1
  final List<Color> colors;
  final double strokeWidth;
  final double cornerRadius;
  final double segmentFraction;
  final double headFraction;
  final double headThickness;

  _NeonSnakePainter({
    required this.progress,
    required this.colors,
    this.strokeWidth = 4.0,
    this.cornerRadius = 20.0,
    this.segmentFraction = 0.06,
    this.headFraction = 0.12,
    this.headThickness = 6.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // keep the stroke centered on the child's edge
    final double inset = strokeWidth / 2;
    final Rect rect = Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2);
    final RRect rrect = RRect.fromRectAndRadius(rect, Radius.circular(cornerRadius));

    // Use a clearly blue subtle base stroke color (blend of the provided blues)
    final Color baseColor = Color.lerp(colors[0], colors[1], 0.25)!.withOpacity(0.18);
    final Paint base = Paint()
      ..color = baseColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawRRect(rrect, base);

    final Path perimeter = Path()..addRRect(rrect);
    final ui.PathMetric metric = perimeter.computeMetrics().first;
    final double totalLen = metric.length;

    // bright tail (short)
    final double segLen = (segmentFraction.clamp(0.01, 0.4)) * totalLen;
    final double centerPos = (progress * totalLen) % totalLen;
    final double segStart = centerPos - segLen * 0.5;
    final double segEnd = centerPos + segLen * 0.5;

    Path extractSegment(ui.PathMetric m, double start, double end) {
      final Path p = Path();
      double s = start;
      double e = end;
      if (s < 0) s += totalLen;
      if (e < 0) e += totalLen;
      if (s >= totalLen) s -= totalLen;
      if (e >= totalLen) e -= totalLen;
      if (s <= e) {
        p.addPath(m.extractPath(s, e), Offset.zero);
      } else {
        p.addPath(m.extractPath(s, totalLen), Offset.zero);
        p.addPath(m.extractPath(0, e), Offset.zero);
      }
      return p;
    }

    final Path brightSegment = extractSegment(metric, segStart, segEnd);

    // soft tail glow (use deeper blue)
    final Paint tailPaint = Paint()
      ..color = colors.last.withOpacity(0.95)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth * 1.8
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18);

    // bright core (lighter blue)
    final Paint brightPaint = Paint()
      ..color = colors[0]
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);

    canvas.drawPath(brightSegment, tailPaint);
    canvas.drawPath(brightSegment, brightPaint);

    // head (as path segment so it bends at corners)
    final double effectiveHeadLen = (headFraction.clamp(0.01, 0.5)) * totalLen;
    final double headStart = centerPos - effectiveHeadLen * 0.5;
    final double headEnd = centerPos + effectiveHeadLen * 0.5;
    final Path headPath = extractSegment(metric, headStart, headEnd);

    // head glow with a blue gradient shader
    final Paint headGlow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = headThickness
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 22)
      ..shader = LinearGradient(
        colors: [
          colors[0].withOpacity(0.98),
          Color.lerp(colors[0], colors[1], 0.5)!.withOpacity(0.95),
          colors[1].withOpacity(0.9),
        ],
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
      ).createShader(rect);

    // head core (white center)
    final Paint headCore = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.0, headThickness * 0.45);

    canvas.drawPath(headPath, headGlow);
    canvas.drawPath(headPath, headCore);
  }

  @override
  bool shouldRepaint(covariant _NeonSnakePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.cornerRadius != cornerRadius ||
        oldDelegate.segmentFraction != segmentFraction ||
        oldDelegate.headFraction != headFraction ||
        oldDelegate.headThickness != headThickness ||
        oldDelegate.colors != colors;
  }
}