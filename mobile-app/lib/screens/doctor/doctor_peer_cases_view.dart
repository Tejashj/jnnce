import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../widgets/clinical_peer_card.dart';

class DoctorPeerCasesView extends ConsumerStatefulWidget {
  const DoctorPeerCasesView({super.key});

  @override
  ConsumerState<DoctorPeerCasesView> createState() => _DoctorPeerCasesViewState();
}

class _DoctorPeerCasesViewState extends ConsumerState<DoctorPeerCasesView> {
  final TextEditingController _caseSummaryCtrl = TextEditingController();
  final TextEditingController _flagsCtrl = TextEditingController();
  final TextEditingController _outcomeCtrl = TextEditingController();
  final TextEditingController _customSkuCtrl = TextEditingController();

  String? _selectedSkuCode;
  String _ageGroup = 'adult_18_64';
  bool _submittingCase = false;
  String? _caseFeedback;
  bool _caseError = false;

  static const _ageOptions = <String, String>{
    'pediatric_0_12': 'Pediatric (0-12y)',
    'adolescent_13_17': 'Adolescent (13-17y)',
    'adult_18_64': 'Adult (18-64y)',
    'geriatric_65_plus': 'Geriatric (65+)',
    'pregnancy': 'Pregnancy Cohort',
  };

