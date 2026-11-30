import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/doctor_auth_provider.dart';
import '../../models/doctor_models.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class DoctorDrugSafetyView extends ConsumerStatefulWidget {
  const DoctorDrugSafetyView({super.key});

  @override
  ConsumerState<DoctorDrugSafetyView> createState() => _DoctorDrugSafetyViewState();
}

class _DoctorDrugSafetyViewState extends ConsumerState<DoctorDrugSafetyView> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _pickerFilterCtrl = TextEditingController();
  String _trackFilter = 'All';

  String? _medA;
  String? _medB;
  String? _medC;
  String? _compareLeftId;
  String? _compareRightId;
  Map<String, dynamic>? _compareDdiResult;
  bool _comparingPair = false;
  String _interactionAgeGroup = 'adult_18_64';
  bool _interactionPregnant = false;
  final Set<String> _interactionComorbidities = {};
  Map<String, dynamic>? _interactionResult;
  bool _checkingInteraction = false;

  static const _baselineDdiDrugs = <String>[
    'Warfarin 5mg',
    'Aspirin 75mg',
    'Clopidogrel 75mg',
    'Metformin 500mg',
    'Ibuprofen 400mg',
    'Atorvastatin 20mg',
    'Amlodipine 5mg',
    'Ciprofloxacin 500mg',
  ];

  static const _ageLabels = <String, String>{
    'pediatric_0_12': 'Child (0-12 yrs)',
    'adolescent_13_17': 'Teen (13-17 yrs)',
    'adult_18_64': 'Adult (18-64 yrs)',
    'geriatric_65_plus': 'Senior (65+ yrs)',
  };

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pickerFilterCtrl.dispose();
    super.dispose();
  }

  Future<void> _runMultiDrugCheck() async {
    final meds = <String>[
      if (_medA != null && _medA!.isNotEmpty) _medA!,
      if (_medB != null && _medB!.isNotEmpty) _medB!,
      if (_medC != null && _medC!.isNotEmpty) _medC!,
    ];
    if (meds.isEmpty) return;
    setState(() => _checkingInteraction = true);
    try {
      final res = await ref.read(doctorAppProvider.notifier).checkInteractions(
            medicines: meds,
            ageGroup: _interactionAgeGroup,
            isPregnant: _interactionPregnant,
            comorbidities: _interactionComorbidities.toList(),
          );
      if (mounted) setState(() => _interactionResult = res);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _checkingInteraction = false);
    }
  }

  Future<void> _compareTwoProducts(
    ClinicalProductItem left,
    ClinicalProductItem right,
  ) async {
    setState(() => _comparingPair = true);
    try {
      final res = await ref.read(doctorAppProvider.notifier).checkInteractions(
            medicines: [left.name, right.name],
            ageGroup: _interactionAgeGroup,
            isPregnant: _interactionPregnant,
            comorbidities: _interactionComorbidities.toList(),
          );
      if (mounted) setState(() => _compareDdiResult = res);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _comparingPair = false);
    }
  }

  Widget _buildComparisonColumn(ClinicalProductItem p) {
    String badgeStatus(String cohort) {
      final raw = p.ageGroupSuitability[cohort];
      if (raw is Map) return raw['status']?.toString() ?? 'Safe';
      return 'Safe';
    }

    final schedule = p.isControlledSedative
        ? 'Schedule H1 / Controlled'
        : (p.rxRequired ? 'Rx (Schedule H)' : 'OTC');

    return GlassCard(
      padding: const EdgeInsets.all(12),
      borderColor: _verdictColor(p.safetyVerdict).withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${p.name} (${p.skuCode})',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(
            p.composition.isNotEmpty ? p.composition : p.therapeuticCategory,
            style: const TextStyle(fontSize: 11, color: PharmaLeadColors.infoSky),
          ),
          const SizedBox(height: 8),
          StatusBadge(label: schedule),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildAgeBadge('pediatric_0_12', badgeStatus('pediatric_0_12')),
              _buildAgeBadge('adult_18_64', badgeStatus('adult_18_64')),
              _buildAgeBadge('geriatric_65_plus', badgeStatus('geriatric_65_plus')),
              _buildAgeBadge('pregnancy', badgeStatus('pregnancy')),
            ],
          ),
        ],
      ),
    );
  }

  Color _verdictColor(String verdict) {
    final lower = verdict.toLowerCase();
    if (lower.contains('block') || lower.contains('unsafe')) {
      return const Color(0xFFFB7185);
    }
    if (lower.contains('caution') || lower.contains('warn') || lower.contains('restricted')) {
      return const Color(0xFFFBBF24);
    }
    return const Color(0xFF2DD4BF);
  }

  Widget _buildAgeBadge(String key, dynamic status) {
    final label = _ageLabels[key] ?? key;
    final val = status?.toString() ?? 'Unknown';
    final lower = val.toLowerCase();
    final Color bg;
    final Color fg;
    if (lower.contains('contraindicated') || lower.contains('avoid') || lower.contains('block')) {
      bg = const Color(0xFF3F1522);
      fg = const Color(0xFFFECDD3);
    } else if (lower.contains('caution') || lower.contains('adjust')) {
      bg = const Color(0xFF36270B);
      fg = const Color(0xFFFDE68A);
    } else {
      bg = const Color(0xFF0E2F2C);
      fg = const Color(0xFF99F6E4);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: fg)),
          Text(val, style: const TextStyle(fontSize: 11, color: Colors.white)),
        ],
      ),
    );
  }

  Widget _productCard(ClinicalProductItem p) {
    final vColor = _verdictColor(p.safetyVerdict);
    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      borderColor: vColor.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${p.name} · ${p.skuCode}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      p.composition.isNotEmpty
                          ? 'Active Composition: ${p.composition}'
                          : 'Category: ${p.therapeuticCategory}',
                      style: const TextStyle(fontSize: 12, color: PharmaLeadColors.infoSky),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 6,
                children: [
                  StatusBadge(
                    label: p.isControlledSedative
                        ? 'Schedule H1 / Controlled'
                        : (p.rxRequired ? 'Rx (Schedule H)' : 'OTC'),
                  ),
                  StatusBadge(
                    label: '${p.safetyVerdict} (${p.safetyScore.toStringAsFixed(0)}/100)',
                    color: vColor,
                  ),
                ],
              ),
            ],
          ),
          if (p.xaiSafetyRationale.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'CDSCO / XAI Rationale: ${p.xaiSafetyRationale}',
              style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
            ),
          ],
          if (p.ageGroupSuitability.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'AGE-GROUP CLINICAL SAFETY MATRIX',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: p.ageGroupSuitability.entries
                  .map((e) => _buildAgeBadge(e.key, e.value))
                  .toList(),
            ),
          ],
          if (p.approvedIndications.isNotEmpty || p.contraindications.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                if (p.approvedIndications.isNotEmpty)
                  Text(
                    'Indications: ${p.approvedIndications}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFFCBD5E1)),
                  ),
                if (p.contraindications.isNotEmpty)
                  Text(
                    'Contraindications: ${p.contraindications}',
                    style: const TextStyle(fontSize: 11, color: Color(0xFFFCA5A5)),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(doctorAppProvider);
    final query = _searchCtrl.text.trim().toLowerCase();

    final filtered = state.products.where((p) {
      if (_trackFilter != 'All' && p.trackType != _trackFilter) return false;
      if (query.isEmpty) return true;
      return p.name.toLowerCase().contains(query) ||
          p.skuCode.toLowerCase().contains(query) ||
          p.composition.toLowerCase().contains(query) ||
          p.therapeuticCategory.toLowerCase().contains(query);
    }).toList();

    final ddAlerts = ((_interactionResult?['alerts'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final ddCritical = _interactionResult?['has_critical_conflict'] == true;

    return RefreshIndicator(
      onRefresh: () => ref.read(doctorAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
            child: SectionHeader(
              icon: Icons.medication_outlined,
              title: 'Drug & Dose Check',
              subtitle:
                  'How this works: Check whether 2 or more medicines conflict with each other, verify age & pregnancy safety, and review clear explanations for every hospital medicine.',
              accentColor: PharmaLeadColors.clinicalTealBright,
              trailing: OutlinedButton.icon(
                onPressed: () => ref.read(doctorAppProvider.notifier).refreshData(),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Refresh Medicines'),
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Multi-Drug Interaction Checker
          GlassCard(
            borderColor: ddCritical
                ? PharmaLeadColors.hotCritical.withValues(alpha: 0.65)
                : PharmaLeadColors.infoSky.withValues(alpha: 0.45),
            child: Builder(
              builder: (context) {
                final allMeds = <String>{
                  ...state.products.map((p) => p.name),
                  ..._baselineDdiDrugs,
                }.toList();
                final pickerQ = _pickerFilterCtrl.text.trim().toLowerCase();
                final matchingMeds = pickerQ.isEmpty
                    ? allMeds
                    : allMeds.where((m) => m.toLowerCase().contains(pickerQ)).toList();

                final medAValue = matchingMeds.contains(_medA)
                    ? _medA
                    : (matchingMeds.isNotEmpty ? matchingMeds.first : null);
                final medBValue = matchingMeds.contains(_medB)
                    ? _medB
                    : (matchingMeds.length > 1 ? matchingMeds[1] : medAValue);
                final medCValue = (_medC != null && matchingMeds.contains(_medC)) ? _medC : '';

                // Keep state defaults aligned so Check works in 2 clicks.
                _medA ??= medAValue;
                _medB ??= medBValue;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionHeader(
                      icon: Icons.compare_arrows_outlined,
                      title: 'Check Multiple Medicines Together',
                      subtitle:
                          'Pick Medicine A, B, and optional C with patient age and pregnancy status to check conflicts in 2 clicks.',
                      accentColor: PharmaLeadColors.infoSky,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _pickerFilterCtrl,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.filter_list, size: 18),
                        labelText: 'Filter Medicine Picker Options',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: medAValue,
                            decoration: const InputDecoration(
                              labelText: 'Medicine A *',
                              isDense: true,
                            ),
                            items: matchingMeds
                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) => setState(() => _medA = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: medBValue,
                            decoration: const InputDecoration(
                              labelText: 'Medicine B *',
                              isDense: true,
                            ),
                            items: matchingMeds
                                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                                .toList(),
                            onChanged: (v) => setState(() => _medB = v),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: medCValue,
                            decoration: const InputDecoration(
                              labelText: 'Medicine C (Optional)',
                              isDense: true,
                            ),
                            items: [
                              const DropdownMenuItem(value: '', child: Text('None')),
                              ...matchingMeds.map(
                                (m) => DropdownMenuItem(value: m, child: Text(m)),
                              ),
                            ],
                            onChanged: (v) => setState(() => _medC = v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 210,
                          child: DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _ageLabels.containsKey(_interactionAgeGroup)
                                ? _interactionAgeGroup
                                : 'adult_18_64',
                            decoration: const InputDecoration(
                              labelText: 'Patient Age Group',
                              isDense: true,
                            ),
                            items: _ageLabels.entries
                                .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                                .toList(),
                            onChanged: (v) {
                              if (v != null) setState(() => _interactionAgeGroup = v);
                            },
                          ),
                        ),
                        SizedBox(
                          width: 190,
                          child: DropdownButtonFormField<bool>(
                            isExpanded: true,
                            initialValue: _interactionPregnant,
                            decoration: const InputDecoration(
                              labelText: 'Pregnancy Status',
                              isDense: true,
                            ),
                            items: const [
                              DropdownMenuItem(value: false, child: Text('Not Pregnant')),
                              DropdownMenuItem(value: true, child: Text('Pregnant')),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _interactionPregnant = v);
                            },
                          ),
                        ),
                        FilterChip(
                          label: const Text('Kidney Issue (Renal)'),
                          selected: _interactionComorbidities.contains('Renal Impairment'),
                          onSelected: (v) => setState(() {
                            if (v) {
                              _interactionComorbidities.add('Renal Impairment');
                            } else {
                              _interactionComorbidities.remove('Renal Impairment');
                            }
                          }),
                        ),
                        FilterChip(
                          label: const Text('Liver Issue (Hepatic)'),
                          selected: _interactionComorbidities.contains('Hepatic Impairment'),
                          onSelected: (v) => setState(() {
                            if (v) {
                              _interactionComorbidities.add('Hepatic Impairment');
                            } else {
                              _interactionComorbidities.remove('Hepatic Impairment');
                            }
                          }),
                        ),
                        FilledButton.icon(
                          onPressed:
                              (_medA == null || _checkingInteraction) ? null : _runMultiDrugCheck,
                          icon: const Icon(Icons.verified_user_outlined, size: 18),
                          label: Text(_checkingInteraction ? 'Checking...' : 'Check Interactions'),
                        ),
                      ],
                    ),
                    if (_interactionResult != null) ...[
                      const SizedBox(height: 12),
                      GlassCard(
                        padding: const EdgeInsets.all(12),
                        borderColor: ddAlerts.isEmpty
                            ? PharmaLeadColors.compliantGreen
                            : (ddCritical ? PharmaLeadColors.hotCritical : PharmaLeadColors.warmWarning),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _interactionResult!['safety_summary']?.toString() ?? '',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: ddAlerts.isEmpty
                                    ? PharmaLeadColors.compliantGreen
                                    : (ddCritical
                                        ? PharmaLeadColors.hotCritical
                                        : PharmaLeadColors.warmWarning),
                              ),
                            ),
                            if (ddAlerts.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              ...ddAlerts.map(
                                (al) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '• [${al['severity']}] ${al['title']}: ${al['plain_english_advice']}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 18),
          if (state.products.length >= 2)
            Builder(
              builder: (context) {
                final prods = state.products;
                final left = prods.any((p) => p.id == _compareLeftId)
                    ? prods.firstWhere((p) => p.id == _compareLeftId)
                    : prods.first;
                final right = prods.any((p) => p.id == _compareRightId)
                    ? prods.firstWhere((p) => p.id == _compareRightId)
                    : prods[1];
                final pairAlerts = ((_compareDdiResult?['alerts'] as List?) ?? [])
                    .map((e) => Map<String, dynamic>.from(e as Map))
                    .toList();

                return GlassCard(
                  margin: const EdgeInsets.only(bottom: 18),
                  borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SectionHeader(
                        icon: Icons.balance_outlined,
                        title: 'Compare Two Medicines Side-by-Side',
                        subtitle:
                            'Compare active ingredients, schedule classification, cohort safety, and direct pair interaction.',
                        accentColor: PharmaLeadColors.clinicalTealBright,
                        trailing: FilledButton.tonalIcon(
                          onPressed: _comparingPair ? null : () => _compareTwoProducts(left, right),
                          icon: const Icon(Icons.compare_arrows, size: 16),
                          label: Text(_comparingPair ? 'Checking...' : 'Check Direct Interaction'),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: left.id,
                              decoration: const InputDecoration(
                                labelText: 'Compare Medicine 1',
                                isDense: true,
                              ),
                              items: prods
                                  .map((p) => DropdownMenuItem(
                                        value: p.id,
                                        child: Text('${p.name} (${p.skuCode})'),
                                      ))
                                  .toList(),
                              onChanged: (v) => setState(() {
                                _compareLeftId = v;
                                _compareDdiResult = null;
                              }),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: right.id,
                              decoration: const InputDecoration(
                                labelText: 'Compare Medicine 2',
                                isDense: true,
                              ),
                              items: prods
                                  .map((p) => DropdownMenuItem(
                                        value: p.id,
                                        child: Text('${p.name} (${p.skuCode})'),
                                      ))
                                  .toList(),
                              onChanged: (v) => setState(() {
                                _compareRightId = v;
                                _compareDdiResult = null;
                              }),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _buildComparisonColumn(left)),
                          const SizedBox(width: 12),
                          Expanded(child: _buildComparisonColumn(right)),
                        ],
                      ),
                      if (_compareDdiResult != null) ...[
                        const SizedBox(height: 10),
                        GlassCard(
                          padding: const EdgeInsets.all(10),
                          borderColor: pairAlerts.isEmpty
                              ? PharmaLeadColors.compliantGreen
                              : PharmaLeadColors.warmWarning,
                          child: Text(
                            pairAlerts.isEmpty
                                ? 'Direct Interaction Status: ${_compareDdiResult!['safety_summary']}'
                                : 'Direct Interaction Status: ${pairAlerts.map((a) => '${a['title']} (${a['severity']})').join(' · ')}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: pairAlerts.isEmpty
                                  ? PharmaLeadColors.compliantGreen
                                  : PharmaLeadColors.warmWarning,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),

          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search single medicine by brand name, active ingredient, or specialty...',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'All', label: Text('All')),
                  ButtonSegment(value: 'Rx', label: Text('Prescription Only')),
                  ButtonSegment(value: 'OTC', label: Text('Over-the-Counter')),
                ],
                selected: {_trackFilter},
                onSelectionChanged: (s) => setState(() => _trackFilter = s.first),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (filtered.isEmpty)
            GlassCard(
              padding: const EdgeInsets.all(22),
              child: Text(
                state.products.isEmpty
                    ? 'No medicines have been added to ${state.activeOrgName.isNotEmpty ? state.activeOrgName : 'this hospital workspace'} yet.'
                    : 'No medicines matched your current search or prescription filter.',
                style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
            )
          else
            ...filtered.map(_productCard),
        ],
      ),
    );
  }
}
