import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/lead_model.dart';
import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class PipelineManagerView extends ConsumerStatefulWidget {
  const PipelineManagerView({super.key});

  @override
  ConsumerState<PipelineManagerView> createState() => _PipelineManagerViewState();
}

class _PipelineManagerViewState extends ConsumerState<PipelineManagerView> {
  String _search = '';
  String _priorityFilter = 'All';

  void _openLeadDetailSheet(LeadItem lead) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0D131E),
      builder: (_) => _LeadDetail360Sheet(lead: lead),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final filtered = state.managerFilteredLeads.where((l) {
      final matchesSearch = _search.isEmpty ||
          l.fullName.toLowerCase().contains(_search.toLowerCase()) ||
          l.organizationName.toLowerCase().contains(_search.toLowerCase()) ||
          l.cityZone.toLowerCase().contains(_search.toLowerCase());
      final matchesPrio = _priorityFilter == 'All' || l.priority == _priorityFilter;
      return matchesSearch && matchesPrio;
    }).toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Filter hospital and retail leads by priority, inspect AI score reasons, or reassign leads between sales reps.',
            style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
          ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search doctor, hospital, pharmacy, zone...',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'All', label: Text('All')),
                ButtonSegment(value: 'Hot', label: Text('Hot')),
                ButtonSegment(value: 'Warm', label: Text('Warm')),
                ButtonSegment(value: 'Cold', label: Text('Cold')),
              ],
              selected: {_priorityFilter},
              onSelectionChanged: (s) => setState(() => _priorityFilter = s.first),
            ),
          ],
        ),
        const SizedBox(height: 14),
        ...filtered.map(
          (lead) => Card(
            color: PharmaLeadColors.surface,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: PharmaLeadColors.hairlineBorder),
            ),
            child: ListTile(
              onTap: () => _openLeadDetailSheet(lead),
              leading: CircleAvatar(
                backgroundColor: lead.trackType == 'Rx'
                    ? const Color(0xFF38BDF8).withValues(alpha: 0.16)
                    : const Color(0xFFF59E0B).withValues(alpha: 0.16),
                child: Text(
                  lead.trackType,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: lead.trackType == 'Rx'
                        ? const Color(0xFF38BDF8)
                        : const Color(0xFFF59E0B),
                  ),
                ),
              ),
              title: Text(lead.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(
                '${lead.organizationName} · ${lead.cityZone} · Rep: ${lead.assignedRepName ?? 'Auto'}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${lead.priority} · ${lead.mlScore.toStringAsFixed(1)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: lead.priority == 'Hot'
                          ? const Color(0xFFFB7185)
                          : const Color(0xFF14B8A6),
                    ),
                  ),
                  Text(
                    lead.slaBreached ? 'SLA BREACHED' : lead.stage.replaceAll('_', ' '),
                    style: TextStyle(
                      fontSize: 10,
                      color: lead.slaBreached
                          ? const Color(0xFFFB7185)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LeadDetail360Sheet extends ConsumerStatefulWidget {
  final LeadItem lead;
  const _LeadDetail360Sheet({required this.lead});

  @override
  ConsumerState<_LeadDetail360Sheet> createState() => _LeadDetail360SheetState();
}

class _LeadDetail360SheetState extends ConsumerState<_LeadDetail360Sheet> {
  Map<String, dynamic>? _detail;
  String? _selectedRepId;
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _toast;

  static const _stages = [
    'Discovery_Meeting',
    'Sample_Or_Scheme_Eval',
    'Negotiation',
    'Closed_Won',
    'Closed_Lost',
  ];

  @override
  void initState() {
    super.initState();
    _loadDetail();
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadDetail() async {
    try {
      final res = await ref.read(apiClientProvider).fetchLeadDetail(widget.lead.id);
      if (mounted) setState(() => _detail = res);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final reps = ref.watch(institutionAppProvider).reps;
    final exp = (_detail?['explainability'] as Map?) ?? {};
    final shapList = ((exp['shap_attributions'] as List?) ?? []).map((e) => e.toString()).toList();
    final cfs = (_detail?['explainability']?['counterfactual_recommendations'] as List?) ?? [];
    final ytdPacks = (_detail?['ytd_rx_sample_packs'] as num?)?.toInt() ?? widget.lead.ytdSamplesUsed;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.lead.fullName,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${widget.lead.organizationName} · ${widget.lead.trackType}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: PharmaLeadColors.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: 'ML ${widget.lead.mlScore.toStringAsFixed(1)} · Conf ${(widget.lead.aiConfidence * 100).toStringAsFixed(0)}%',
                          color: PharmaLeadColors.clinicalTealBright,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
            ],
          ),

          if (_toast != null) ...[
            const SizedBox(height: 8),
            Text(_toast!, style: const TextStyle(color: PharmaLeadColors.warmWarning, fontSize: 12)),
          ],

          const SizedBox(height: 14),

          // SHAP BarChart
          if (shapList.isNotEmpty)
            GlassCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    icon: Icons.bar_chart_rounded,
                    title: 'SHAP FEATURE ATTRIBUTIONS',
                    accentColor: PharmaLeadColors.clinicalTealBright,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 130,
                    child: BarChart(
                      BarChartData(
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          bottomTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              getTitlesWidget: (v, _) {
                                final idx = v.toInt();
                                if (idx < 0 || idx >= shapList.length) {
                                  return const SizedBox.shrink();
                                }
                                final label = shapList[idx].replaceFirst(RegExp(r'^[+-]?\d+\s+'), '');
                                return Text(
                                  label.length > 10 ? label.substring(0, 10) : label,
                                  style: const TextStyle(fontSize: 9),
                                );
                              },
                            ),
                          ),
                        ),
                        barGroups: List.generate(shapList.length, (i) {
                          final match = RegExp(r'^([+-]?\d+)').firstMatch(shapList[i]);
                          final val = double.tryParse(match?.group(1) ?? '0') ?? 0;
                          return BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: val,
                                color: val >= 0
                                    ? PharmaLeadColors.clinicalTealBright
                                    : PharmaLeadColors.hotCritical,
                                width: 16,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          );
                        }),
                      ),
                    ),
                  ),
                ],
              ),
            ),

          const SizedBox(height: 12),

          // Counterfactual What-If Tips
          if (cfs.isNotEmpty)
            GlassCard(
              padding: const EdgeInsets.all(14),
              borderColor: PharmaLeadColors.warmWarning.withValues(alpha: 0.45),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeader(
                    icon: Icons.lightbulb_outline,
                    title: 'WHAT-IF COUNTERFACTUAL TIPS',
                    accentColor: PharmaLeadColors.warmWarning,
                  ),
                  const SizedBox(height: 10),
                  ...cfs.map((c) {
                    final m = c as Map;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '• ${m['action']} (+${m['score_delta']} → ${m['projected_ml_score']})',
                        style: PharmaLeadTheme.numericStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),

          const SizedBox(height: 12),

          // Opportunity Stage Progression
          const Text(
            'OPPORTUNITY STAGE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: PharmaLeadColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _stages.map((st) {
              return ActionChip(
                label: Text(st.replaceAll('_', ' ')),
                onPressed: () async {
                  await ref.read(apiClientProvider).updateLeadStage(widget.lead.id, st);
                  await ref.read(institutionAppProvider.notifier).refreshData();
                  setState(() => _toast = 'Stage updated to $st');
                },
              );
            }).toList(),
          ),

          const SizedBox(height: 14),

          // Manual Rep Override
          if (reps.isNotEmpty) ...[
            const Text(
              'MANUAL REP OVERRIDE (AUDITED)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: PharmaLeadColors.textSecondary,
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _selectedRepId ?? reps.first['id']?.toString(),
              decoration: const InputDecoration(isDense: true),
              items: reps
                  .map(
                    (r) => DropdownMenuItem(
                      value: r['id'].toString(),
                      child: Text('${r['name']} (${r['role_type']})'),
                    ),
                  )
                  .toList(),
              onChanged: (v) => setState(() => _selectedRepId = v),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Mandatory Override Audit Reason',
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () async {
                final targetId = _selectedRepId ?? reps.first['id'].toString();
                if (_reasonCtrl.text.trim().isEmpty) {
                  setState(() => _toast = 'Audit reason is required.');
                  return;
                }
                await ref
                    .read(apiClientProvider)
                    .overrideLeadRep(widget.lead.id, targetId, _reasonCtrl.text.trim());
                await ref.read(institutionAppProvider.notifier).refreshData();
                setState(() => _toast = 'Rep override logged to ownership_history.');
              },
              child: const Text('Apply Rep Override'),
            ),
          ],

          const SizedBox(height: 14),
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'UCPMP ANNUAL QUOTA USED',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: PharmaLeadColors.textSecondary,
                      ),
                    ),
                    StatusBadge(
                      label: '$ytdPacks / 12 Packs',
                      color: ytdPacks >= 12
                          ? PharmaLeadColors.hotCritical
                          : (ytdPacks >= 9
                              ? PharmaLeadColors.warmWarning
                              : PharmaLeadColors.compliantGreen),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: (ytdPacks / 12.0).clamp(0.0, 1.0),
                    color: ytdPacks >= 12
                        ? PharmaLeadColors.hotCritical
                        : (ytdPacks >= 9
                            ? PharmaLeadColors.warmWarning
                            : PharmaLeadColors.clinicalTealBright),
                    backgroundColor: PharmaLeadColors.inputFill,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
