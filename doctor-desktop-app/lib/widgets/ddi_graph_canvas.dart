import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/pharmalead_theme.dart';

class DdiGraphCanvas extends StatelessWidget {
  final List<String> medicines;
  final List<Map<String, dynamic>> alerts;

  const DdiGraphCanvas({
    super.key,
    required this.medicines,
    required this.alerts,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 180,
      width: double.infinity,
      child: CustomPaint(
        painter: _DdiGraphPainter(medicines: medicines, alerts: alerts),
      ),
    );
  }
}

class _DdiGraphPainter extends CustomPainter {
  final List<String> medicines;
  final List<Map<String, dynamic>> alerts;

  _DdiGraphPainter({required this.medicines, required this.alerts});

  @override
  void paint(Canvas canvas, Size size) {
    if (medicines.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.34;
    final positions = <String, Offset>{};

    for (int i = 0; i < medicines.length; i++) {
      final angle = (2 * math.pi * i) / medicines.length - math.pi / 2;
      positions[medicines[i]] = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
    }

    for (final a in alerts) {
      final sev = a['severity']?.toString() ?? 'Moderate';
      final color = sev == 'Major' ? PharmaLeadColors.hotCritical : PharmaLeadColors.warmWarning;
      if (medicines.length >= 2) {
        final p1 = positions[medicines.first]!;
        final p2 = positions[medicines.last]!;
        canvas.drawLine(p1, p2, Paint()..color = color..strokeWidth = 2.4);
      }
    }

    for (final m in medicines) {
      final pos = positions[m]!;
      canvas.drawCircle(pos, 14, Paint()..color = PharmaLeadColors.clinicalTealBright);
      final tp = TextPainter(
        text: TextSpan(text: m, style: const TextStyle(color: Colors.white, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy + 18));
    }
  }

  @override
  bool shouldRepaint(covariant _DdiGraphPainter oldDelegate) => true;
}
