import 'dart:convert' show utf8;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/doctor_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class DoctorSafetyMslView extends ConsumerStatefulWidget {
  const DoctorSafetyMslView({super.key});

  @override
  ConsumerState<DoctorSafetyMslView> createState() => _DoctorSafetyMslViewState();
}

class _DoctorSafetyMslViewState extends ConsumerState<DoctorSafetyMslView> {
  final TextEditingController _symptomsCtrl = TextEditingController();
  final TextEditingController _adrOtherMedCtrl = TextEditingController();
  final TextEditingController _adrNotesCtrl = TextEditingController();
  final TextEditingController _mslQuestionCtrl = TextEditingController();
  final TextEditingController _mslCaseNotesCtrl = TextEditingController();

  String? _adrProductId;
  String _adrSeverity = 'Moderate';
  String _adrAgeGroup = 'adult_18_64';
  bool _submittingAdr = false;
  String? _adrFeedback;

  String? _mslSkuCode;
  String _mslCategory = 'Renal / Hepatic Dosing';
  String? _attachedFilename;
  bool _submittingMsl = false;
  String? _mslFeedback;
  int? _lastPrefillNonce;

  static const _otherMedValue = '__OTHER__';

  static const _commonSideEffects = <String>[
    'Nausea / GI Upset',
    'Dizziness / Hypotension',
    'Skin Rash / Pruritus',
    'Myalgia / Fatigue',
    'Elevated Liver Enzymes',
  ];

  static const _mslCategories = <String>[
    'Renal / Hepatic Dosing',
    'Drug-Drug Interaction',
    'Pregnancy / Pediatric Safety',
    'Clinical Study Data',
  ];

  static const _cohorts = <String, String>{
    'pediatric_0_12': 'Child (0-12 yrs)',
    'adolescent_13_17': 'Teen (13-17 yrs)',
    'adult_18_64': 'Adult (18-64 yrs)',
    'geriatric_65_plus': 'Senior (65+ yrs)',
    'pregnancy': 'Pregnant',
  };

