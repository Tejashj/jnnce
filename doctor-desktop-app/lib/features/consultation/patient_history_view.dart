import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/doctor_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class PatientHistoryView extends ConsumerStatefulWidget {
  const PatientHistoryView({super.key});

  @override
  ConsumerState<PatientHistoryView> createState() => _PatientHistoryViewState();
}

class _PatientHistoryViewState extends ConsumerState<PatientHistoryView> {
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(doctorAppProvider);
    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = state.encounters.where((e) {
      if (query.isEmpty) return true;
      final refId = e['patient_ref']?.toString().toLowerCase() ?? '';
      final diag = e['diagnosis']?.toString().toLowerCase() ?? '';
      return refId.contains(query) || diag.contains(query);
    }).toList();

    return RefreshIndicator(
      onRefresh: () => ref.read(doctorAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.45),
            child: const SectionHeader(
              icon: Icons.history_outlined,
              title: 'Patient Consultation & Prescription History',
              subtitle:
                  'How this works: Search past visits by anonymized patient ID or diagnosis, duplicate a prescription for follow-up, report a side effect, or ask our medical research team.',
              accentColor: PharmaLeadColors.infoSky,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Search by Patient Ref ID or Diagnosis',
              prefixIcon: Icon(Icons.search, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: 14),
          if (filtered.isEmpty)
            const GlassCard(
              padding: EdgeInsets.all(20),
              child: Text(
                'No signed patient prescriptions recorded yet. Start a visit under "Treat Patient (Rx)" to save your first consultation.',
                style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
            )
          else
            ...filtered.map((enc) {
              final rxItems = ((enc['prescribed_items_json'] as List?) ?? [])
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList();
              final alerts = ((enc['interaction_alerts_json'] as List?) ?? [])
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList();
              final ongoing = ((enc['ongoing_medications_json'] as List?) ?? [])
                  .map((e) => e.toString())
                  .toList();
              final comorbs = ((enc['comorbidities_json'] as List?) ?? [])
                  .map((e) => e.toString())
                  .where((s) => s.isNotEmpty)
                  .toList();
              final vitals = Map<String, dynamic>.from((enc['vitals_json'] as Map?) ?? {});
              final dispensedList = (enc['trial_packs_dispensed_json'] as List?) ?? [];
              var totalStarterPacks = 0;
              for (final d in dispensedList) {
                if (d is Map) {
                  totalStarterPacks += (d['packs'] as num?)?.toInt() ?? 0;
                }
              }
              if (totalStarterPacks == 0) {
                for (final r in rxItems) {
                  totalStarterPacks += (r['trial_pack_packs'] as num?)?.toInt() ?? 0;
                }
              }
              final firstRx = rxItems.isNotEmpty ? rxItems.first : <String, dynamic>{};

              return GlassCard(
                margin: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${enc['patient_ref']} · ${enc['diagnosis']}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                          ),
                        ),
                        if (totalStarterPacks > 0) ...[
                          StatusBadge(
                            label: '$totalStarterPacks Starter Pack(s)',
                            color: PharmaLeadColors.signalOrange,
                          ),
                          const SizedBox(width: 6),
                        ],
                        StatusBadge(
                          label: enc['status']?.toString() ?? 'Signed',
                          color: PharmaLeadColors.compliantGreen,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Age: ${enc['patient_age']} (${enc['age_group']})${enc['is_pregnant'] == true ? ' · Pregnant' : ''} · ${enc['created_at']?.toString().substring(0, 10) ?? ''}',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: PharmaLeadColors.textSecondary,
                      ),
                    ),
                    if (vitals.isNotEmpty || comorbs.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (vitals['bp'] != null)
                            StatusBadge(
                              label: 'BP ${vitals['bp']}',
                              color: PharmaLeadColors.infoSky,
                            ),
                          if (vitals['pulse'] != null)
                            StatusBadge(
                              label: 'Pulse ${vitals['pulse']}',
                              color: PharmaLeadColors.infoSky,
                            ),
                          if (vitals['temp'] != null)
                            StatusBadge(
                              label: 'Temp ${vitals['temp']}',
                              color: PharmaLeadColors.infoSky,
                            ),
                          ...comorbs.map(
                            (c) => StatusBadge(
                              label: c,
                              color: PharmaLeadColors.warmWarning,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (rxItems.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: rxItems
                            .map(
                              (r) => StatusBadge(
                                label: '${r['name']} (${r['dose']}, ${r['duration_days']}d)',
                                color: PharmaLeadColors.clinicalTealBright,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    if (alerts.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: alerts
                            .map(
                              (al) => StatusBadge(
                                label:
                                    'DDI ${al['severity'] ?? 'Warn'}: ${al['title'] ?? 'Review'}',
                                color: PharmaLeadColors.hotCritical,
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () {
                            final clone = Map<String, dynamic>.from(enc)..remove('encounter_id');
                            ref.read(doctorAppProvider.notifier).openEncounterFollowUp(clone);
                          },
                          icon: const Icon(Icons.edit_note_outlined, size: 16),
                          label: const Text('Load into Consultation Pad'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              ref.read(doctorAppProvider.notifier).openEncounterFollowUp(enc),
                          icon: const Icon(Icons.copy_outlined, size: 16),
                          label: const Text('Duplicate Rx for Follow-Up'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ref.read(doctorAppProvider.notifier).openSideEffectReport(
                                    productId: firstRx['product_id']?.toString(),
                                    productName: firstRx['name']?.toString(),
                                    ageGroup: enc['age_group']?.toString(),
                                    otherMedicines: ongoing.join(', '),
                                  ),
                          icon: const Icon(Icons.report_problem_outlined, size: 16),
                          label: const Text('Report a Side Effect on This Rx'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              ref.read(doctorAppProvider.notifier).openMedicalQuestion(
                                    productCode: firstRx['sku_code']?.toString(),
                                    question:
                                        'Question regarding ${firstRx['name'] ?? 'prescription'} for ${enc['diagnosis']}:',
                                    caseSummary:
                                        'Age ${enc['patient_age']}, ${enc['chief_complaint'] ?? ''}. Other meds: ${ongoing.join(', ')}',
                                  ),
                          icon: const Icon(Icons.question_answer_outlined, size: 16),
                          label: const Text('Ask Medical Team About This Case'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
