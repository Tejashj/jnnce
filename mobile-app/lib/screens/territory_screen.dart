import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/lead_model.dart';
import '../providers/app_providers.dart';
import 'action_drawer_screen.dart';

class TerritoryScreen extends ConsumerWidget {
  const TerritoryScreen({super.key});

  String _formatSlaCountdown(LeadItem lead) {
    if (lead.slaBreached) return 'SLA BREACHED';
    if (lead.slaDeadlineAt == null) return '2h 00m SLA';
    final deadline = DateTime.tryParse(lead.slaDeadlineAt!);
    if (deadline == null) return '2h SLA';
    final diff = deadline.difference(DateTime.now().toUtc());
    if (diff.isNegative) return 'SLA BREACHED';
    final mins = diff.inMinutes;
    if (mins >= 60) {
      return '${mins ~/ 60}h ${mins % 60}m left';
    }
    return '${mins}m left';
  }

  Color _priorityColor(String priority) {
    switch (priority) {
      case 'Hot':
        return const Color(0xFFFB7185);
      case 'Warm':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF38BDF8);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fieldAppProvider);
    final notifier = ref.read(fieldAppProvider.notifier);
    final leads = state.roleLeads;
    final nearbyStockouts = state.nearbyStockouts2km;

    return RefreshIndicator(
      color: const Color(0xFF14B8A6),
      onRefresh: notifier.refreshData,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Role Switcher Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0D131E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1F2A3C)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ACTIVE FIELD PROFILE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<RepRoleProfile>(
                  segments: const [
                    ButtonSegment(
                      value: RepRoleProfile.mrRx,
                      label: Text('Clinical MR (Rx)'),
                      icon: Icon(Icons.medical_services_outlined, size: 18),
                    ),
                    ButtonSegment(
                      value: RepRoleProfile.tradeOtc,
                      label: Text('Trade Rep (OTC)'),
                      icon: Icon(Icons.storefront_outlined, size: 18),
                    ),
                  ],
                  selected: {state.activeRole},
                  onSelectionChanged: (sel) => notifier.switchRole(sel.first),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Offline Queue Banner (when pending items exist or offline)
          if (state.pendingSyncCount > 0 || !state.isOnline)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF141C2B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off, color: Color(0xFFF59E0B), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Offline Queue (${state.pendingSyncCount} pending)',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFF59E0B),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: state.isSyncing ? null : () => notifier.syncPendingQueue(),
                    child: Text(state.isSyncing ? 'Syncing...' : 'Sync Now'),
                  ),
                ],
              ),
            ),

          // 2 km Micro-Cluster Pharmacy Stockout Alert Banner
          if (nearbyStockouts.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF2B121B), Color(0xFF141C2B)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFB7185)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.radar, color: Color(0xFFFB7185), size: 24),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '2 KM MICRO-CLUSTER STOCKOUT ALERT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFFB7185),
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${nearbyStockouts.first.pharmacyName} (${nearbyStockouts.first.skuCode}) — ${nearbyStockouts.first.shortageLevel} Shortage within 2 km.',
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

          // Territory Leads Feed
          Text(
            '${state.activeRole.trackType} PRIORITY QUEUE (${leads.length})',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: Color(0xFF14B8A6),
            ),
          ),
          const SizedBox(height: 10),

          if (leads.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Text(
                  'No leads assigned for this track. Pull down to refresh.',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                ),
              ),
            )
          else
            ...leads.map((lead) {
              final distKm = haversineKm(
                state.currentLat,
                state.currentLng,
                lead.lat,
                lead.lng,
              );
              final pColor = _priorityColor(lead.priority);
              return Card(
                color: const Color(0xFF0D131E),
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: Color(0xFF1F2A3C)),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ActionDrawerScreen(lead: lead),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: pColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${lead.priority.toUpperCase()} · ${lead.mlScore.toStringAsFixed(0)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: pColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF141C2B),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                lead.trackType,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF14B8A6),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const Spacer(),
                            Text(
                              _formatSlaCountdown(lead),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: lead.slaBreached
                                    ? const Color(0xFFFB7185)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          lead.fullName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${lead.organizationName} · ${lead.specialty.replaceAll('_', ' ')}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(
                              Icons.near_me_outlined,
                              size: 14,
                              color: Color(0xFF14B8A6),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${distKm.toStringAsFixed(1)} km away · ${lead.cityZone}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                            const Spacer(),
                            const Icon(
                              Icons.chevron_right,
                              color: Color(0xFF64748B),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
