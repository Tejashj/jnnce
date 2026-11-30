import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';

class ClinicalPeerCard extends ConsumerStatefulWidget {
  final String initialHospital;
  final String initialSpecialty;

  const ClinicalPeerCard({
    super.key,
    this.initialHospital = 'Manipal Hospital',
    this.initialSpecialty = 'Cardiology',
  });

  @override
  ConsumerState<ClinicalPeerCard> createState() => _ClinicalPeerCardState();
}

class _ClinicalPeerCardState extends ConsumerState<ClinicalPeerCard> {
  late final TextEditingController _hospitalCtrl;
  late final TextEditingController _specialtyCtrl;
  final TextEditingController _caseCtrl = TextEditingController(
    text: 'Elderly hypertensive patient with refractory angina and mild CKD failing standard beta-blocker.',
  );
  String _ageGroup = 'geriatric_65_plus';
  bool _loading = false;
  String? _statusMsg;

  static const _ageOptions = <String, String>{
    'pediatric_0_12': 'Pediatric (0-12y)',
    'adolescent_13_17': 'Adolescent (13-17y)',
    'adult_18_64': 'Adult (18-64y)',
    'geriatric_65_plus': 'Geriatric (65+)',
    'pregnancy': 'Pregnancy',
  };

  @override
  void initState() {
    super.initState();
    _hospitalCtrl = TextEditingController(text: widget.initialHospital);
    _specialtyCtrl = TextEditingController(text: widget.initialSpecialty);
  }

  @override
  void dispose() {
    _hospitalCtrl.dispose();
    _specialtyCtrl.dispose();
    _caseCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchRecommendations() async {
    setState(() {
      _loading = true;
      _statusMsg = null;
    });
    try {
      await ref.read(fieldAppProvider.notifier).recommendForJuniorCase(
            juniorHospital: _hospitalCtrl.text.trim(),
            specialty: _specialtyCtrl.text.trim(),
            patientAgeGroup: _ageGroup,
            caseDescription: _caseCtrl.text.trim(),
          );
    } catch (e) {
      if (mounted) {
        setState(() => _statusMsg = 'Recommendation error: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(fieldAppProvider).peerRecommendationResult;
    final recs = (result?['recommendations'] as List?) ?? [];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF0D131E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF38BDF8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'SENIOR KOL → JUNIOR PECULIAR-CASE TREATMENT RECOMMENDATIONS (TF-IDF + NETWORKX + AGE SAFETY)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFF38BDF8),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 210,
                child: TextField(
                  controller: _hospitalCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Junior Hospital',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SizedBox(
                width: 170,
                child: TextField(
                  controller: _specialtyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Specialty',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  initialValue: _ageGroup,
                  decoration: const InputDecoration(
                    labelText: 'Patient Age Group',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: _ageOptions.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _ageGroup = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _caseCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Peculiar Case Summary / Comorbidities',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: _loading ? null : _fetchRecommendations,
            icon: const Icon(Icons.psychology_outlined, size: 18),
            label: Text(_loading ? 'Matching Senior Cases...' : 'Recommend Verified Treatment'),
          ),
          if (_statusMsg != null) ...[
            const SizedBox(height: 8),
            Text(_statusMsg!, style: const TextStyle(color: Color(0xFFFB7185), fontSize: 12)),
          ],
          if (result != null) ...[
            const SizedBox(height: 12),
            Text(
              'Matched ${recs.length} Safety-Verified Protocol(s) · Filtered Unsafe: ${result['filtered_unsafe_count'] ?? 0}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 8),
            ...recs.map((raw) {
              final r = Map<String, dynamic>.from(raw as Map);
              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF141C2B),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFF14B8A6).withValues(alpha: 0.7)),
                ),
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF14B8A6).withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${r['case_similarity_pct']}% Match · SAFE',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF2DD4BF),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${r['senior_kol_name']} · ${r['hospital_link']}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF38BDF8)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r['clinical_rationale']?.toString() ?? '',
                      style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}
