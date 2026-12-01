import 'package:flutter/material.dart';

import '../theme/pharmalead_theme.dart';

class MlChartsCanvas extends StatelessWidget {
  final double p10;
  final double p50;
  final double p90;
  final double uncertaintyPct;

  const MlChartsCanvas({
    super.key,
    required this.p10,
    required this.p50,
    required this.p90,
    required this.uncertaintyPct,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 140,
      width: double.infinity,
      child: CustomPaint(
        painter: _ConformalStockoutPainter(
          p10: p10,
          p50: p50,
          p90: p90,
          uncertaintyPct: uncertaintyPct,
        ),
      ),
    );
  }
}

class _ConformalStockoutPainter extends CustomPainter {
  final double p10;
  final double p50;
  final double p90;
  final double uncertaintyPct;

  _ConformalStockoutPainter({
    required this.p10,
    required this.p50,
    required this.p90,
    required this.uncertaintyPct,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final bgPaint = Paint()
      ..color = PharmaLeadColors.surface
      ..style = PaintingStyle.fill;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(10)),
      bgPaint,
    );

    final bandPaint = Paint()
      ..color = PharmaLeadColors.clinicalTealBright.withValues(alpha: 0.18)
      ..style = PaintingStyle.fill;

    final p50Path = Path()
      ..moveTo(16, 24)
      ..lineTo(size.width * 0.5, size.height * 0.52)
      ..lineTo(size.width - 16, size.height - 22);

    final bandPath = Path()
      ..moveTo(16, 18)
      ..lineTo(size.width - 16, size.height - 38)
      ..lineTo(size.width - 16, size.height - 8)
      ..lineTo(16, 32)
      ..close();

    canvas.drawPath(bandPath, bandPaint);
    canvas.drawPath(
      p50Path,
      Paint()
        ..color = PharmaLeadColors.clinicalTealBright
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke,
    );

    final label = TextPainter(
      text: TextSpan(
        text: 'Conformal GRU: P10=${p10.toStringAsFixed(0)}d · P50=${p50.toStringAsFixed(0)}d · P90=${p90.toStringAsFixed(0)}d  |  MC ±${uncertaintyPct.toStringAsFixed(1)}%',
        style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, const Offset(14, 10));
  }

  @override
  bool shouldRepaint(covariant _ConformalStockoutPainter oldDelegate) => true;
}
