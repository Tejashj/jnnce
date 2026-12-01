import 'package:flutter/material.dart';

import '../theme/pharmalead_theme.dart';

class JudgeWalkthroughDock extends StatefulWidget {
  final ValueChanged<int> onNavigateTab;

  const JudgeWalkthroughDock({super.key, required this.onNavigateTab});

  @override
  State<JudgeWalkthroughDock> createState() => _JudgeWalkthroughDockState();
}

class _JudgeWalkthroughDockState extends State<JudgeWalkthroughDock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return FloatingActionButton.extended(
        onPressed: () => setState(() => _expanded = true),
        backgroundColor: PharmaLeadColors.clinicalTeal,
        icon: const Icon(Icons.auto_awesome, color: Colors.white, size: 18),
        label: const Text('Judge Demo Tour', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      );
    }

    return Container(
      width: 300,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PharmaLeadColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PharmaLeadColors.clinicalTealBright.withValues(alpha: 0.6)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 16, color: PharmaLeadColors.clinicalTealBright),
              const SizedBox(width: 6),
              const Expanded(
                child: Text('Judge Demo Tour', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              ),
              IconButton(
                icon: const Icon(Icons.close, size: 16),
                onPressed: () => setState(() => _expanded = false),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          const Divider(height: 12),
          _tourTile('1. Sudden 2-Rep Leave Failover', Icons.groups_outlined, () => widget.onNavigateTab(6)),
          _tourTile('2. Autonomous Stockout-to-Pitch', Icons.psychology_outlined, () => widget.onNavigateTab(9)),
          _tourTile('3. 5-Layer Medicine & UCMPMD', Icons.playlist_add_check, () => widget.onNavigateTab(4)),
          _tourTile('4. DMRA / UCPMP Red-Team', Icons.verified_user_outlined, () => widget.onNavigateTab(7)),
        ],
      ),
    );
  }

  Widget _tourTile(String title, IconData icon, VoidCallback onTap) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 16, color: PharmaLeadColors.clinicalTealBright),
      title: Text(title, style: const TextStyle(fontSize: 12)),
      onTap: () {
        onTap();
        setState(() => _expanded = false);
      },
    );
  }
}
