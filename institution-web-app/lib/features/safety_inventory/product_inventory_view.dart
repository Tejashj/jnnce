import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';

class ProductInventoryView extends ConsumerStatefulWidget {
  const ProductInventoryView({super.key});

  @override
  ConsumerState<ProductInventoryView> createState() => _ProductInventoryViewState();
}

class _ProductInventoryViewState extends ConsumerState<ProductInventoryView> {
  // Product Safety Evaluator state
  final TextEditingController _prodNameCtrl = TextEditingController();
  final TextEditingController _skuCtrl = TextEditingController();
  final TextEditingController _compCtrl = TextEditingController();
  String _trackType = 'Rx';
  bool _rxRequired = true;
  final Set<String> _selectedAgeGroups = {'adult_18_64'};
  bool _evaluatingProduct = false;

  // Batch Stock & Shelf-Life state
  final TextEditingController _batchSkuCtrl = TextEditingController();
  final TextEditingController _batchNoCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController();
  final TextEditingController _storageCtrl = TextEditingController();
  final TextEditingController _burnCtrl = TextEditingController();
  final TextEditingController _mfgCtrl = TextEditingController();
  final TextEditingController _expCtrl = TextEditingController();
  bool _savingBatch = false;
  String? _batchFeedback;

  static const _ageGroupLabels = <String, String>{
    'pediatric_0_12': 'Pediatric (0-12y)',
    'adolescent_13_17': 'Adolescent (13-17y)',
    'adult_18_64': 'Adult (18-64y)',
    'geriatric_65_plus': 'Geriatric (65+)',
    'pregnancy': 'Pregnancy',
  };

