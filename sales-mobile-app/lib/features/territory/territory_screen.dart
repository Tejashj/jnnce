import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/rep_auth_provider.dart';
import '../../models/lead_model.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import '../detailing/action_drawer_screen.dart';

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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(repAppProvider);
    final notifier = ref.read(repAppProvider.notifier);
    final leads = state.roleLeads;
    final nearbyStockouts = state.nearbyStockouts2km;

    return RefreshIndicator(
      color: PharmaLeadColors.clinicalTeal,
      onRefresh: notifier.refreshData,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 112,
                child: AnimatedStatTile(
                  label: 'Queue',
                  value: '${leads.length}',
                  icon: Icons.people_outline,
                  accentColor: PharmaLeadColors.clinicalTeal,
                ),
              ),
              SizedBox(
                width: 112,
                child: AnimatedStatTile(
                  label: '2km Alerts',
                  value: '${nearbyStockouts.length}',
                  icon: Icons.radar,
                  accentColor: nearbyStockouts.isNotEmpty
                      ? PharmaLeadColors.hotCritical
                      : PharmaLeadColors.compliantGreen,
                ),
              ),
              SizedBox(
                width: 112,
                child: AnimatedStatTile(
                  label: 'Offline Q',
                  value: '${state.pendingSyncCount}',
                  icon: Icons.cloud_sync_outlined,
                  accentColor: state.pendingSyncCount > 0
                      ? PharmaLeadColors.signalOrange
                      : PharmaLeadColors.clinicalTeal,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  icon: Icons.my_location,
                  title: 'My Territory & Check-In',
                  subtitle: state.repTerritory.isNotEmpty
                      ? 'Showing your assigned leads in ${state.repTerritory}.'
                      : 'Switch between doctor visits (Rx) and pharmacy visits (OTC).',
                  trailing: TextButton.icon(
                    onPressed: notifier.refreshGpsCoordinates,
                    icon: const Icon(Icons.refresh, size: 14),
                    label: Text(
                      '${state.currentLat.toStringAsFixed(2)}, ${state.currentLng.toStringAsFixed(2)}',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 11,
                        color: PharmaLeadColors.clinicalTealBright,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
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
          if (state.pendingSyncCount > 0 || !state.isOnline)
            GlassCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              borderColor: PharmaLeadColors.warmWarning.withValues(alpha: 0.6),
              child: Row(
                children: [
                  const StatusBadge(label: 'Offline Queued', icon: Icons.cloud_off),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${state.pendingSyncCount} action(s) queued in SQLite',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: PharmaLeadColors.warmWarning,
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
          if (nearbyStockouts.isNotEmpty)
            GlassCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              borderColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.65),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.radar, color: PharmaLeadColors.hotCritical, size: 22),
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
                            color: PharmaLeadColors.hotCritical,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${nearbyStockouts.first.pharmacyName} (${nearbyStockouts.first.skuCode}) — ${nearbyStockouts.first.shortageLevel} Shortage within 2 km.',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SectionHeader(
            icon: Icons.alt_route,
            title: '${state.activeRole.trackType} Priority Queue',
            subtitle: '${leads.length} active account(s) sorted by ML score',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 10),
          if (leads.isEmpty)
            GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
              child: const Center(
                child: Text(
                  'No leads assigned for this track yet. Pull down to sync.',
                  style: TextStyle(color: PharmaLeadColors.textSecondary),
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
              return GlassCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: EdgeInsets.zero,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ActionDrawerScreen(lead: lead)),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            StatusBadge(
                              label: '${lead.priority} · ${lead.mlScore.toStringAsFixed(0)}',
                            ),
                            const SizedBox(width: 8),
                            StatusBadge(label: lead.trackType),
                            const Spacer(),
                            Text(
                              _formatSlaCountdown(lead),
                              style: PharmaLeadTheme.numericStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: lead.slaBreached
                                    ? PharmaLeadColors.hotCritical
                                    : PharmaLeadColors.signalOrange,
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
                            color: PharmaLeadColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${lead.organizationName} · ${lead.specialty.replaceAll('_', ' ')}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: PharmaLeadColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(
                              Icons.near_me_outlined,
                              size: 14,
                              color: PharmaLeadColors.clinicalTeal,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${distKm.toStringAsFixed(1)} km away · ${lead.cityZone}',
                              style: PharmaLeadTheme.numericStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: PharmaLeadColors.textSecondary,
                              ),
                            ),
                            const Spacer(),
                            const Icon(Icons.chevron_right, color: PharmaLeadColors.coldMuted),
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
