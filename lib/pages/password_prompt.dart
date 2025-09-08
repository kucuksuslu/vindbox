// Updated: head now follows the rounded-rect perimeter (bends at corners)
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';

class PasswordPrompt extends StatefulWidget {
  final bool isSetting;
  final void Function(String password) onSubmit;
  final VoidCallback onCancel;

  const PasswordPrompt({
    super.key,
    required this.isSetting,
    required this.onSubmit,
    required this.onCancel,
  });

  @override
  State<PasswordPrompt> createState() => _PasswordPromptState();
}

class _PasswordPromptState extends State<PasswordPrompt> with SingleTickerProviderStateMixin {
  final TextEditingController _controller = TextEditingController();
  String? _error;
  bool _obscure = true;

  // Animation controller for the neon "snake"
  late final AnimationController _anim;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    );

    // Start the animation after the first frame completes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _anim.repeat();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _submit() {
    final pass = _controller.text.trim();
    if (pass.length < 4) {
      setState(() => _error = "En az 4 karakter girin.");
      return;
    }
    widget.onSubmit(pass);
  }

  @override
  Widget build(BuildContext context) {
    const double dialogWidth = 340;

    // Wrap the whole Card with the neon painter so the "snake" travels the entire Card perimeter.
    return Center(
      child: SizedBox(
        width: dialogWidth,
        child: RotatingNeonBorder(
          animation: _anim,
          colors: const [Color(0xFF34E89E), Color(0xFF00C29A)],
          strokeWidth: 5.5,
          cornerRadius: 18.0,
          // Kısa çizgi istersen bunları küçült:
          segmentFraction: 0.06, // tail uzunluğu (perimetre oranı)
          headFraction: 0.16, // head uzunluğu (perimetre oranı) -> küçültüp deneyin
          headThickness: 6.0,
          child: Card(
            color: Colors.white.withOpacity(0.88),
            elevation: 20,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.isSetting ? "Parola Belirle" : "Parola Gir",
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  // INPUT: arka plan gri ve yazı siyah olacak şekilde düzenlendi
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: Colors.grey.shade200, // arka plan gri
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.06),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                          spreadRadius: 0.5,
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: TextField(
                      controller: _controller,
                      obscureText: _obscure,
                      cursorColor: Colors.black,
                      style: const TextStyle(color: Colors.black), // parola yazısı siyah
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        labelText: "Parola",
                        labelStyle: TextStyle(color: Colors.black.withOpacity(0.6)), // label siyah ton
                        errorText: _error,
                        suffixIcon: IconButton(
                          icon: Icon(
                            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                            color: Colors.black54, // ikon koyu
                          ),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      onChanged: (_) {
                        if (_error != null) setState(() => _error = null);
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: widget.onCancel,
                        child: Text(
                          "İptal",
                          style: TextStyle(color: Colors.black.withOpacity(0.8)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black87,
                          elevation: 6,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                        ),
                        onPressed: _submit,
                        child: Text(widget.isSetting ? "Kaydet" : "Giriş Yap"),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Widget that paints a rotating neon "snake" following the full child's rounded-rect perimeter.
/// Use foregroundPainter so neon is painted on top of the Card (daha "kenara yapışık" görünür).
class RotatingNeonBorder extends StatelessWidget {
  final Widget child;
  final Animation<double> animation;
  final List<Color> colors;
  final double strokeWidth;
  final double cornerRadius;
  final double segmentFraction; // bright tail length as fraction of perimeter
  final double headFraction; // elongated head length as fraction of perimeter (preferred)
  final double headLength; // fallback absolute px length if headFraction == 0
  final double headThickness;

  const RotatingNeonBorder({
    super.key,
    required this.child,
    required this.animation,
    required this.colors,
    this.strokeWidth = 5.0,
    this.cornerRadius = 12.0,
    this.segmentFraction = 0.06,
    this.headFraction = 0.0,
    this.headLength = 60.0,
    this.headThickness = 6.0,
  });

  @override
  Widget build(BuildContext context) {
    // Use foregroundPainter so the neon is drawn on top of the card (not hidden behind it).
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        return CustomPaint(
          // <-- foregroundPainter paints above the child
          foregroundPainter: _CardNeonPainter(
            progress: animation.value,
            colors: colors,
            strokeWidth: strokeWidth,
            cornerRadius: cornerRadius,
            segmentFraction: segmentFraction.clamp(0.01, 0.4),
            headFraction: headFraction.clamp(0.0, 0.5),
            headLength: headLength,
            headThickness: headThickness,
          ),
          child: child,
        );
      },
    );
  }
}

class _CardNeonPainter extends CustomPainter {
  final double progress; // 0..1
  final List<Color> colors;
  final double strokeWidth;
  final double cornerRadius;
  final double segmentFraction;
  final double headFraction;
  final double headLength;
  final double headThickness;

  _CardNeonPainter({
    required this.progress,
    required this.colors,
    this.strokeWidth = 5.0,
    this.cornerRadius = 12.0,
    this.segmentFraction = 0.06,
    this.headFraction = 0.0,
    this.headLength = 60.0,
    this.headThickness = 6.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // IMPORTANT: use a minimal inset so stroke sits at the very edge.
    // Use inset = strokeWidth/2 so the stroke center lies on the original card boundary.
    final double inset = strokeWidth / 2;
    final Rect rect = Rect.fromLTWH(inset, inset, size.width - inset * 2, size.height - inset * 2);
    final RRect rrect = RRect.fromRectAndRadius(rect, Radius.circular(cornerRadius));

    // subtle base ring (optional)
    final SweepGradient baseSweep = SweepGradient(
      startAngle: 0.0,
      endAngle: math.pi * 2,
      colors: [colors[0].withOpacity(0.14), colors[1].withOpacity(0.12), Colors.transparent],
      stops: const [0.0, 0.6, 1.0],
    );
    final Paint basePaint = Paint()
      ..shader = baseSweep.createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8)
      ..color = Colors.white.withOpacity(0.02);
    canvas.drawRRect(rrect, basePaint);

    // perimeter path and metrics
    final Path perimeter = Path()..addRRect(rrect);
    final ui.PathMetric metric = perimeter.computeMetrics().first;
    final double totalLen = metric.length;

    // segment (bright tail) in path units
    final double segLen = (segmentFraction.clamp(0.01, 0.5)) * totalLen;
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

    // draw tail and core
    final Paint tailPaint = Paint()
      ..color = colors[1].withOpacity(0.9)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth * 1.6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20);
    final Paint brightPaint = Paint()
      ..color = colors[0]
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = strokeWidth
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);

    canvas.drawPath(brightSegment, tailPaint);
    canvas.drawPath(brightSegment, brightPaint);

    // compute head length (prefer fraction of perimeter)
    final double effectiveHeadLen = (headFraction > 0) ? (headFraction * totalLen) : headLength;
    // clamp so head isn't larger than the path
    final double headLenClamped = effectiveHeadLen.clamp(0.0, totalLen * 0.95);

    // Instead of drawing a straight line using tangent, draw the head as a path segment
    // centered at centerPos and spanning headLenClamped along the perimeter.
    final double headStart = centerPos - headLenClamped * 0.5;
    final double headEnd = centerPos + headLenClamped * 0.5;
    final Path headPath = extractSegment(metric, headStart, headEnd);

    // head glow as path
    final Paint headGlow = Paint()
      ..color = colors[0].withOpacity(0.95)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = headThickness
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24);
    canvas.drawPath(headPath, headGlow);

    // head core (thin bright line) on top
    final Paint headCore = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1.0, headThickness * 0.45);
    canvas.drawPath(headPath, headCore);
  }

  @override
  bool shouldRepaint(covariant _CardNeonPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.cornerRadius != cornerRadius ||
        oldDelegate.segmentFraction != segmentFraction ||
        oldDelegate.headFraction != headFraction ||
        oldDelegate.headLength != headLength ||
        oldDelegate.headThickness != headThickness ||
        oldDelegate.colors != colors;
  }
}