  void _consumePrefillIfAny(DoctorAppState state) {
    final pre = state.safetyPrefill;
    if (pre == null) return;
    final nonce = pre['_seedNonce'] as int?;
    if (nonce != null && nonce == _lastPrefillNonce) return;
    _lastPrefillNonce = nonce;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        if (pre['product_id'] != null) _adrProductId = pre['product_id'].toString();
        if (pre['age_group'] != null) _adrAgeGroup = pre['age_group'].toString();
        if (pre['adr_notes'] != null) _adrNotesCtrl.text = pre['adr_notes'].toString();
        if (pre['product_code'] != null) _mslSkuCode = pre['product_code'].toString();
        if (pre['question'] != null) _mslQuestionCtrl.text = pre['question'].toString();
        if (pre['case_notes'] != null) _mslCaseNotesCtrl.text = pre['case_notes'].toString();
      });
      ref.read(doctorAppProvider.notifier).clearSafetyPrefill();
    });
  }

  @override
  void dispose() {
    _symptomsCtrl.dispose();
    _adrOtherMedCtrl.dispose();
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

  Future<void> _submitAdr(DoctorAppState state) async {
    if (_symptomsCtrl.text.trim().isEmpty) {
      setState(() => _adrFeedback = 'Describe the observed adverse reaction symptoms first.');
      return;
    }
    setState(() {
      _submittingAdr = true;
      _adrFeedback = null;
    });
    final isOther = _adrProductId == _otherMedValue;
    final product = isOther
        ? null
        : state.products.where((p) => p.id == _adrProductId).firstOrNull;
    final customMed = _adrOtherMedCtrl.text.trim();
    try {
      await ref.read(doctorAppProvider.notifier).submitAdrReport(
            productId: product?.id,
            productName: isOther ? (customMed.isNotEmpty ? customMed : 'Unlisted Medicine') : product?.name,
            reportedSymptoms: _symptomsCtrl.text.trim(),
            severity: _adrSeverity,
            patientAgeGroup: _adrAgeGroup,
            caseNotes: _adrNotesCtrl.text.trim(),
          );
      _symptomsCtrl.clear();
      _adrOtherMedCtrl.clear();
      _adrNotesCtrl.clear();
      if (mounted) {
        setState(() {
          _adrFeedback = (_adrSeverity == 'Severe' || _adrSeverity == 'Life-Threatening')
              ? 'Urgent side-effect report logged and immediately escalated to Medical Affairs.'
              : 'Pharmacovigilance ADR report persisted cleanly.';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _adrFeedback = 'Failed to submit ADR: $e');
    } finally {
      if (mounted) setState(() => _submittingAdr = false);
    }
  }

  Future<void> _submitMsl(DoctorAppState state) async {
    if (_mslQuestionCtrl.text.trim().isEmpty) {
      setState(() => _mslFeedback = 'Enter your scientific inquiry before routing.');
      return;
    }
    setState(() {
      _submittingMsl = true;
      _mslFeedback = null;
    });
    try {
      final res = await ref.read(doctorAppProvider.notifier).submitMslQuestion(
            productCode: _mslSkuCode,
            doctorQuestion: '[$_mslCategory] ${_mslQuestionCtrl.text.trim()}',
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
    final state = ref.watch(doctorAppProvider);
    _consumePrefillIfAny(state);
    final products = state.products;
    final adrs = ((state.safetyEvents['adrs'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final inquiries = state.doctorMslInquiries.isNotEmpty
        ? state.doctorMslInquiries
        : ((state.safetyEvents['medical_inquiries'] as List?) ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();

    final selectedProdId = _adrProductId == _otherMedValue
        ? _otherMedValue
        : ((_adrProductId != null && products.any((p) => p.id == _adrProductId))
            ? _adrProductId
            : (products.isNotEmpty ? products.first.id : _otherMedValue));
    final selectedSku = (_mslSkuCode != null && products.any((p) => p.skuCode == _mslSkuCode))
        ? _mslSkuCode
        : (products.isNotEmpty ? products.first.skuCode : null);

    return RefreshIndicator(
      onRefresh: () => ref.read(doctorAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderColor: PharmaLeadColors.signalOrange.withValues(alpha: 0.45),
            child: const SectionHeader(
              icon: Icons.health_and_safety_outlined,
              title: 'Side Effects & Medical Q&A',
              subtitle:
                  'How this works: Report any unexpected patient reaction to our safety team for immediate review, or ask our medical specialists about dosing, safety, and research data.',
              accentColor: PharmaLeadColors.signalOrange,
            ),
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
              return Column(children: [adrCard, const SizedBox(height: 16), mslCard]);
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
            const GlassCard(
              child: Text(
                'No adverse events or MSL inquiries logged in this clinical workspace yet.',
                style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
            )
          else ...[
            ...adrs.map(
              (a) => GlassCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                borderColor: a['severity'] == 'Severe'
                    ? PharmaLeadColors.hotCritical.withValues(alpha: 0.6)
                    : PharmaLeadColors.hairlineBorder,
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: a['severity'] == 'Severe'
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.warmWarning,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '[ADR · ${a['severity']}] ${a['reported_symptoms']}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    StatusBadge(
                      label: a['status']?.toString() ?? 'Open',
                      color: a['severity'] == 'Severe'
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.warmWarning,
                    ),
                  ],
                ),
              ),
            ),
            ...inquiries.map(
              (m) => GlassCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.4),
                child: Row(
                  children: [
                    const Icon(Icons.biotech_outlined, color: PharmaLeadColors.infoSky, size: 18),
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
                              style: const TextStyle(
                                fontSize: 10,
                                color: PharmaLeadColors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    StatusBadge(
                      label: m['status']?.toString() ?? 'Routed_To_MSL',
                      color: PharmaLeadColors.infoSky,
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

  Widget _buildAdrCard(DoctorAppState state, String? selectedProdId) {
    final products = state.products;
    return GlassCard(
      borderColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            icon: Icons.report_problem_outlined,
            title: 'Report a Patient Side Effect',
            subtitle: 'Severe reports are sent immediately to our safety team.',
            accentColor: PharmaLeadColors.hotCritical,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: selectedProdId,
            decoration: const InputDecoration(
              labelText: 'Suspected Medicine',
              isDense: true,
            ),
            items: [
              ...products.map(
                (p) => DropdownMenuItem(value: p.id, child: Text('${p.name} (${p.skuCode})')),
              ),
              const DropdownMenuItem(
                value: _otherMedValue,
                child: Text('Other / Unlisted Medicine'),
              ),
            ],
            onChanged: (v) => setState(() => _adrProductId = v),
          ),
          if (selectedProdId == _otherMedValue) ...[
            const SizedBox(height: 10),
            TextField(
              controller: _adrOtherMedCtrl,
              decoration: const InputDecoration(
                labelText: 'Unlisted Suspected Medicine Name',
                hintText: 'e.g. Generic antibiotic or outside prescription',
                isDense: true,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _adrSeverity,
                  decoration: const InputDecoration(
                    labelText: 'Severity',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'Mild', child: Text('Mild')),
                    DropdownMenuItem(value: 'Moderate', child: Text('Moderate')),
                    DropdownMenuItem(value: 'Severe', child: Text('Severe')),
                    DropdownMenuItem(
                      value: 'Life-Threatening',
                      child: Text('Life-Threatening'),
                    ),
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
                  initialValue: _cohorts.containsKey(_adrAgeGroup) ? _adrAgeGroup : 'adult_18_64',
                  decoration: const InputDecoration(
                    labelText: 'Patient Cohort',
                    isDense: true,
                  ),
                  items: _cohorts.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _adrAgeGroup = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Common Side-Effect Quick-Add',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: PharmaLeadColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _commonSideEffects
                .map(
                  (se) => ActionChip(
                    label: Text('+ $se', style: const TextStyle(fontSize: 11)),
                    onPressed: () {
                      final cur = _symptomsCtrl.text.trim();
                      setState(() {
                        if (cur.isEmpty) {
                          _symptomsCtrl.text = se;
                        } else if (!cur.contains(se)) {
                          _symptomsCtrl.text = '$cur, $se';
                        }
                      });
                    },
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _symptomsCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Describe Side Effect Symptoms',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _adrNotesCtrl,
            decoration: const InputDecoration(
              labelText: 'Other medicines the patient is currently taking',
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: PharmaLeadColors.hotCritical),
            onPressed: _submittingAdr ? null : () => _submitAdr(state),
            icon: const Icon(Icons.report_problem_outlined, size: 18),
            label: Text(_submittingAdr ? 'Submitting Report...' : 'Submit Side-Effect Report'),
          ),
          if (_adrFeedback != null) ...[
            const SizedBox(height: 8),
            Text(
              _adrFeedback!,
              style: const TextStyle(fontSize: 12, color: PharmaLeadColors.hotCritical),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMslCard(DoctorAppState state, String? selectedSku) {
    final products = state.products;
    return GlassCard(
      borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            icon: Icons.science_outlined,
            title: 'Ask Our Medical Research Team',
            subtitle: 'Get evidence-based answers on dosing, pregnancy, or organ function.',
            accentColor: PharmaLeadColors.infoSky,
          ),
          const SizedBox(height: 12),
          if (products.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: selectedSku,
              decoration: const InputDecoration(
                labelText: 'Medicine / Product Topic',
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
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _mslCategory,
            decoration: const InputDecoration(
              labelText: 'Medical Question Category',
              isDense: true,
            ),
            items: _mslCategories
                .map((cat) => DropdownMenuItem(value: cat, child: Text(cat)))
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _mslCategory = v);
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _mslQuestionCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Your Clinical or Dosing Question',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _mslCaseNotesCtrl,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Patient details (do not include patient name)',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _attachLocalCaseFile,
                icon: const Icon(Icons.attach_file, size: 16),
                label: const Text('Attach Anonymized Notes (.txt/.csv)'),
              ),
              const SizedBox(width: 8),
              if (_attachedFilename != null)
                Expanded(
                  child: Text(
                    _attachedFilename!,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: PharmaLeadColors.clinicalTealBright,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _submittingMsl ? null : () => _submitMsl(state),
            icon: const Icon(Icons.send_outlined, size: 18),
            label: Text(_submittingMsl ? 'Sending Question...' : 'Send Question to Medical Team'),
          ),
          if (_mslFeedback != null) ...[
            const SizedBox(height: 8),
            Text(
              _mslFeedback!,
              style: const TextStyle(fontSize: 12, color: PharmaLeadColors.infoSky),
            ),
          ],
        ],
      ),
    );
  }
}
