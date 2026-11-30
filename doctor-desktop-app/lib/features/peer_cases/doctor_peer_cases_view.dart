import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/doctor_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class DoctorPeerCasesView extends ConsumerStatefulWidget {
  const DoctorPeerCasesView({super.key});

  @override
  ConsumerState<DoctorPeerCasesView> createState() => _DoctorPeerCasesViewState();
}

class _DoctorPeerCasesViewState extends ConsumerState<DoctorPeerCasesView> {
  final TextEditingController _queryHospitalCtrl = TextEditingController();
  final TextEditingController _querySpecialtyCtrl = TextEditingController();
  final TextEditingController _queryCaseCtrl = TextEditingController();
  String _queryAgeGroup = 'geriatric_65_plus';
  bool _loadingQuery = false;
  String? _queryError;

  final TextEditingController _caseSummaryCtrl = TextEditingController();
  final TextEditingController _flagsCtrl = TextEditingController();
  final TextEditingController _outcomeCtrl = TextEditingController();
  final TextEditingController _customSkuCtrl = TextEditingController();
  String? _selectedSkuCode;
  String _caseAgeGroup = 'adult_18_64';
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
  void initState() {
    super.initState();
    final state = ref.read(doctorAppProvider);
    _queryHospitalCtrl.text = state.doctorHospital;
    _querySpecialtyCtrl.text = state.doctorSpecialty;
  }