  @override
  void dispose() {
    _prodNameCtrl.dispose();
    _skuCtrl.dispose();
    _compCtrl.dispose();
    _batchSkuCtrl.dispose();
    _batchNoCtrl.dispose();
    _qtyCtrl.dispose();
    _storageCtrl.dispose();
    _burnCtrl.dispose();
    _mfgCtrl.dispose();
    _expCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitProductRegistration() async {
    if (_prodNameCtrl.text.trim().isEmpty || _compCtrl.text.trim().isEmpty) {
      if (mounted) {
        setState(() => _batchFeedback = 'Product name and active composition are required.');
      }
      return;
    }
    setState(() => _evaluatingProduct = true);
    try {
      await ref.read(institutionAppProvider.notifier).registerMedicineProduct({
        'sku_code': _skuCtrl.text.trim(),
        'name': _prodNameCtrl.text.trim(),
        'composition': _compCtrl.text.trim(),
        'track_type': _trackType,
        'rx_required': _rxRequired,
        'target_age_groups':
            _selectedAgeGroups.isEmpty ? ['adult_18_64'] : _selectedAgeGroups.toList(),
      });
    } finally {
      if (mounted) setState(() => _evaluatingProduct = false);
    }
  }

  Future<void> _submitBatch() async {
    if (_batchSkuCtrl.text.trim().isEmpty ||
        _batchNoCtrl.text.trim().isEmpty ||
        _mfgCtrl.text.trim().isEmpty ||
        _expCtrl.text.trim().isEmpty) {
      setState(() {
        _batchFeedback =
            'SKU code, batch number, manufactured date, and expiry date are required.';
      });
      return;
    }
    setState(() {
      _savingBatch = true;
      _batchFeedback = null;
    });
    try {
      final res = await ref.read(institutionAppProvider.notifier).addMedicineBatch({
        'product_code': _batchSkuCtrl.text.trim(),
        'batch_number': _batchNoCtrl.text.trim(),
        'stock_quantity': int.tryParse(_qtyCtrl.text.trim()) ?? 0,
        'storage_condition':
            _storageCtrl.text.trim().isEmpty ? 'Room Temp <25C' : _storageCtrl.text.trim(),
        'max_storage_days': 365,
        'manufactured_date': _mfgCtrl.text.trim(),
        'expiry_date': _expCtrl.text.trim(),
        'daily_burn_rate': double.tryParse(_burnCtrl.text.trim()) ?? 0.0,
      });
      final b = (res['batch'] as Map?) ?? {};
      if (mounted) {
        setState(() {
          _batchFeedback =
              'Saved Batch ${b['batch_number']} · Status: ${b['batch_status']} (${b['recommended_fefo_action']})';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _batchFeedback = 'Batch save failed: $e');
    } finally {
      if (mounted) setState(() => _savingBatch = false);
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'Contraindicated':
      case 'EXPIRED_BLOCKED':
      case 'Blocked_Unsafe':
        return const Color(0xFFFB7185);
      case 'Caution':
      case 'EXPIRING_SOON':
      case 'LOW_STOCK':
      case 'Restricted':
        return const Color(0xFFF59E0B);
      default:
        return const Color(0xFF14B8A6);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final safetyRes = state.latestSafetyRegistration;
    final evalMap = (safetyRes?['evaluation'] as Map?) ?? {};
    final suitability = (evalMap['age_group_suitability'] as Map?) ?? {};
    final inv = state.inventoryStatus;
    final summary = (inv['summary'] as Map?) ?? {};
    final batches = (inv['batches'] as List?) ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // 1. Medicine Composition & Age-Group Safety Evaluator
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D131E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF14B8A6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'MEDICINE COMPOSITION & AGE-GROUP SAFETY EVALUATOR (NLP + XAI)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF14B8A6),
                      ),
                    ),
                  ),
                  Text(
                    'Org: ${state.activeOrgName}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Preset: Safe Adult Rx'),
                    onPressed: () {
                      setState(() {
                        _prodNameCtrl.text = 'CardioCalm Plus';
                        _skuCtrl.text = 'RX-AML-10';
                        _compCtrl.text = 'Amlodipine Besilate 10mg';
                        _trackType = 'Rx';
                        _rxRequired = true;
                        _selectedAgeGroups
                          ..clear()
                          ..add('adult_18_64');
                      });
                    },
                  ),
                  ActionChip(
                    backgroundColor: const Color(0xFF2B121B),
                    label: const Text('Preset: Unsafe Rx-on-OTC Pediatric Test'),
                    onPressed: () {
                      setState(() {
                        _prodNameCtrl.text = 'RapidPain Cipro-Nime';
                        _skuCtrl.text = 'OTC-DANGER-99';
                        _compCtrl.text = 'Nimesulide 100mg + Ciprofloxacin 500mg';
                        _trackType = 'OTC';
                        _rxRequired = false;
                        _selectedAgeGroups
                          ..clear()
                          ..add('pediatric_0_12');
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _prodNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Medicine Name',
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
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 310,
                    child: TextField(
                      controller: _compCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Active Composition & Strengths',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'Rx', label: Text('Rx')),
                      ButtonSegment(value: 'OTC', label: Text('OTC')),
                    ],
                    selected: {_trackType},
                    onSelectionChanged: (s) => setState(() {
                      _trackType = s.first;
                      _rxRequired = _trackType == 'Rx';
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ..._ageGroupLabels.entries.map((entry) {
                    final selected = _selectedAgeGroups.contains(entry.key);
                    return FilterChip(
                      label: Text(entry.value, style: const TextStyle(fontSize: 11)),
                      selected: selected,
                      onSelected: (v) => setState(() {
                        if (v) {
                          _selectedAgeGroups.add(entry.key);
                        } else {
                          _selectedAgeGroups.remove(entry.key);
                        }
                      }),
                    );
                  }),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch(
                        value: _rxRequired,
                        onChanged: (v) => setState(() => _rxRequired = v),
                      ),
                      const Text('Rx Required', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: _evaluatingProduct ? null : _submitProductRegistration,
                    icon: const Icon(Icons.verified_outlined, size: 18),
                    label: Text(_evaluatingProduct
                        ? 'Evaluating...'
                        : 'Evaluate Safety & Register SKU'),
                  ),
                ],
              ),
              if (safetyRes != null) ...[
                const SizedBox(height: 14),
                if (safetyRes['alert_triggered'] == true)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2B121B),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFB7185)),
                    ),
                    child: Text(
                      'UNPRESCRIBED-SALE / AGE-SAFETY ALERT: ${evalMap['xai_safety_rationale'] ?? ''}',
                      style: const TextStyle(color: Color(0xFFFECDD3), fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141C2B),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _statusColor(safetyRes['safety_verdict']?.toString() ?? 'Approved'),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Safety Verdict: ${safetyRes['safety_verdict']} · Score ${safetyRes['safety_score']}/100 · Dispatch Blocked: ${safetyRes['dispatch_blocked']}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: _statusColor(safetyRes['safety_verdict']?.toString() ?? 'Approved'),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        evalMap['xai_safety_rationale']?.toString() ?? '',
                        style: const TextStyle(fontSize: 12, color: Color(0xFFCBD5E1)),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _ageGroupLabels.entries.map((entry) {
                          final item = (suitability[entry.key] as Map?) ?? {};
                          final st = item['status']?.toString() ?? 'Safe';
                          final clr = _statusColor(st);
                          return Container(
                            width: 195,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: clr.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: clr.withValues(alpha: 0.6)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${entry.value}: $st',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: clr),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item['note']?.toString() ?? '',
                                  style: const TextStyle(fontSize: 10, color: Color(0xFFCBD5E1)),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 2. Predictive Batch Stock, Cold-Chain Storage & Shelf-Life Ledger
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
              const Text(
                'PREDICTIVE BATCH STOCK, STORAGE & FEFO SHELF-LIFE LEDGER',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFF59E0B)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _kpiChip('Total Batches', '${summary['total_batches'] ?? batches.length}', const Color(0xFF38BDF8)),
                  _kpiChip('Total Units', '${summary['total_units'] ?? 0}', const Color(0xFF14B8A6)),
                  _kpiChip('Expiring <60d', '${summary['expiring_soon_count'] ?? 0}', const Color(0xFFF59E0B)),
                  _kpiChip('Expired Blocked', '${summary['expired_blocked_count'] ?? 0}', const Color(0xFFFB7185)),
                  _kpiChip('Low Stock', '${summary['low_stock_count'] ?? 0}', const Color(0xFFF59E0B)),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _batchSkuCtrl,
                      decoration: const InputDecoration(labelText: 'Product SKU', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _batchNoCtrl,
                      decoration: const InputDecoration(labelText: 'Batch No', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _qtyCtrl,
                      decoration: const InputDecoration(labelText: 'Stock Qty', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 165,
                    child: TextField(
                      controller: _storageCtrl,
                      decoration: const InputDecoration(labelText: 'Storage Condition', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _mfgCtrl,
                      decoration: const InputDecoration(labelText: 'Mfg Date', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: TextField(
                      controller: _expCtrl,
                      decoration: const InputDecoration(labelText: 'Expiry Date', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  SizedBox(
                    width: 100,
                    child: TextField(
                      controller: _burnCtrl,
                      decoration: const InputDecoration(labelText: 'Burn/Day', isDense: true, border: OutlineInputBorder()),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _savingBatch ? null : _submitBatch,
                    icon: const Icon(Icons.inventory_2_outlined, size: 18),
                    label: Text(_savingBatch ? 'Saving...' : 'Log Batch'),
                  ),
                ],
              ),
              if (_batchFeedback != null) ...[
                const SizedBox(height: 8),
                Text(_batchFeedback!, style: const TextStyle(fontSize: 12, color: Color(0xFF5EEAD4))),
              ],
              const SizedBox(height: 14),
              ...batches.map((raw) {
                final b = Map<String, dynamic>.from(raw as Map);
                final status = b['batch_status']?.toString() ?? 'HEALTHY';
                final clr = _statusColor(status);
                final pct = ((b['shelf_life_remaining_pct'] as num?)?.toDouble() ?? 0.0) / 100.0;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141C2B),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: clr.withValues(alpha: 0.65)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '#${b['fefo_priority_rank'] ?? 1} · ${b['product_code']} (${b['batch_number']})',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: clr.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              status,
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: clr),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Stock: ${b['stock_quantity']} units · Burn ${b['daily_burn_rate']}/d · Stockout ~${b['predicted_stockout_days']}d · Storage: ${b['storage_condition']} · Expiry: ${b['expiry_date']} (${b['days_until_expiry']}d)',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: pct.clamp(0.0, 1.0),
                        minHeight: 7,
                        backgroundColor: const Color(0xFF0D131E),
                        color: clr,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        b['recommended_fefo_action']?.toString() ?? '',
                        style: const TextStyle(fontSize: 11, color: Color(0xFFE2E8F0)),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _kpiChip(String label, String val, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF141C2B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8))),
          Text(val, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}
