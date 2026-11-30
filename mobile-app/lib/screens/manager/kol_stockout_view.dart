import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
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
    final state = ref.read(fieldAppProvider);
    try {
      final res = await ref.read(apiClientProvider).reportStockout({
        'pharmacy_name': _pharmacyCtrl.text.trim(),
        'city_zone': _zoneCtrl.text.trim(),
        'lat': state.currentLat,
        'lng': state.currentLng,
        'sku_code': _skuCtrl.text.trim(),
        'shortage_level': 'Critical',
      });
      await ref.read(fieldAppProvider.notifier).refreshData();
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
    final state = ref.watch(fieldAppProvider);
    final nodes = ((state.kolGraph['nodes'] as List?) ?? []).take(18).toList();
    final edges = (state.kolGraph['edges'] as List?) ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 2 km Pharmacy Stockout Radar Simulator
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D131E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFB7185)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '2 KM MICRO-CLUSTER PHARMACY STOCKOUT RADAR',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFB7185),
                ),
              ),
              const SizedBox(height: 10),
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
                        border: OutlineInputBorder(),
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
                        border: OutlineInputBorder(),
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
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFB7185),
                      foregroundColor: Colors.black,
                    ),
                    onPressed: _triggerStockout,
                    icon: const Icon(Icons.radar),
                    label: const Text('Report Pharmacy Stockout (2 km Dispatch)'),
                  ),
                ],
              ),
              if (_radarMessage != null) ...[
                const SizedBox(height: 10),
                Text(_radarMessage!, style: const TextStyle(color: Color(0xFF5EEAD4))),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // KOL Influence Graph Cards
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D131E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF1F2A3C)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'HOSPITAL KOL DOMINO INFLUENCE GRAPH (${nodes.length} nodes · ${edges.length} edges)',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF14B8A6),
                ),
              ),
              const SizedBox(height: 12),
              if (nodes.isEmpty)
                const Text(
                  'No KOL network nodes yet. Ingest Rx hospital leads to build the influence graph.',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                )
              else
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: nodes.map((raw) {
                    final n = Map<String, dynamic>.from(raw as Map);
                    final isHead = n['is_dept_head'] == true;
                    return Container(
                      width: 220,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isHead
                            ? const Color(0xFF14B8A6).withValues(alpha: 0.12)
                            : const Color(0xFF141C2B),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isHead
                              ? const Color(0xFF14B8A6)
                              : const Color(0xFF1F2A3C),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isHead ? 'KOL Dept Head' : 'Specialist',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFFF59E0B),
                                ),
                              ),
                              Text(
                                '${((n['kol_influence_score'] as num?) ?? 0).toStringAsFixed(0)}x',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF14B8A6),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            n['label']?.toString() ?? '',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          Text(
                            '${n['hospital']} · ${n['specialty']}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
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
