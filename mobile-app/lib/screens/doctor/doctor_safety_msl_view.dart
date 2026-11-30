import 'dart:convert' show utf8;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

class DoctorSafetyMslView extends ConsumerStatefulWidget {
  const DoctorSafetyMslView({super.key});

  @override
  ConsumerState<DoctorSafetyMslView> createState() => _DoctorSafetyMslViewState();
}

class _DoctorSafetyMslViewState extends ConsumerState<DoctorSafetyMslView> {
  final TextEditingController _symptomsCtrl = TextEditingController();
  final TextEditingController _adrNotesCtrl = TextEditingController();
  final TextEditingController _mslQuestionCtrl = TextEditingController();
  final TextEditingController _mslCaseNotesCtrl = TextEditingController();

  String? _adrProductId;
  String _adrSeverity = 'Moderate';
  String _adrAgeGroup = 'adult_18_64';
  bool _submittingAdr = false;
  String? _adrFeedback;

  String? _mslSkuCode;
  String? _attachedFilename;
  bool _submittingMsl = false;
  String? _mslFeedback;

  @override
  void dispose() {
    _symptomsCtrl.dispose();
    _adrNotesCtrl.dispose();
    _mslQuestionCtrl.dispose();
    _mslCaseNotesCtrl.dispose();
    super.dispose();
  }

