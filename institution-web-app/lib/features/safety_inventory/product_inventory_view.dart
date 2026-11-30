import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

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
  String _scheduleClass = 'Schedule H';
  bool _rxRequired = true;
  final Set<String> _selectedAgeGroups = {'adult_18_64'};
  bool _evaluatingProduct = false;

  // Batch Stock & Shelf-Life state
  String? _selectedBatchSku;
  final TextEditingController _batchSkuCtrl = TextEditingController();
  final TextEditingController _batchNoCtrl = TextEditingController();
  final TextEditingController _qtyCtrl = TextEditingController(text: '500');
  String _selectedStorage = 'Room Temp (<25°C)';
  final TextEditingController _burnCtrl = TextEditingController(text: '12');
  final TextEditingController _mfgCtrl = TextEditingController();
  final TextEditingController _expCtrl = TextEditingController();
  bool _savingBatch = false;
  String? _batchFeedback;

  static const _scheduleOptions = <String>[
    'Schedule H',
    'Schedule H1',
    'Schedule X',
    'OTC / Non-Scheduled',
  ];

  static const _ingredientQuickChips = <String>[
    'Atorvastatin 20mg',
    'Metformin 500mg',
    'Paracetamol 650mg',
    'Pantoprazole 40mg',
    'Telmisartan 40mg',
  ];

  static const _storageOptions = <String>[
    'Room Temp (<25°C)',
    'Cool & Dry (15–25°C)',
    'Cold Chain (2–8°C)',
    'Frozen (-20°C)',
  ];

  static const _ageGroupLabels = <String, String>{
    'pediatric_0_12': 'Pediatric (0-12y)',
    'adolescent_13_17': 'Adolescent (13-17y)',
    'adult_18_64': 'Adult (18-64y)',
    'geriatric_65_plus': 'Geriatric (65+)',
    'pregnancy': 'Pregnancy',
  };

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _mfgCtrl.text = _fmtIsoDate(now);
    _expCtrl.text = _fmtIsoDate(now.add(const Duration(days: 180)));
  }

  String _fmtIsoDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _pickDate(TextEditingController ctrl, {bool allowFuture = true}) async {
    final initial = DateTime.tryParse(ctrl.text.trim()) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020),
      lastDate: allowFuture ? DateTime(2036) : DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null && mounted) {
      setState(() => ctrl.text = _fmtIsoDate(picked));
    }
  }

  void _setExpiryOffset(int days) {
    final target = DateTime.now().add(Duration(days: days));
    setState(() => _expCtrl.text = _fmtIsoDate(target));
  }

  void _incrementStockQty(int delta) {
    final cur = int.tryParse(_qtyCtrl.text.trim()) ?? 0;
    setState(() => _qtyCtrl.text = '${cur + delta}');
  }

  @override
  void dispose() {
    _prodNameCtrl.dispose();
    _skuCtrl.dispose();
    _compCtrl.dispose();
    _batchSkuCtrl.dispose();
    _batchNoCtrl.dispose();
    _qtyCtrl.dispose();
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
        'therapeutic_category': _scheduleClass,
        'target_age_groups':
            _selectedAgeGroups.isEmpty ? ['adult_18_64'] : _selectedAgeGroups.toList(),
      });
    } finally {
      if (mounted) setState(() => _evaluatingProduct = false);
    }
  }

  Future<void> _submitBatch() async {
    final products = ref.read(institutionAppProvider).products;
    final resolvedSku = _batchSkuCtrl.text.trim().isNotEmpty
        ? _batchSkuCtrl.text.trim()
        : (_selectedBatchSku ?? (products.isNotEmpty ? products.first.skuCode : ''));
    if (resolvedSku.isEmpty ||
        _batchNoCtrl.text.trim().isEmpty ||
        _mfgCtrl.text.trim().isEmpty ||
        _expCtrl.text.trim().isEmpty) {
      setState(() {
        _batchFeedback =
            'Product SKU, batch number, manufactured date, and expiry date are required.';
      });
      return;
    }
    setState(() {
      _savingBatch = true;
      _batchFeedback = null;
    });
    try {
      final res = await ref.read(institutionAppProvider.notifier).addMedicineBatch({
        'product_code': resolvedSku,
        'batch_number': _batchNoCtrl.text.trim(),
        'stock_quantity': int.tryParse(_qtyCtrl.text.trim()) ?? 0,
        'storage_condition': _selectedStorage,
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
        return PharmaLeadColors.hotCritical;
      case 'Caution':
      case 'EXPIRING_SOON':
      case 'LOW_STOCK':
      case 'Restricted':
        return PharmaLeadColors.warmWarning;
      default:
        return PharmaLeadColors.clinicalTealBright;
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
        GlassCard(
          borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.verified_outlined,
                title: 'Medicine Age Safety Check',
                subtitle: 'Verify which patient age groups can safely take each medicine before adding it to your catalog.',
                accentColor: PharmaLeadColors.clinicalTealBright,
                trailing: StatusBadge(
                  label: state.activeOrgName,
                  color: PharmaLeadColors.infoSky,
                ),
              ),
              const SizedBox(height: 12),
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
                    backgroundColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.16),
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
                    width: 210,
                    child: TextField(
                      controller: _prodNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Medicine Name',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: TextField(
                      controller: _skuCtrl,
                      decoration: const InputDecoration(
                        labelText: 'SKU Code',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 280,
                    child: TextField(
                      controller: _compCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Active Composition & Strengths',
                        isDense: true,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _trackType,
                      decoration: const InputDecoration(labelText: 'Track', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'Rx', child: Text('Rx (Prescribed)')),
                        DropdownMenuItem(value: 'OTC', child: Text('OTC (Retail)')),
                      ],
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _trackType = v;
                          _rxRequired = _trackType == 'Rx';
                          if (_trackType == 'OTC') {
                            _scheduleClass = 'OTC / Non-Scheduled';
                          } else if (_scheduleClass == 'OTC / Non-Scheduled') {
                            _scheduleClass = 'Schedule H';
                          }
                        });
                      },
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _scheduleClass,
                      decoration: const InputDecoration(
                        labelText: 'Schedule Classification',
                        isDense: true,
                      ),
                      items: _scheduleOptions
                          .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                          .toList(),
                      onChanged: (v) {
                        if (v == null) return;
                        setState(() {
                          _scheduleClass = v;
                          _rxRequired = v != 'OTC / Non-Scheduled';
                          _trackType = _rxRequired ? 'Rx' : 'OTC';
                        });
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Active Ingredient Quick-Add',
                style: TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _ingredientQuickChips
                    .map(
                      (ing) => ActionChip(
                        label: Text('+ $ing', style: const TextStyle(fontSize: 11)),
                        onPressed: () {
                          final cur = _compCtrl.text.trim();
                          setState(() {
                            if (cur.isEmpty) {
                              _compCtrl.text = ing;
                            } else if (!cur.contains(ing)) {
                              _compCtrl.text = '$cur + $ing';
                            }
                          });
                        },
                      ),
                    )
                    .toList(),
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
                      color: PharmaLeadColors.hotCritical.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: PharmaLeadColors.hotCritical),
                    ),
                    child: Text(
                      'UNPRESCRIBED-SALE / AGE-SAFETY ALERT: ${evalMap['xai_safety_rationale'] ?? ''}',
                      style: const TextStyle(
                        color: PharmaLeadColors.hotCritical,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: PharmaLeadColors.inputFill,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _statusColor(safetyRes['safety_verdict']?.toString() ?? 'Approved'),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Safety Verdict: ${safetyRes['safety_verdict']} · Dispatch Blocked: ${safetyRes['dispatch_blocked']}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: _statusColor(safetyRes['safety_verdict']?.toString() ?? 'Approved'),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusBadge(
                            label: 'Score ${safetyRes['safety_score']}/100',
                            color: _statusColor(safetyRes['safety_verdict']?.toString() ?? 'Approved'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        evalMap['xai_safety_rationale']?.toString() ?? '',
                        style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textPrimary),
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
                            width: 205,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: clr.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: clr.withValues(alpha: 0.5)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                StatusBadge(
                                  label: '${entry.value}: $st',
                                  color: clr,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  item['note']?.toString() ?? '',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    color: PharmaLeadColors.textSecondary,
                                  ),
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
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                icon: Icons.inventory_2_outlined,
                title: 'PREDICTIVE BATCH STOCK, STORAGE & FEFO SHELF-LIFE LEDGER',
                accentColor: PharmaLeadColors.warmWarning,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _kpiChip('Total Batches', '${summary['total_batches'] ?? batches.length}', PharmaLeadColors.infoSky),
                  _kpiChip('Total Units', '${summary['total_units'] ?? 0}', PharmaLeadColors.clinicalTealBright),
                  _kpiChip('Expiring <60d', '${summary['expiring_soon_count'] ?? 0}', PharmaLeadColors.warmWarning),
                  _kpiChip('Expired Blocked', '${summary['expired_blocked_count'] ?? 0}', PharmaLeadColors.hotCritical),
                  _kpiChip('Low Stock', '${summary['low_stock_count'] ?? 0}', PharmaLeadColors.warmWarning),
                ],
              ),
              const SizedBox(height: 14),
              Builder(
                builder: (context) {
                  final prodList = state.products;
                  final activeBatchSku =
                      (_selectedBatchSku != null &&
                              prodList.any((p) => p.skuCode == _selectedBatchSku))
                          ? _selectedBatchSku
                          : (prodList.isNotEmpty ? prodList.first.skuCode : null);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 230,
                            child: prodList.isNotEmpty
                                ? DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    initialValue: activeBatchSku,
                                    decoration: const InputDecoration(
                                      labelText: 'Product SKU',
                                      isDense: true,
                                    ),
                                    items: prodList
                                        .map(
                                          (p) => DropdownMenuItem(
                                            value: p.skuCode,
                                            child: Text('${p.skuCode} · ${p.name}'),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) {
                                      setState(() {
                                        _selectedBatchSku = v;
                                        if (v != null) _batchSkuCtrl.text = v;
                                      });
                                    },
                                  )
                                : TextField(
                                    controller: _batchSkuCtrl,
                                    decoration: const InputDecoration(
                                      labelText: 'Product SKU',
                                      isDense: true,
                                    ),
                                  ),
                          ),
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: _batchNoCtrl,
                              decoration: const InputDecoration(labelText: 'Batch No', isDense: true),
                            ),
                          ),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _qtyCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(labelText: 'Stock Qty', isDense: true),
                            ),
                          ),
                          SizedBox(
                            width: 205,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: _selectedStorage,
                              decoration: const InputDecoration(
                                labelText: 'Storage Condition',
                                isDense: true,
                              ),
                              items: _storageOptions
                                  .map((st) => DropdownMenuItem(value: st, child: Text(st)))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => _selectedStorage = v);
                              },
                            ),
                          ),
                          SizedBox(
                            width: 155,
                            child: TextField(
                              controller: _mfgCtrl,
                              decoration: InputDecoration(
                                labelText: 'Mfg Date',
                                isDense: true,
                                suffixIcon: IconButton(
                                  tooltip: 'Pick Mfg Date',
                                  onPressed: () => _pickDate(_mfgCtrl, allowFuture: false),
                                  icon: const Icon(Icons.calendar_today_outlined, size: 16),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 155,
                            child: TextField(
                              controller: _expCtrl,
                              decoration: InputDecoration(
                                labelText: 'Expiry Date',
                                isDense: true,
                                suffixIcon: IconButton(
                                  tooltip: 'Pick Expiry Date',
                                  onPressed: () => _pickDate(_expCtrl),
                                  icon: const Icon(Icons.event_outlined, size: 16),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 95,
                            child: TextField(
                              controller: _burnCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              decoration: const InputDecoration(labelText: 'Burn/Day', isDense: true),
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: _savingBatch ? null : _submitBatch,
                            icon: const Icon(Icons.inventory_2_outlined, size: 18),
                            label: Text(_savingBatch ? 'Saving...' : 'Log Batch'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          const Text(
                            'Quick Qty:',
                            style: TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
                          ),
                          ActionChip(
                            label: const Text('+100', style: TextStyle(fontSize: 11)),
                            onPressed: () => _incrementStockQty(100),
                          ),
                          ActionChip(
                            label: const Text('+500', style: TextStyle(fontSize: 11)),
                            onPressed: () => _incrementStockQty(500),
                          ),
                          ActionChip(
                            label: const Text('+1000', style: TextStyle(fontSize: 11)),
                            onPressed: () => _incrementStockQty(1000),
                          ),
                          const SizedBox(width: 8),
                          const Text(
                            'Expiry Preset:',
                            style: TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
                          ),
                          ActionChip(
                            label: const Text('+30 Days', style: TextStyle(fontSize: 11)),
                            onPressed: () => _setExpiryOffset(30),
                          ),
                          ActionChip(
                            label: const Text('+90 Days', style: TextStyle(fontSize: 11)),
                            onPressed: () => _setExpiryOffset(90),
                          ),
                          ActionChip(
                            label: const Text('+6 Months', style: TextStyle(fontSize: 11)),
                            onPressed: () => _setExpiryOffset(180),
                          ),
                          ActionChip(
                            label: const Text('+1 Year', style: TextStyle(fontSize: 11)),
                            onPressed: () => _setExpiryOffset(365),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
              if (_batchFeedback != null) ...[
                const SizedBox(height: 8),
                Text(
                  _batchFeedback!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: PharmaLeadColors.clinicalTealBright,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              ...batches.map((raw) {
                final b = Map<String, dynamic>.from(raw as Map);
                final status = b['batch_status']?.toString() ?? 'HEALTHY';
                final clr = _statusColor(status);
                final pct = ((b['shelf_life_remaining_pct'] as num?)?.toDouble() ?? 0.0) / 100.0;
                return GlassCard(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  borderColor: clr.withValues(alpha: 0.55),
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
                          StatusBadge(label: status, color: clr),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Stock: ${b['stock_quantity']} units · Burn ${b['daily_burn_rate']}/d · Stockout ~${b['predicted_stockout_days']}d · Storage: ${b['storage_condition']} · Expiry: ${b['expiry_date']} (${b['days_until_expiry']}d)',
                        style: PharmaLeadTheme.numericStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: PharmaLeadColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: pct.clamp(0.0, 1.0),
                          minHeight: 7,
                          backgroundColor: PharmaLeadColors.inputFill,
                          color: clr,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        b['recommended_fefo_action']?.toString() ?? '',
                        style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textPrimary),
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
        color: PharmaLeadColors.inputFill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 10, color: PharmaLeadColors.textSecondary),
          ),
          Text(
            val,
            style: PharmaLeadTheme.numericStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
