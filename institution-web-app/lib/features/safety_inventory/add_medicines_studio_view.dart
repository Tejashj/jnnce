import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import '../../widgets/voice_controls.dart';

class _MedicineDraft {
  final TextEditingController skuCtrl;
  final TextEditingController nameCtrl;
  final TextEditingController compositionCtrl;
  final TextEditingController indicationCtrl;
  final TextEditingController batchCtrl;
  final TextEditingController unitsCtrl;
  final TextEditingController expiryCtrl;
  String track;
  String schedule;
  String storage;

  _MedicineDraft({
    String sku = '',
    String name = '',
    String composition = '',
    String indication = '',
    String batch = '',
    String units = '',
    String expiry = '2027-12-31',
    this.track = 'Rx',
    this.schedule = 'Schedule H',
    this.storage = 'Ambient (15-25°C)',
  })  : skuCtrl = TextEditingController(text: sku),
        nameCtrl = TextEditingController(text: name),
        compositionCtrl = TextEditingController(text: composition),
        indicationCtrl = TextEditingController(text: indication),
        batchCtrl = TextEditingController(text: batch),
        unitsCtrl = TextEditingController(text: units),
        expiryCtrl = TextEditingController(text: expiry);

  Map<String, dynamic> toPayload() {
    final parsedUnits = int.tryParse(unitsCtrl.text.trim());
    return {
      'sku': skuCtrl.text.trim(),
      'name': nameCtrl.text.trim(),
      'composition': compositionCtrl.text.trim(),
      'track': track,
      'schedule': schedule,
      'indication': indicationCtrl.text.trim(),
      'storage_condition': storage,
      if (batchCtrl.text.trim().isNotEmpty) 'batch_number': batchCtrl.text.trim(),
      if (parsedUnits != null) 'units': parsedUnits,
      if (expiryCtrl.text.trim().isNotEmpty) 'expiry_date': expiryCtrl.text.trim(),
    };
  }

  void dispose() {
    skuCtrl.dispose();
    nameCtrl.dispose();
    compositionCtrl.dispose();
    indicationCtrl.dispose();
    batchCtrl.dispose();
    unitsCtrl.dispose();
    expiryCtrl.dispose();
  }
}

class AddMedicinesStudioView extends ConsumerStatefulWidget {
  const AddMedicinesStudioView({super.key});

  @override
  ConsumerState<AddMedicinesStudioView> createState() =>
      _AddMedicinesStudioViewState();
}