  Future<void> _attachLocalCaseFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'csv', 'md', 'log'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final picked = res.files.single;
    final bytes = picked.bytes;
    if (bytes == null) {
      setState(() => _attachedFilename = picked.name);
      return;
    }
    final decoded = utf8.decode(bytes, allowMalformed: true).trim();
    setState(() {
      _attachedFilename = picked.name;
      if (decoded.isNotEmpty) {
        final snippet = decoded.length > 1000 ? decoded.substring(0, 1000) : decoded;
        _mslCaseNotesCtrl.text = _mslCaseNotesCtrl.text.trim().isEmpty
            ? snippet
            : '${_mslCaseNotesCtrl.text.trim()}\n\n$snippet';
      }
    });
  }

  Future<void> _submitAdr(FieldAppState state) async {
    if (_symptomsCtrl.text.trim().isEmpty) {
      setState(() => _adrFeedback = 'Describe the observed adverse reaction symptoms first.');
      return;
    }
    setState(() {
      _submittingAdr = true;
      _adrFeedback = null;
    });
    final product = state.products
        .where((p) => p.id == _adrProductId)
        .firstOrNull;
    try {
      await ref.read(fieldAppProvider.notifier).submitDoctorAdrReport(
            productId: product?.id,
            productName: product?.name,
            reportedSymptoms: _symptomsCtrl.text.trim(),
            severity: _adrSeverity,
            patientAgeGroup: _adrAgeGroup,
            caseNotes: _adrNotesCtrl.text.trim(),
          );
      _symptomsCtrl.clear();
      _adrNotesCtrl.clear();
      if (mounted) {
        setState(() {
          _adrFeedback = _adrSeverity == 'Severe'
              ? 'Severe ADR logged and immediately escalated to Medical Affairs.'
              : 'Pharmacovigilance ADR report persisted cleanly.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _adrFeedback = 'Failed to submit ADR: $e');
    } finally {
      if (mounted) setState(() => _submittingAdr = false);
    }
  }

  Future<void> _submitMsl(FieldAppState state) async {
    if (_mslQuestionCtrl.text.trim().isEmpty) {
      setState(() => _mslFeedback = 'Enter your scientific / clinical inquiry before routing.');
      return;
    }
    setState(() {
      _submittingMsl = true;
      _mslFeedback = null;
    });
    try {
      final res = await ref.read(fieldAppProvider.notifier).submitDoctorMslQuestion(
            productCode: _mslSkuCode,
            doctorQuestion: _mslQuestionCtrl.text.trim(),
            anonymizedCaseNotes: _mslCaseNotesCtrl.text.trim(),
            attachmentFilename: _attachedFilename,
          );
      _mslQuestionCtrl.clear();
      _mslCaseNotesCtrl.clear();
      if (mounted) {
        setState(() {
          _attachedFilename = null;
          _mslFeedback =
              'Routed to Medical Science Liaison (SLA: ${res['msl_sla_hours'] ?? 4}h response).';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _mslFeedback = 'Failed to submit inquiry: $e');
    } finally {
      if (mounted) setState(() => _submittingMsl = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final products = state.products;
    final adrs = ((state.safetyEvents['adrs'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final rawInquiries = state.doctorMslInquiries.isNotEmpty
        ? state.doctorMslInquiries
        : ((state.safetyEvents['medical_inquiries'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    final inquiries = rawInquiries;

    final selectedProdId = (_adrProductId != null && products.any((p) => p.id == _adrProductId))
        ? _adrProductId
        : (products.isNotEmpty ? products.first.id : null);
    final selectedSku = (_mslSkuCode != null && products.any((p) => p.skuCode == _mslSkuCode))
        ? _mslSkuCode
        : (products.isNotEmpty ? products.first.skuCode : null);

    return RefreshIndicator(
      onRefresh: () => ref.read(fieldAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Pharmacovigilance ADR & Medical Science Liaison Desk',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Report adverse drug reactions with automatic Severe escalation, or route scientific / off-label clinical queries with local anonymized case notes directly to MSLs.',
            style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final sideBySide = constraints.maxWidth >= 900;
              final adrCard = _buildAdrCard(state, selectedProdId);
              final mslCard = _buildMslCard(state, selectedSku);
              if (sideBySide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: adrCard),
                    const SizedBox(width: 16),
                    Expanded(child: mslCard),
                  ],
                );
              }
              return Column(
                children: [
                  adrCard,
                  const SizedBox(height: 16),
                  mslCard,
                ],
              );
            },
          ),
          const SizedBox(height: 18),
          Text(
            'RECORDED SAFETY & MSL ACTIVITY (${adrs.length} ADRs · ${inquiries.length} MSL Inquiries)',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 8),
          if (adrs.isEmpty && inquiries.isEmpty)
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: const Text(
                'No adverse events or MSL inquiries logged in this clinical workspace yet.',
                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            )
          else ...[
            ...adrs.map(
              (a) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D131E),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: a['severity'] == 'Severe'
                        ? const Color(0xFFFB7185)
                        : const Color(0xFF1F2A3C),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: a['severity'] == 'Severe'
                          ? const Color(0xFFFB7185)
                          : const Color(0xFFFBBF24),
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '[ADR · ${a['severity']}] ${a['reported_symptoms']}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Text(
                      a['status']?.toString() ?? 'Open',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
            ),
            ...inquiries.map(
              (m) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0D131E),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.biotech_outlined, color: Color(0xFF38BDF8), size: 18),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m['product_code'] != null &&
                                    m['product_code'].toString().isNotEmpty
                                ? '[MSL · ${m['product_code']}] ${m['doctor_question']}'
                                : '[MSL Inquiry] ${m['doctor_question']}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (m['attachment_filename'] != null &&
                              m['attachment_filename'].toString().isNotEmpty)
                            Text(
                              'Attachment: ${m['attachment_filename']}',
                              style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      m['status']?.toString() ?? 'Routed_To_MSL',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAdrCard(FieldAppState state, String? selectedProdId) {
    final products = state.products;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D131E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFB7185).withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PHARMACOVIGILANCE ADR REPORT',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFFB7185)),
          ),
          const SizedBox(height: 12),
          if (products.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: selectedProdId,
              decoration: const InputDecoration(
                labelText: 'Suspect Product',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: products
                  .map((p) => DropdownMenuItem(value: p.id, child: Text('${p.name} (${p.skuCode})')))
                  .toList(),
              onChanged: (v) => setState(() => _adrProductId = v),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _adrSeverity,
                  decoration: const InputDecoration(
                    labelText: 'Severity',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Mild', child: Text('Mild')),
                    DropdownMenuItem(value: 'Moderate', child: Text('Moderate')),
                    DropdownMenuItem(value: 'Severe', child: Text('Severe (Escalate)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _adrSeverity = v);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _adrAgeGroup,
                  decoration: const InputDecoration(
                    labelText: 'Cohort',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'pediatric_0_12', child: Text('Pediatric')),
                    DropdownMenuItem(value: 'adult_18_64', child: Text('Adult')),
                    DropdownMenuItem(value: 'geriatric_65_plus', child: Text('Geriatric')),
                    DropdownMenuItem(value: 'pregnancy', child: Text('Pregnancy')),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _adrAgeGroup = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _symptomsCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Observed Adverse Reaction Symptoms',
              hintText: 'e.g. Acute myalgia, transaminase elevation 4x ULN',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _adrNotesCtrl,
            decoration: const InputDecoration(
              labelText: 'Concomitant Medications / De-challenge Notes',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFBE123C)),
            onPressed: _submittingAdr ? null : () => _submitAdr(state),
            icon: const Icon(Icons.report_problem_outlined, size: 18),
            label: Text(_submittingAdr ? 'Reporting ADR...' : 'Submit Pharmacovigilance ADR'),
          ),
          if (_adrFeedback != null) ...[
            const SizedBox(height: 8),
            Text(_adrFeedback!, style: const TextStyle(fontSize: 12, color: Color(0xFFFDA4AF))),
          ],
        ],
      ),
    );
  }

  Widget _buildMslCard(FieldAppState state, String? selectedSku) {
    final products = state.products;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D131E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MEDICAL SCIENCE LIAISON (MSL) INQUIRY',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF38BDF8)),
          ),
          const SizedBox(height: 12),
          if (products.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: selectedSku,
              decoration: const InputDecoration(
                labelText: 'Molecule / SKU Context',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              items: products
                  .map(
                    (p) => DropdownMenuItem(value: p.skuCode, child: Text('${p.name} (${p.skuCode})')),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _mslSkuCode = v),
            ),
            const SizedBox(height: 10),
          ],
          TextField(
            controller: _mslQuestionCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Scientific / Clinical Question for MSL',
              hintText: 'e.g. Renal dosing pharmacokinetics at CrCl < 25 mL/min?',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _mslCaseNotesCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Anonymized Case Summary (optional)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _attachLocalCaseFile,
                icon: const Icon(Icons.attach_file, size: 16),
                label: const Text('Attach Anonymized .txt/.csv'),
              ),
              const SizedBox(width: 8),
              if (_attachedFilename != null)
                Expanded(
                  child: Text(
                    _attachedFilename!,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Color(0xFF5EEAD4)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _submittingMsl ? null : () => _submitMsl(state),
            icon: const Icon(Icons.send_outlined, size: 18),
            label: Text(_submittingMsl ? 'Routing to MSL...' : 'Route Inquiry to Medical Affairs'),
          ),
          if (_mslFeedback != null) ...[
            const SizedBox(height: 8),
            Text(_mslFeedback!, style: const TextStyle(fontSize: 12, color: Color(0xFF7DD3FC))),
          ],
        ],
      ),
    );
  }
}
