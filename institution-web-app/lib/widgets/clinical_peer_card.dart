import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/institution_auth_provider.dart';
import '../theme/pharmalead_theme.dart';
import '../theme/pharmalead_widgets.dart';

class ClinicalPeerCard extends ConsumerStatefulWidget {
  final String initialHospital;
  final String initialSpecialty;

  const ClinicalPeerCard({
    super.key,
    this.initialHospital = '',
    this.initialSpecialty = '',
  });

  @override
  ConsumerState<ClinicalPeerCard> createState() => _ClinicalPeerCardState();
}

class _ClinicalPeerCardState extends ConsumerState<ClinicalPeerCard> {
  late final TextEditingController _hospitalCtrl;
  late final TextEditingController _specialtyCtrl;
  final TextEditingController _caseCtrl = TextEditingController();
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
      await ref.read(institutionAppProvider.notifier).recommendForJuniorCase(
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
    final p = context.palette;
    final result = ref.watch(institutionAppProvider).peerRecommendationResult;
    final recs = (result?['recommendations'] as List?) ?? [];

    return GlassCard(
      borderColor: p.infoSky.withValues(alpha: 0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            icon: Icons.psychology_outlined,
            title: 'SENIOR KOL → JUNIOR PECULIAR-CASE TREATMENT RECOMMENDATIONS (TF-IDF + NETWORKX + AGE SAFETY)',
            accentColor: p.infoSky,
          ),
          const SizedBox(height: 12),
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
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _ageGroup,
                  decoration: const InputDecoration(
                    labelText: 'Patient Age Group',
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
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _caseCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Peculiar Case Summary / Comorbidities',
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
            Text(_statusMsg!, style: TextStyle(color: p.hotCritical, fontSize: 12)),
          ],
          if (result != null) ...[
            const SizedBox(height: 12),
            Text(
              'Matched ${recs.length} Safety-Verified Protocol(s) · Filtered Unsafe: ${result['filtered_unsafe_count'] ?? 0}',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            ...recs.map((raw) {
              final r = Map<String, dynamic>.from(raw as Map);
              return GlassCard(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                borderColor: p.clinicalTeal.withValues(alpha: 0.65),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${r['product_name']} (${r['prescribed_product_code']})',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: '${r['case_similarity_pct']}% Match · SAFE',
                          color: p.compliantGreen,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${r['senior_kol_name']} · ${r['hospital_link']}',
                      style: TextStyle(fontSize: 11, color: p.infoSky),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      r['clinical_rationale']?.toString() ?? '',
                      style: TextStyle(fontSize: 11, color: p.textPrimary),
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