  @override
  void dispose() {
    _caseSummaryCtrl.dispose();
    _flagsCtrl.dispose();
    _outcomeCtrl.dispose();
    _customSkuCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitPeerCase(FieldAppState state) async {
    final summary = _caseSummaryCtrl.text.trim();
    final sku = (_selectedSkuCode != null && _selectedSkuCode!.isNotEmpty)
        ? _selectedSkuCode!
        : _customSkuCtrl.text.trim();

    if (summary.isEmpty || sku.isEmpty) {
      setState(() {
        _caseError = true;
        _caseFeedback = 'Clinical summary and prescribed product SKU are required.';
      });
      return;
    }

    final flags = _flagsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    setState(() {
      _submittingCase = true;
      _caseFeedback = null;
      _caseError = false;
    });

    try {
      await ref.read(fieldAppProvider.notifier).logClinicalCase({
        if (state.doctorId.isNotEmpty) 'doctor_id': state.doctorId,
        'doctor_name':
            state.doctorName.isNotEmpty ? state.doctorName : (state.adminEmail ?? 'Clinician'),
        'doctor_seniority':
            state.doctorSeniority.isNotEmpty ? state.doctorSeniority : 'Consultant',
        'hospital_name': state.doctorHospital.isNotEmpty
            ? state.doctorHospital
            : (state.activeOrgName.isNotEmpty ? state.activeOrgName : 'Clinical Centre'),
        'specialty':
            state.doctorSpecialty.isNotEmpty ? state.doctorSpecialty : 'Internal Medicine',
        'case_summary': summary,
        'peculiar_flags': flags,
        'prescribed_product_code': sku,
        'patient_age_group': _ageGroup,
        if (_outcomeCtrl.text.trim().isNotEmpty) 'outcome_notes': _outcomeCtrl.text.trim(),
      });
      _caseSummaryCtrl.clear();
      _flagsCtrl.clear();
      _outcomeCtrl.clear();
      if (mounted) {
        setState(() {
          _caseError = false;
          _caseFeedback =
              'Verified clinical case published to institutional KOL peer knowledge graph.';
        });
      }
    } on DioException catch (e) {
      final detail = e.response?.data is Map ? e.response!.data['detail'] : null;
      String msg = e.message ?? e.toString();
      if (detail is Map && detail['message'] != null) {
        msg = '${detail['regulation'] ?? 'Safety Block'}: ${detail['message']}';
      } else if (detail != null) {
        msg = detail.toString();
      }
      if (mounted) {
        setState(() {
          _caseError = true;
          _caseFeedback = msg;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _caseError = true;
          _caseFeedback = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _submittingCase = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final products = state.products;
    final cases = state.clinicalCases;

    final activeSku = (_selectedSkuCode != null &&
            products.any((p) => p.skuCode == _selectedSkuCode))
        ? _selectedSkuCode
        : (products.isNotEmpty ? products.first.skuCode : null);

    return RefreshIndicator(
      onRefresh: () => ref.read(fieldAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Peer-to-Peer Peculiar Clinical Cases',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Senior KOLs log complex comorbidities & treatment outcomes; Junior Residents query safety-verified peer protocols.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => ref.read(fieldAppProvider.notifier).refreshData(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Sync Cases'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClinicalPeerCard(
            initialHospital: state.doctorHospital,
            initialSpecialty: state.doctorSpecialty,
          ),
          const SizedBox(height: 18),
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
                  'LOG PECULIAR CASE & PRESCRIPTION PROTOCOL (${state.doctorSeniority.isNotEmpty ? state.doctorSeniority : 'Clinician'})',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF14B8A6),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 280,
                      child: products.isNotEmpty
                          ? DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: activeSku,
                              decoration: const InputDecoration(
                                labelText: 'Prescribed Formulary Product',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: products
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p.skuCode,
                                      child: Text('${p.name} (${p.skuCode})'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) => setState(() => _selectedSkuCode = v),
                            )
                          : TextField(
                              controller: _customSkuCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Prescribed Product SKU',
                                hintText: 'e.g. RX-CARD-10',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                    ),
                    SizedBox(
                      width: 220,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _ageGroup,
                        decoration: const InputDecoration(
                          labelText: 'Patient Age Cohort',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _ageOptions.entries
                            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _ageGroup = v);
                        },
                      ),
                    ),
                    SizedBox(
                      width: 280,
                      child: TextField(
                        controller: _flagsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Peculiar Clinical Flags (comma-separated)',
                          hintText: 'e.g. CKD Stage 4, Sulfa Allergy',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _caseSummaryCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Anonymized Clinical Case Presentation & Rationale',
                    hintText:
                        'Describe comorbidities, atypical presentation, dosage adjustment, and contraindication screening...',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _outcomeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Observed Clinical Outcome Notes (Optional)',
                    hintText: 'e.g. EF stabilized at 48%, creatinine baseline preserved at day 14',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: _submittingCase ? null : () => _submitPeerCase(state),
                  icon: const Icon(Icons.publish, size: 18),
                  label: Text(
                    _submittingCase
                        ? 'Validating Safety & Publishing...'
                        : 'Publish Peer Protocol Case',
                  ),
                ),
                if (_caseFeedback != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: _caseError ? const Color(0xFF2B121B) : const Color(0xFF0F2623),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _caseError ? const Color(0xFFFB7185) : const Color(0xFF14B8A6),
                      ),
                    ),
                    child: Text(
                      _caseFeedback!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _caseError ? const Color(0xFFFECDD3) : const Color(0xFF99F6E4),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            'INSTITUTIONAL RECORDED CASES (${cases.length})',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 10),
          if (cases.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: const Text(
                'No clinical peer cases logged in this workspace yet. Publish a case above to build the Senior-to-Junior case graph.',
                style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            )
          else
            ...cases.map((c) {
              final flagsRaw = c['peculiar_flags'];
              final flagsText = flagsRaw is List
                  ? flagsRaw.join(' · ')
                  : (flagsRaw?.toString() ?? '');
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
                      children: [
                        Expanded(
                          child: Text(
                            '${c['doctor_name'] ?? 'Clinician'} (${c['doctor_seniority'] ?? ''}) · ${c['hospital_name'] ?? ''}',
                            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                          ),
                        ),
                        Chip(
                          label: Text(
                            c['prescribed_product_code']?.toString() ?? 'SKU',
                            style: const TextStyle(fontSize: 11),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${c['specialty'] ?? ''} · Age Cohort: ${c['patient_age_group'] ?? ''}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8)),
                    ),
                    if (flagsText.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Peculiar Flags: $flagsText',
                        style: const TextStyle(fontSize: 11, color: Color(0xFFFBBF24)),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      c['case_summary']?.toString() ?? '',
                      style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
                    ),
                    if (c['outcome_notes'] != null &&
                        c['outcome_notes'].toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Outcome: ${c['outcome_notes']}',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF2DD4BF)),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
