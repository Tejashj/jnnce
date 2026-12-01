import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../theme/pharmalead_theme.dart';

class KolNetworkCanvas extends StatelessWidget {
  final List<Map<String, dynamic>> nodes;
  final List<Map<String, dynamic>> edges;
  final ValueChanged<Map<String, dynamic>>? onNodeTap;

  const KolNetworkCanvas({
    super.key,
    required this.nodes,
    required this.edges,
    this.onNodeTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 260,
      child: InteractiveViewer(
        minScale: 0.6,
        maxScale: 2.5,
        child: CustomPaint(
          size: const Size(double.infinity, 260),
          painter: _KolGraphPainter(nodes: nodes, edges: edges),
        ),
      ),
    );
  }
}

class _KolGraphPainter extends CustomPainter {
  final List<Map<String, dynamic>> nodes;
  final List<Map<String, dynamic>> edges;

  _KolGraphPainter({required this.nodes, required this.edges});

  @override
  void paint(Canvas canvas, Size size) {
    if (nodes.isEmpty) return;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) * 0.34;

    final positions = <String, Offset>{};
    for (int i = 0; i < nodes.length; i++) {
      final angle = (2 * math.pi * i) / nodes.length - math.pi / 2;
      final pos = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );
      final label = nodes[i]['label']?.toString() ?? nodes[i]['organization_name']?.toString() ?? 'Node $i';
      positions[label] = pos;
    }

    final edgePaint = Paint()
      ..color = PharmaLeadColors.clinicalTealBright.withValues(alpha: 0.45)
      ..strokeWidth = 1.8;

    for (final e in edges) {
      final p1 = positions[e['source']?.toString() ?? ''];
      final p2 = positions[e['target']?.toString() ?? ''];
      if (p1 != null && p2 != null) {
        canvas.drawLine(p1, p2, edgePaint);
      }
    }

    for (int i = 0; i < nodes.length; i++) {
      final n = nodes[i];
      final label = n['label']?.toString() ?? n['organization_name']?.toString() ?? 'Node $i';
      final pos = positions[label]!;
      final score = (n['score'] as num?)?.toDouble() ?? (n['gat_influence_score'] as num?)?.toDouble() ?? 60.0;
      final nodeRadius = 10.0 + (score / 100.0) * 10.0;

      final fill = Paint()
        ..color = score >= 75
            ? PharmaLeadColors.hotCritical
            : (score >= 55 ? PharmaLeadColors.warmWarning : PharmaLeadColors.clinicalTealBright);
      canvas.drawCircle(pos, nodeRadius, fill);

      final tp = TextPainter(
        text: TextSpan(
          text: label.length > 18 ? '${label.substring(0, 16)}…' : label,
          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(pos.dx - tp.width / 2, pos.dy + nodeRadius + 4));
    }
  }

  @override
  bool shouldRepaint(covariant _KolGraphPainter oldDelegate) => true;
}
