import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/rep_auth_provider.dart';
import '../../models/lead_model.dart';
import '../../services/offline_db.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class SyncQuotasScreen extends ConsumerStatefulWidget {
  const SyncQuotasScreen({super.key});

  @override
  ConsumerState<SyncQuotasScreen> createState() => _SyncQuotasScreenState();
}

class _SyncQuotasScreenState extends ConsumerState<SyncQuotasScreen> {
  List<PendingSyncAction> _queueItems = const [];
  Map<String, int> _drugUsageCounts = const {};

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  Future<void> _loadQueue() async {
    final items = await ref.read(repAppProvider.notifier).getPendingQueueItems();
    final state = ref.read(repAppProvider);
    final rxProducts = state.products.where((p) => p.trackType == 'Rx').toList();
    final rxLeads = state.leads.where((l) => l.isRx).toList();
    final usage = <String, int>{};
    for (final p in rxProducts) {
      var total = 0;
      for (final l in rxLeads) {
        try {
          total += await MobileOfflineDb.instance.getCachedSamplesUsed(l.id, p.id);
        } catch (_) {}
      }
      if (total == 0) {
        total = rxLeads
            .where((l) => (l.productInterest ?? '').contains(p.skuCode) || l.ytdSamplesUsed > 0)
            .fold<int>(0, (acc, l) => acc + l.ytdSamplesUsed);
      }
      usage[p.id] = total.clamp(0, p.annualSampleCap);
    }
    if (mounted) {
      setState(() {
        _queueItems = items;
        _drugUsageCounts = usage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repAppProvider);
    final notifier = ref.read(repAppProvider.notifier);
    final rxLeads = state.leads.where((l) => l.isRx).take(10).toList();

    return RefreshIndicator(
      color: PharmaLeadColors.clinicalTeal,
      onRefresh: () async {
        await notifier.refreshData();
        await _loadQueue();
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GlassCard(
            borderColor: (state.pendingSyncCount > 0
                    ? PharmaLeadColors.signalOrange
                    : PharmaLeadColors.clinicalTeal)
                .withValues(alpha: 0.55),
            child: Row(
              children: [
                Icon(
                  state.pendingSyncCount > 0
                      ? Icons.cloud_upload_outlined
                      : Icons.cloud_done_outlined,
                  color: state.pendingSyncCount > 0
                      ? PharmaLeadColors.signalOrange
                      : PharmaLeadColors.clinicalTeal,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Offline SQLite Queue (${state.pendingSyncCount} pending)',
                        style: PharmaLeadTheme.numericStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.isOnline
                            ? 'Connected to ${state.apiBaseUrl}'
                            : 'Offline — queued safely in local SQLite',
                        style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                FilledButton(
                  onPressed: state.isSyncing
                      ? null
                      : () async {
                          await notifier.syncPendingQueue();
                          await _loadQueue();
                        },
                  child: Text(state.isSyncing ? 'Syncing...' : 'Sync Now'),
                ),
              ],
            ),
          ),
          if (_queueItems.isNotEmpty) ...[
            const SizedBox(height: 12),
            ..._queueItems.map(
              (item) => GlassCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(
                  children: [
                    const StatusBadge(label: 'Offline Queued', icon: Icons.pending_actions),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.actionType.toUpperCase(),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            item.createdAt,
                            style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const SectionHeader(
            icon: Icons.medication_outlined,
            title: 'Per-Drug Annual Sample Quota Bars',
            subtitle: 'UCPMP 2024 statutory limit (12 packs per Rx medicine per doctor/yr).',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 10),
          if (state.products.where((p) => p.trackType == 'Rx').isEmpty)
            const GlassCard(
              child: Text(
                'No Rx medicines synced yet.',
                style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
            )
          else
            ...state.products.where((p) => p.trackType == 'Rx').map((prod) {
              final used = _drugUsageCounts[prod.id] ?? 0;
              final cap = prod.annualSampleCap > 0 ? prod.annualSampleCap : 12;
              return GlassCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${prod.name} (${prod.skuCode})',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                        StatusBadge(
                          label: '$used / $cap packs used',
                          color: used >= cap
                              ? PharmaLeadColors.hotCritical
                              : PharmaLeadColors.clinicalTealBright,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (used / cap).clamp(0.0, 1.0),
                      minHeight: 7,
                      borderRadius: BorderRadius.circular(4),
                      backgroundColor: PharmaLeadColors.inputFill,
                      color: used >= cap
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.clinicalTealBright,
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 18),
          const SectionHeader(
            icon: Icons.verified_user_outlined,
            title: 'Annual Starter-Pack Limits (By Doctor)',
            subtitle: 'Legal limit: at most 12 free packs per doctor per year.',
            accentColor: PharmaLeadColors.signalOrange,
          ),
          const SizedBox(height: 12),
          if (rxLeads.isEmpty)
            const GlassCard(
              child: Text(
                'No hospital or clinic doctor leads are assigned to you yet.',
                style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
            )
          else
            ...rxLeads.map((lead) {
              final used = lead.ytdSamplesUsed;
              return GlassCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            lead.fullName,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        StatusBadge(
                          label: '$used / 12 Packs',
                          color: used >= 12
                              ? PharmaLeadColors.hotCritical
                              : PharmaLeadColors.clinicalTealBright,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: (used / 12.0).clamp(0.0, 1.0),
                      minHeight: 7,
                      borderRadius: BorderRadius.circular(4),
                      backgroundColor: PharmaLeadColors.inputFill,
                      color: used >= 12
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.clinicalTeal,
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
