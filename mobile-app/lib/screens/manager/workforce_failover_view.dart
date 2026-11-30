import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

class WorkforceFailoverView extends ConsumerStatefulWidget {
  const WorkforceFailoverView({super.key});

  @override
  ConsumerState<WorkforceFailoverView> createState() => _WorkforceFailoverViewState();
}

class _WorkforceFailoverViewState extends ConsumerState<WorkforceFailoverView> {
  String? _failoverBanner;

  Future<void> _toggleRep(Map<String, dynamic> rep, bool newAvailable) async {
    try {
      final res = await ref
          .read(apiClientProvider)
          .toggleRepAvailability(rep['id'].toString(), newAvailable);
      await ref.read(fieldAppProvider.notifier).refreshData();
      setState(() {
        _failoverBanner = newAvailable
            ? '${rep['name']} marked Available.'
            : '${rep['name']} set On Leave — ${res['failover_reassigned_count'] ?? 0} lead(s) cascaded to backup reps.';
      });
    } catch (e) {
      setState(() => _failoverBanner = 'Failover toggle failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final reps = ref.watch(fieldAppProvider).reps;
    final rxReps = reps.where((r) => r['role_type'] == 'MR_Rx').toList();
    final otcReps = reps.where((r) => r['role_type'] == 'Trade_OTC').toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_failoverBanner != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF141C2B),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF14B8A6)),
            ),
            child: Text(_failoverBanner!, style: const TextStyle(color: Color(0xFF5EEAD4))),
          ),
        _buildGroup('CLINICAL MEDICAL REPRESENTATIVES (MR_RX)', rxReps),
        const SizedBox(height: 20),
        _buildGroup('OTC RETAIL TRADE EXECUTIVES (TRADE_OTC)', otcReps),
      ],
    );
  }

  Widget _buildGroup(String title, List<Map<String, dynamic>> group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$title (${group.length})',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            color: Color(0xFF14B8A6),
          ),
        ),
        const SizedBox(height: 10),
        if (group.isEmpty)
          const Text('No reps loaded.', style: TextStyle(color: Color(0xFF94A3B8)))
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: group.map((rep) {
              final active = (rep['active_lead_count'] as num?)?.toInt() ?? 0;
              final maxCap = (rep['max_capacity'] as num?)?.toInt() ?? 50;
              final winRate = ((rep['historical_win_rate'] as num?)?.toDouble() ?? 0.3) * 100;
              final isAvail = rep['is_available'] == true;

              return Container(
                width: 280,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D131E),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF1F2A3C)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rep['name']?.toString() ?? '',
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                rep['territory_zone']?.toString() ?? '',
                                style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: isAvail,
                          activeThumbColor: const Color(0xFF14B8A6),
                          onChanged: (val) => _toggleRep(rep, val),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Capacity: $active / $maxCap · Win Rate: ${winRate.toStringAsFixed(0)}%',
                      style: const TextStyle(fontSize: 12, color: Color(0xFFCBD5E1)),
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: (active / (maxCap > 0 ? maxCap : 1)).clamp(0.0, 1.0),
                      backgroundColor: const Color(0xFF141C2B),
                      color: isAvail ? const Color(0xFF14B8A6) : const Color(0xFFFB7185),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
      ],
    );
  }
}
