import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/pharmalead_theme.dart';

class TerritoryRadarCanvas extends StatelessWidget {
  final List<Map<String, dynamic>> leads;

  const TerritoryRadarCanvas({super.key, required this.leads});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 180,
      width: double.infinity,
      child: CustomPaint(
        painter: _TerritoryRadarPainter(leads: leads),
      ),
    );
  }
}

class _TerritoryRadarPainter extends CustomPainter {
  final List<Map<String, dynamic>> leads;

  _TerritoryRadarPainter({required this.leads});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxR = math.min(size.width, size.height) * 0.42;
    final ringPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final frac in [0.33, 0.66, 1.0]) {
      canvas.drawCircle(center, maxR * frac, ringPaint);
    }

    for (int i = 0; i < leads.length && i < 12; i++) {
      final l = leads[i];
      final prio = l['priority']?.toString() ?? 'Warm';
      final r = prio == 'Hot' ? maxR * 0.28 : (prio == 'Warm' ? maxR * 0.60 : maxR * 0.90);
      final angle = (2 * math.pi * i) / math.max(1, math.min(leads.length, 12));
      final pos = Offset(center.dx + r * math.cos(angle), center.dy + r * math.sin(angle));
      final color = prio == 'Hot'
          ? PharmaLeadColors.hotCritical
          : (prio == 'Warm' ? PharmaLeadColors.warmWarning : PharmaLeadColors.clinicalTealBright);
      canvas.drawCircle(pos, 6, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _TerritoryRadarPainter oldDelegate) => true;
}
