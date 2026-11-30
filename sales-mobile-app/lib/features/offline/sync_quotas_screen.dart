import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/rep_auth_provider.dart';
import '../../models/lead_model.dart';

class SyncQuotasScreen extends ConsumerStatefulWidget {
  const SyncQuotasScreen({super.key});

  @override
  ConsumerState<SyncQuotasScreen> createState() => _SyncQuotasScreenState();
}

class _SyncQuotasScreenState extends ConsumerState<SyncQuotasScreen> {
  List<PendingSyncAction> _queueItems = const [];

  @override
  void initState() {
    super.initState();
    _loadQueue();
  }

  Future<void> _loadQueue() async {
    final items = await ref.read(repAppProvider.notifier).getPendingQueueItems();
    if (mounted) {
      setState(() => _queueItems = items);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repAppProvider);
    final notifier = ref.read(repAppProvider.notifier);
    final rxLeads = state.leads.where((l) => l.isRx).take(10).toList();

    return RefreshIndicator(
      color: const Color(0xFF14B8A6),
      onRefresh: () async {
        await notifier.refreshData();
        await _loadQueue();
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF0D131E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: state.pendingSyncCount > 0
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF14B8A6),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  state.pendingSyncCount > 0
                      ? Icons.cloud_upload_outlined
                      : Icons.cloud_done_outlined,
                  color: state.pendingSyncCount > 0
                      ? const Color(0xFFF59E0B)
                      : const Color(0xFF14B8A6),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Offline SQLite Queue (${state.pendingSyncCount} pending)',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        state.isOnline
                            ? 'Connected to ${state.apiBaseUrl}'
                            : 'Offline — queued safely in local SQLite',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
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
              (item) => Card(
                color: const Color(0xFF141C2B),
                child: ListTile(
                  leading: const Icon(Icons.pending_actions, color: Color(0xFFF59E0B)),
                  title: Text(item.actionType.toUpperCase()),
                  subtitle: Text(item.createdAt, style: const TextStyle(fontSize: 11)),
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const Text(
            'UCPMP 2024 PRESCRIBER SAMPLE QUOTAS (MAX 12 PACKS / YEAR)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFFF59E0B),
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          if (rxLeads.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: const Text(
                'No Rx prescriber accounts assigned yet.',
                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            )
          else
            ...rxLeads.map((lead) {
              final used = lead.ytdSamplesUsed;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D131E),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF1F2A3C)),
                ),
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
                        Text(
                          '$used / 12 Packs',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: used >= 12
                                ? const Color(0xFFFB7185)
                                : const Color(0xFF14B8A6),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LinearProgressIndicator(
                      value: (used / 12.0).clamp(0.0, 1.0),
                      minHeight: 7,
                      backgroundColor: const Color(0xFF141C2B),
                      color: used >= 12
                          ? const Color(0xFFFB7185)
                          : const Color(0xFF14B8A6),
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