class _AddMedicinesStudioViewState
    extends ConsumerState<AddMedicinesStudioView> {
  int _mode = 0; // 0 = Interactive Builder, 1 = Bulk CSV/JSON
  final List<_MedicineDraft> _drafts = [_MedicineDraft()];
  final TextEditingController _bulkCtrl = TextEditingController();

  bool _running = false;
  String? _statusBanner;
  bool _bannerIsError = false;
  Map<String, dynamic>? _scrutinyResult;

  @override
  void dispose() {
    for (final d in _drafts) {
      d.dispose();
    }
    _bulkCtrl.dispose();
    super.dispose();
  }

  void _addPreset(String label) {
    setState(() {
      if (label == 'Oncology') {
        _drafts.add(_MedicineDraft(
          sku: 'RX-ONCO-${100 + _drafts.length}',
          name: 'OncoMab 50mg',
          composition: 'Trastuzumab 50mg',
          indication: 'HER2+ Breast Carcinoma',
          track: 'Rx',
          schedule: 'Schedule H1',
          storage: 'Cold Chain (2-8°C)',
          batch: 'ONC-2026-01',
          units: '60',
          expiry: '2027-08-15',
        ));
      } else if (label == 'Cardiology') {
        _drafts.add(_MedicineDraft(
          sku: 'RX-CARD-${100 + _drafts.length}',
          name: 'CardioShield 10mg',
          composition: 'Atorvastatin 10mg',
          indication: 'Hyperlipidemia & CAD prophylaxis',
          track: 'Rx',
          schedule: 'Schedule H',
          batch: 'CRD-2026-04',
          units: '250',
          expiry: '2028-03-30',
        ));
      } else {
        _drafts.add(_MedicineDraft(
          sku: 'OTC-PAIN-${100 + _drafts.length}',
          name: 'ReliefFast 500mg',
          composition: 'Paracetamol 500mg',
          indication: 'Mild fever and headache',
          track: 'OTC',
          schedule: 'OTC',
          batch: 'OTC-2026-09',
          units: '500',
          expiry: '2028-11-30',
        ));
      }
    });
  }

  List<Map<String, dynamic>> _collectItems() {
    if (_mode == 0) {
      return _drafts
          .where((d) => d.nameCtrl.text.trim().isNotEmpty || d.skuCtrl.text.trim().isNotEmpty)
          .map((d) => d.toPayload())
          .toList();
    }
    final raw = _bulkCtrl.text.trim();
    if (raw.isEmpty) return [];
    if (raw.startsWith('[') || raw.startsWith('{')) {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
      }
      if (decoded is Map) {
        return [Map<String, dynamic>.from(decoded)];
      }
    }
    // Parse CSV lines: sku, name, composition, track, schedule, indication, units, expiry_date, storage
    final lines = raw.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    final items = <Map<String, dynamic>>[];
    for (final line in lines) {
      if (line.toLowerCase().startsWith('sku,')) continue;
      final cols = line.split(',').map((c) => c.trim()).toList();
      if (cols.length < 2) continue;
      items.add({
        'sku': cols[0],
        'name': cols[1],
        'composition': cols.length > 2 ? cols[2] : '',
        'track': cols.length > 3 && cols[3].isNotEmpty ? cols[3] : 'Rx',
        'schedule': cols.length > 4 && cols[4].isNotEmpty ? cols[4] : 'Schedule H',
        'indication': cols.length > 5 ? cols[5] : '',
        if (cols.length > 6 && int.tryParse(cols[6]) != null) 'units': int.parse(cols[6]),
        if (cols.length > 7 && cols[7].isNotEmpty) 'expiry_date': cols[7],
        if (cols.length > 8 && cols[8].isNotEmpty) 'storage_condition': cols[8],
      });
    }
    return items;
  }

  Future<void> _runScrutiny({required bool register}) async {
    List<Map<String, dynamic>> items;
    try {
      items = _collectItems();
    } catch (e) {
      setState(() {
        _statusBanner = 'Invalid bulk input format: $e';
        _bannerIsError = true;
      });
      return;
    }
    if (items.isEmpty) {
      setState(() {
        _statusBanner = 'Add at least one medicine with a Name or SKU first.';
        _bannerIsError = true;
      });
      return;
    }

    setState(() {
      _running = true;
      _statusBanner = null;
      _bannerIsError = false;
    });

    try {
      final api = ref.read(institutionAppProvider.notifier).apiClient;
      final endpoint = register ? '/api/products/batch-register' : '/api/products/scrutinize';
      final res = await api.post(endpoint, {'items': items});
      if (mounted) {
        setState(() {
          _scrutinyResult = res;
          _statusBanner = res['voice_summary']?.toString() ?? '5-Layer Scrutiny complete.';
          _bannerIsError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusBanner = e.toString().replaceFirst('Exception: ', '');
          _bannerIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = ((_scrutinyResult?['reports'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final voiceSummary = _scrutinyResult?['voice_summary']?.toString() ?? '';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.medical_services_outlined,
                title: 'Add Medicines & 5-Layer Scrutiny Studio',
                subtitle:
                    'Scrutinize Composition & FDCs, Schedule/UCPMP/DMRA, Demographic Safety, Portfolio DDI, and FEFO Cold-Chain Stock before registering.',
                accentColor: PharmaLeadColors.clinicalTealBright,
                trailing: voiceSummary.isNotEmpty
                    ? VoiceSpeakButton(text: voiceSummary, label: 'Listen to Audit Summary')
                    : null,
              ),
              const SizedBox(height: 12),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, icon: Icon(Icons.playlist_add, size: 18), label: Text('Multi-Medicine Builder')),
                  ButtonSegment(value: 1, icon: Icon(Icons.upload_file_outlined, size: 18), label: Text('Bulk CSV / JSON Paste')),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (_mode == 0) _buildBuilderMode() else _buildBulkMode(),
        const SizedBox(height: 14),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            OutlinedButton.icon(
              onPressed: _running ? null : () => _runScrutiny(register: false),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: Text(_running ? 'Scrutinizing...' : 'Run 5-Layer Scrutiny'),
            ),
            FilledButton.icon(
              onPressed: _running ? null : () => _runScrutiny(register: true),
              icon: const Icon(Icons.verified_outlined, size: 18),
              label: Text(_running ? 'Registering...' : 'Scrutinize & Register All'),
            ),
          ],
        ),
        if (_statusBanner != null) ...[
          const SizedBox(height: 14),
          GlassCard(
            borderColor: _bannerIsError ? PharmaLeadColors.hotCritical : PharmaLeadColors.clinicalTealBright,
            child: Row(
              children: [
                Icon(
                  _bannerIsError ? Icons.error_outline : Icons.check_circle_outline,
                  color: _bannerIsError ? PharmaLeadColors.hotCritical : PharmaLeadColors.clinicalTealBright,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(_statusBanner!, style: const TextStyle(fontSize: 13))),
              ],
            ),
          ),
        ],
        if (reports.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            icon: Icons.shield_outlined,
            title: '5-Layer Scrutiny Reports (${reports.length})',
            subtitle: 'Color-coded pass, warning, and regulatory block breakdown.',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 10),
          ...reports.map(_buildReportCard),
        ],
      ],
    );
  }

  Widget _buildBuilderMode() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(label: const Text('+ Oncology Cold-Chain'), onPressed: () => _addPreset('Oncology')),
            ActionChip(label: const Text('+ Cardiology Rx'), onPressed: () => _addPreset('Cardiology')),
            ActionChip(label: const Text('+ OTC Analgesic'), onPressed: () => _addPreset('OTC')),
            OutlinedButton.icon(
              onPressed: () => setState(() => _drafts.add(_MedicineDraft())),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add Another Medicine Row'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...List.generate(_drafts.length, (i) {
          final d = _drafts[i];
          return GlassCard(
            margin: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Medicine #${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const Spacer(),
                    if (_drafts.length > 1)
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 18, color: PharmaLeadColors.hotCritical),
                        onPressed: () => setState(() => _drafts.removeAt(i).dispose()),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(width: 160, child: TextField(controller: d.skuCtrl, decoration: const InputDecoration(labelText: 'SKU Code', isDense: true))),
                    SizedBox(width: 220, child: TextField(controller: d.nameCtrl, decoration: const InputDecoration(labelText: 'Medicine Name *', isDense: true))),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        controller: d.compositionCtrl,
                        decoration: InputDecoration(
                          labelText: 'Composition (e.g. Paracetamol 500mg)',
                          isDense: true,
                          suffixIcon: VoiceMicButton(
                            tooltip: 'Dictate Composition',
                            onResult: (txt) => setState(() => d.compositionCtrl.text = txt),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 130,
                      child: DropdownButtonFormField<String>(
                        initialValue: d.track,
                        decoration: const InputDecoration(labelText: 'Track', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'Rx', child: Text('Rx')),
                          DropdownMenuItem(value: 'OTC', child: Text('OTC')),
                        ],
                        onChanged: (v) { if (v != null) setState(() => d.track = v); },
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: DropdownButtonFormField<String>(
                        initialValue: d.schedule,
                        decoration: const InputDecoration(labelText: 'Schedule', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'Schedule H', child: Text('Schedule H')),
                          DropdownMenuItem(value: 'Schedule H1', child: Text('Schedule H1')),
                          DropdownMenuItem(value: 'Schedule X', child: Text('Schedule X')),
                          DropdownMenuItem(value: 'OTC', child: Text('OTC')),
                        ],
                        onChanged: (v) { if (v != null) setState(() => d.schedule = v); },
                      ),
                    ),
                    SizedBox(
                      width: 260,
                      child: TextField(
                        controller: d.indicationCtrl,
                        decoration: InputDecoration(
                          labelText: 'Clinical Indication',
                          isDense: true,
                          suffixIcon: VoiceMicButton(
                            tooltip: 'Dictate Indication',
                            onResult: (txt) => setState(() => d.indicationCtrl.text = txt),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 140, child: TextField(controller: d.batchCtrl, decoration: const InputDecoration(labelText: 'Batch # (opt)', isDense: true))),
                    SizedBox(width: 110, child: TextField(controller: d.unitsCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Units', isDense: true))),
                    SizedBox(width: 140, child: TextField(controller: d.expiryCtrl, decoration: const InputDecoration(labelText: 'Expiry YYYY-MM-DD', isDense: true))),
                    SizedBox(
                      width: 190,
                      child: DropdownButtonFormField<String>(
                        initialValue: d.storage,
                        decoration: const InputDecoration(labelText: 'Storage', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'Ambient (15-25°C)', child: Text('Ambient (15-25°C)')),
                          DropdownMenuItem(value: 'Cold Chain (2-8°C)', child: Text('Cold Chain (2-8°C)')),
                          DropdownMenuItem(value: 'Schedule X Vault', child: Text('Schedule X Vault')),
                        ],
                        onChanged: (v) { if (v != null) setState(() => d.storage = v); },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildBulkMode() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Paste CSV (sku, name, composition, track, schedule, indication, units, expiry_date, storage) or JSON array:',
            style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _bulkCtrl,
            maxLines: 7,
            decoration: const InputDecoration(
              hintText: 'RX-101, CardioShield, Atorvastatin 10mg, Rx, Schedule H, Hyperlipidemia, 200, 2028-05-30, Ambient (15-25°C)',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReportCard(Map<String, dynamic> r) {
    final verdict = r['verdict']?.toString() ?? 'Approved';
    final score = r['scrutiny_score'] ?? 0;
    final Color borderColor = verdict == 'Blocked'
        ? PharmaLeadColors.hotCritical
        : (verdict == 'Approved_With_Warnings'
            ? PharmaLeadColors.warmWarning
            : PharmaLeadColors.compliantGreen);

    final layers = Map<String, dynamic>.from((r['layers'] as Map?) ?? {});
    final blocks = (r['blocks'] as List?) ?? [];
    final warnings = (r['warnings'] as List?) ?? [];

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      borderColor: borderColor.withValues(alpha: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusBadge(label: verdict.replaceAll('_', ' ')),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${r['name'] ?? ''} (${r['sku'] ?? ''}) · Score: $score/100',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
              ),
              VoiceSpeakButton(text: r['voice_summary']?.toString() ?? ''),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: layers.entries.map((e) {
              final st = (e.value as Map)['status']?.toString() ?? 'pass';
              return Chip(
                label: Text('${e.key}: ${st.toUpperCase()}', style: const TextStyle(fontSize: 11)),
                backgroundColor: (st == 'block'
                        ? PharmaLeadColors.hotCritical
                        : (st == 'warn' ? PharmaLeadColors.warmWarning : PharmaLeadColors.compliantGreen))
                    .withValues(alpha: 0.15),
              );
            }).toList(),
          ),
          if (blocks.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...blocks.map((b) => Text('• BLOCK: $b', style: const TextStyle(color: PharmaLeadColors.hotCritical, fontSize: 12))),
          ],
          if (warnings.isNotEmpty) ...[
            const SizedBox(height: 4),
            ...warnings.map((w) => Text('• WARN: $w', style: const TextStyle(color: PharmaLeadColors.warmWarning, fontSize: 12))),
          ],
        ],
      ),
    );
  }
}