  @override
  void dispose() {
    _queryHospitalCtrl.dispose();
    _querySpecialtyCtrl.dispose();
    _queryCaseCtrl.dispose();
    _caseSummaryCtrl.dispose();
    _flagsCtrl.dispose();
    _outcomeCtrl.dispose();
    _customSkuCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchRecommendations() async {
    setState(() {
      _loadingQuery = true;
      _queryError = null;
    });
    try {
      await ref.read(doctorAppProvider.notifier).recommendForJuniorCase(
            juniorHospital: _queryHospitalCtrl.text.trim(),
            specialty: _querySpecialtyCtrl.text.trim(),
            patientAgeGroup: _queryAgeGroup,
            caseDescription: _queryCaseCtrl.text.trim(),
          );
    } catch (e) {
      if (mounted) {
        setState(() => _queryError = 'Recommendation error: $e');
      }
    } finally {
      if (mounted) setState(() => _loadingQuery = false);
    }
  }

  Future<void> _submitPeerCase(DoctorAppState state) async {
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
      await ref.read(doctorAppProvider.notifier).logClinicalCase({
        if (state.doctorId.isNotEmpty) 'doctor_id': state.doctorId,
        'doctor_name':
            state.doctorName.isNotEmpty ? state.doctorName : (state.email ?? 'Clinician'),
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
        'patient_age_group': _caseAgeGroup,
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
      var msg = e.message ?? e.toString();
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
    final state = ref.watch(doctorAppProvider);
    final products = state.products;
    final cases = state.clinicalCases;
    final result = state.peerRecommendationResult;
    final recs = (result?['recommendations'] as List?) ?? [];

    final activeSku = (_selectedSkuCode != null &&
            products.any((p) => p.skuCode == _selectedSkuCode))
        ? _selectedSkuCode
        : (products.isNotEmpty ? products.first.skuCode : null);

    return RefreshIndicator(
      onRefresh: () => ref.read(doctorAppProvider.notifier).refreshData(),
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
                      'Senior KOLs log complex comorbidities & outcomes; Junior Doctors query safety-verified XAI treatment recommendations.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => ref.read(doctorAppProvider.notifier).refreshData(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Sync Cases'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          GlassCard(
            borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.45),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  icon: Icons.psychology_outlined,
                  title: 'Junior Peculiar-Case Treatment Lookup',
                  subtitle: 'TF-IDF + NetworkX + Age-Group Safety Matrix',
                  accentColor: PharmaLeadColors.infoSky,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 220,
                      child: TextField(
                        controller: _queryHospitalCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Hospital / Centre',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 190,
                      child: TextField(
                        controller: _querySpecialtyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Specialty',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 210,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _queryAgeGroup,
                        decoration: const InputDecoration(
                          labelText: 'Patient Age Group',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        items: _ageOptions.entries
                            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _queryAgeGroup = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _queryCaseCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Peculiar Case Description / Comorbidities',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _loadingQuery ? null : _fetchRecommendations,
                  icon: const Icon(Icons.psychology_outlined, size: 18),
                  label: Text(
                    _loadingQuery
                        ? 'Matching Senior KOL Cases...'
                        : 'Recommend Verified Treatment',
                  ),
                ),
                if (_queryError != null) ...[
                  const SizedBox(height: 8),
                  Text(_queryError!, style: const TextStyle(color: Color(0xFFFB7185), fontSize: 12)),
                ],
                if (result != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Matched ${recs.length} Safety-Verified Protocol(s) · Filtered Unsafe: ${result['filtered_unsafe_count'] ?? 0}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                      if (result['retrieval_mode'] != null)
                        StatusBadge(
                          label: 'RAG: ${result['retrieval_mode']}',
                          color: PharmaLeadColors.infoSky,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...recs.map((raw) {
                    final r = Map<String, dynamic>.from(raw as Map);
                    final rerank = (r['rerank_confidence'] as num?)?.toDouble();
                    final dense = (r['dense_score'] as num?)?.toDouble();
                    return GlassCard(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${r['product_name']} (${r['prescribed_product_code']})',
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                ),
                              ),
                              if (rerank != null) ...[
                                StatusBadge(
                                  label:
                                      'RRF ${(rerank * 100).toStringAsFixed(0)}%${dense != null ? ' · Dense ${(dense * 100).toStringAsFixed(0)}%' : ''}',
                                  color: PharmaLeadColors.infoSky,
                                ),
                                const SizedBox(width: 6),
                              ],
                              StatusBadge(
                                label: '${r['case_similarity_pct']}% Match · SAFE',
                                color: PharmaLeadColors.clinicalTealBright,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${r['senior_kol_name']} · ${r['hospital_link']}',
                            style: const TextStyle(fontSize: 11, color: PharmaLeadColors.infoSky),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            r['clinical_rationale']?.toString() ?? '',
                            style: const TextStyle(
                              fontSize: 11,
                              color: PharmaLeadColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          GlassCard(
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
                        initialValue: _caseAgeGroup,
                        decoration: const InputDecoration(
                          labelText: 'Patient Age Cohort',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: _ageOptions.entries
                            .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _caseAgeGroup = v);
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
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _outcomeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Observed Clinical Outcome Notes (Optional)',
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
                      color: (_caseError
                              ? PharmaLeadColors.hotCritical
                              : PharmaLeadColors.clinicalTeal)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _caseError
                            ? PharmaLeadColors.hotCritical
                            : PharmaLeadColors.clinicalTeal,
                      ),
                    ),
                    child: Text(
                      _caseFeedback!,
                      style: TextStyle(
                        fontSize: 12,
                        color: _caseError
                            ? PharmaLeadColors.hotCritical
                            : PharmaLeadColors.clinicalTealBright,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          SectionHeader(
            icon: Icons.library_books_outlined,
            title: 'INSTITUTIONAL RECORDED CASES (${cases.length})',
            accentColor: PharmaLeadColors.textSecondary,
          ),
          const SizedBox(height: 10),
          if (cases.isEmpty)
            const GlassCard(
              padding: EdgeInsets.all(20),
              child: Text(
                'No clinical peer cases logged in this workspace yet.',
                style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
            )
          else
            ...cases.map((c) {
              final flagsRaw = c['peculiar_flags'];
              final flagsText = flagsRaw is List
                  ? flagsRaw.join(' · ')
                  : (flagsRaw?.toString() ?? '');
              return GlassCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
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
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: c['prescribed_product_code']?.toString() ?? 'SKU',
                          color: PharmaLeadColors.clinicalTealBright,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${c['specialty'] ?? ''} · Age Cohort: ${c['patient_age_group'] ?? ''}',
                      style: const TextStyle(fontSize: 11, color: PharmaLeadColors.infoSky),
                    ),
                    if (flagsText.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Peculiar Flags: $flagsText',
                        style: const TextStyle(fontSize: 11, color: PharmaLeadColors.warmWarning),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Text(
                      c['case_summary']?.toString() ?? '',
                      style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textPrimary),
                    ),
                    if (c['outcome_notes'] != null &&
                        c['outcome_notes'].toString().trim().isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Outcome: ${c['outcome_notes']}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: PharmaLeadColors.clinicalTealBright,
                        ),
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
