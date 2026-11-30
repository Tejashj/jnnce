import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import '../../widgets/clinical_peer_card.dart';

class KolStockoutView extends ConsumerStatefulWidget {
  const KolStockoutView({super.key});

  @override
  ConsumerState<KolStockoutView> createState() => _KolStockoutViewState();
}

class _KolStockoutViewState extends ConsumerState<KolStockoutView> {
  final TextEditingController _pharmacyCtrl = TextEditingController();
  final TextEditingController _skuCtrl = TextEditingController();
  final TextEditingController _zoneCtrl = TextEditingController();
  String? _radarMessage;

  @override
  void dispose() {
    _pharmacyCtrl.dispose();
    _skuCtrl.dispose();
    _zoneCtrl.dispose();
    super.dispose();
  }

  Future<void> _triggerStockout() async {
    if (_pharmacyCtrl.text.trim().isEmpty ||
        _skuCtrl.text.trim().isEmpty ||
        _zoneCtrl.text.trim().isEmpty) {
      setState(() => _radarMessage = 'Pharmacy name, SKU code, and city zone are required.');
      return;
    }
    try {
      final res = await ref.read(apiClientProvider).reportStockout({
        'pharmacy_name': _pharmacyCtrl.text.trim(),
        'city_zone': _zoneCtrl.text.trim(),
        'lat': 0.0,
        'lng': 0.0,
        'sku_code': _skuCtrl.text.trim(),
        'shortage_level': 'Critical',
      });
      await ref.read(institutionAppProvider.notifier).refreshData();
      setState(
        () => _radarMessage =
            '2 km Radar Activated: ${res['boosted_leads_count'] ?? 0} nearby leads boosted to Hot & dispatched.',
      );
    } catch (e) {
      setState(() => _radarMessage = 'Stockout trigger failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final nodes = ((state.kolGraph['nodes'] as List?) ?? []).take(18).toList();
    final edges = (state.kolGraph['edges'] as List?) ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 2 km Pharmacy Stockout Radar Simulator
        GlassCard(
          borderColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                icon: Icons.radar,
                title: 'Nearby Pharmacy Shortage Alerts (2 km)',
                subtitle: 'Report out-of-stock pharmacies to alert nearby field reps immediately.',
                accentColor: PharmaLeadColors.hotCritical,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _pharmacyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Pharmacy Name',
                        hintText: 'e.g. City Central Pharmacy',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: TextField(
                      controller: _skuCtrl,
                      decoration: const InputDecoration(
                        labelText: 'SKU Code',
                        hintText: 'e.g. RX-AML-10',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 170,
                    child: TextField(
                      controller: _zoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'City Zone',
                        hintText: 'e.g. Bengaluru_Central',
                        isDense: true,
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: PharmaLeadColors.hotCritical,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _triggerStockout,
                    icon: const Icon(Icons.radar),
                    label: const Text('Report Pharmacy Stockout (2 km Dispatch)'),
                  ),
                ],
              ),
              if (_radarMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _radarMessage!,
                  style: const TextStyle(color: PharmaLeadColors.clinicalTealBright),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // KOL Influence Graph Cards
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.hub_outlined,
                title: 'HOSPITAL KOL DOMINO INFLUENCE GRAPH (${nodes.length} nodes · ${edges.length} edges)',
                accentColor: PharmaLeadColors.clinicalTealBright,
              ),
              const SizedBox(height: 12),
              if (nodes.isEmpty)
                const Text(
                  'No KOL network nodes yet. Ingest Rx hospital leads to build the influence graph.',
                  style: TextStyle(color: PharmaLeadColors.textSecondary),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: nodes.map((raw) {
                    final n = Map<String, dynamic>.from(raw as Map);
                    final isHead = n['is_dept_head'] == true;
                    return Container(
                      width: 225,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isHead
                            ? PharmaLeadColors.clinicalTeal.withValues(alpha: 0.12)
                            : PharmaLeadColors.inputFill,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isHead
                              ? PharmaLeadColors.clinicalTeal
                              : PharmaLeadColors.hairlineBorder,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              StatusBadge(
                                label: isHead ? 'KOL Dept Head' : 'Specialist',
                                color: isHead
                                    ? PharmaLeadColors.warmWarning
                                    : PharmaLeadColors.infoSky,
                              ),
                              Text(
                                '${((n['kol_influence_score'] as num?) ?? 0).toStringAsFixed(0)}x',
                                style: PharmaLeadTheme.numericStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: PharmaLeadColors.clinicalTealBright,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            n['label']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          Text(
                            '${n['hospital']} · ${n['specialty']}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: PharmaLeadColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        const ClinicalPeerCard(),
      ],
    );
  }
}
