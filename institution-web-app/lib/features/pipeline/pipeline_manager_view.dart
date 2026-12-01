import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/lead_model.dart';
import '../../auth/institution_auth_provider.dart';
import '../../services/csv_downloader.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import '../discovery/agent_intelligence_sections.dart';

class PipelineManagerView extends ConsumerStatefulWidget {
  const PipelineManagerView({super.key});

  @override
  ConsumerState<PipelineManagerView> createState() => _PipelineManagerViewState();
}

class _PipelineManagerViewState extends ConsumerState<PipelineManagerView> {
  String _search = '';
  String _trackFilter = 'All';
  String _priorityFilter = 'All';
  String _stageFilter = 'All';
  String? _bannerMsg;

  static const _stageOptions = <String>[
    'All',
    'Discovery_Meeting',
    'Sample_Or_Scheme_Eval',
    'Negotiation',
    'Closed_Won',
    'Closed_Lost',
  ];

  static const _cityHubs = <String, (double, double)>{
    'Bengaluru Central': (12.9716, 77.5946),
    'Bengaluru West': (12.9784, 77.5521),
    'Mumbai Metro': (19.0760, 72.8777),
    'Pune': (18.5204, 73.8567),
    'Delhi NCR': (28.6139, 77.2090),
    'Chennai': (13.0827, 80.2707),
    'Hyderabad': (17.3850, 78.4867),
    'Ahmedabad': (23.0225, 72.5714),
    'Kolkata': (22.5726, 88.3639),
    'Jaipur': (26.9124, 75.7873),
  };

  static const _specialties = <String>[
    'Cardiology',
    'Oncology',
    'Endocrinology',
    'Neurology',
    'General_Medicine',
    'Pediatrics',
    'Pulmonology',
    'OTC_Retail',
    'Retail_Pharmacy',
  ];

  void _openLeadDetailSheet(LeadItem lead) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LeadDetail360Sheet(lead: lead),
    );
  }

  Future<void> _downloadFilteredLeadsCsv(List<LeadItem> filtered) async {
    String esc(String? s) => '"${(s ?? '').replaceAll('"', '""')}"';
    final buf = StringBuffer()
      ..writeln(
        'id,full_name,organization_name,organization_type,track_type,specialty,city_zone,priority,ml_score,stage,assigned_rep_name,phone,email',
      );
    for (final l in filtered) {
      buf.writeln(
        [
          esc(l.id),
          esc(l.fullName),
          esc(l.organizationName),
          esc(l.organizationType),
          esc(l.trackType),
          esc(l.specialty),
          esc(l.cityZone),
          esc(l.priority),
          l.mlScore.toStringAsFixed(1),
          esc(l.stage),
          esc(l.assignedRepName),
          esc(l.phone),
          esc(l.email),
        ].join(','),
      );
    }
    final ok = await downloadCsvFile('pharmalead_pipeline_leads.csv', buf.toString());
    if (mounted) {
      setState(() {
        _bannerMsg = ok
            ? 'Downloaded ${filtered.length} filtered lead(s) to pharmalead_pipeline_leads.csv.'
            : 'Prepared CSV for ${filtered.length} lead(s).';
      });
    }
  }

  Future<void> _showQuickAddLeadDialog() async {
    final nameCtrl = TextEditingController();
    final orgCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    String track = 'Rx';
    String specialty = 'Cardiology';
    String hub = 'Bengaluru Central';
    String? dialogError;
    bool saving = false;

    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Quick Add Lead'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Doctor / Pharmacy Contact Name *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: track,
                          decoration: const InputDecoration(
                            labelText: 'Track *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'Rx', child: Text('Rx (Clinical)')),
                            DropdownMenuItem(value: 'OTC', child: Text('OTC (Retail Trade)')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            setDialogState(() {
                              track = v;
                              if (track == 'OTC' && specialty == 'Cardiology') {
                                specialty = 'Retail_Pharmacy';
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: specialty,
                          decoration: const InputDecoration(
                            labelText: 'Specialty *',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: _specialties
                              .map((sp) => DropdownMenuItem(
                                    value: sp,
                                    child: Text(sp.replaceAll('_', ' ')),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setDialogState(() => specialty = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: hub,
                    decoration: const InputDecoration(
                      labelText: 'City Hub (Auto GPS) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: _cityHubs.entries
                        .map((e) => DropdownMenuItem(
                              value: e.key,
                              child: Text('${e.key} (${e.value.$1.toStringAsFixed(2)}, ${e.value.$2.toStringAsFixed(2)})'),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => hub = v);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: orgCtrl,
                    decoration: InputDecoration(
                      labelText: track == 'Rx' ? 'Hospital / Clinic Name *' : 'Pharmacy / Distributor Name *',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: phoneCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Phone',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 10),
                    Text(dialogError!, style: TextStyle(color: ctx.palette.hotCritical, fontSize: 12)),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: saving
                  ? null
                  : () async {
                      final fullName = nameCtrl.text.trim();
                      final orgName = orgCtrl.text.trim();
                      if (fullName.isEmpty || orgName.isEmpty) {
                        setDialogState(
                          () => dialogError = 'Contact name and Hospital/Pharmacy are required.',
                        );
                        return;
                      }
                      final coords = _cityHubs[hub]!;
                      final cityToken = hub.split(' ').first;
                      setDialogState(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        await ref.read(institutionAppProvider.notifier).quickIngestLead({
                          'full_name': fullName,
                          'organization_name': orgName,
                          'organization_type': track == 'Rx' ? 'Hospital' : 'Pharmacy',
                          'track_type': track,
                          'specialty': specialty,
                          'city': cityToken,
                          'city_zone': hub,
                          'lat': coords.$1,
                          'lng': coords.$2,
                          if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
                          if (emailCtrl.text.trim().isNotEmpty) 'email': emailCtrl.text.trim(),
                          'source': 'Manager_Quick_Add',
                          'consent_verified': true,
                        });
                        if (ctx.mounted) Navigator.of(ctx).pop(fullName);
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          dialogError = 'Lead ingest failed: $e';
                        });
                      }
                    },
              icon: const Icon(Icons.add_circle_outline, size: 18),
              label: Text(saving ? 'Saving...' : 'Ingest & Score'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    orgCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();

    if (created != null && mounted) {
      setState(() => _bannerMsg = 'Ingested & AI-scored lead "$created" ($hub).');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final filtered = state.leads.where((l) {
      final matchesSearch = _search.isEmpty ||
          l.fullName.toLowerCase().contains(_search.toLowerCase()) ||
          l.organizationName.toLowerCase().contains(_search.toLowerCase()) ||
          l.cityZone.toLowerCase().contains(_search.toLowerCase());
      final matchesTrack = _trackFilter == 'All' || l.trackType == _trackFilter;
      final matchesPrio = _priorityFilter == 'All' || l.priority == _priorityFilter;
      final matchesStage = _stageFilter == 'All' || l.stage == _stageFilter;
      return matchesSearch && matchesTrack && matchesPrio && matchesStage;
    }).toList();

    final p = context.palette;
    return ListView(
      padding: const EdgeInsets.all(PharmaLeadSpacing.lg),
      children: [
        SectionHeader(
          icon: Icons.filter_alt_outlined,
          title: 'Leads & Dual-Track Pipeline (${filtered.length})',
          subtitle:
              'Filter hospital and retail leads by track, priority, or stage, inspect AI score reasons, or quick-add a lead.',
          accentColor: p.clinicalTealBright,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: filtered.isEmpty ? null : () => _downloadFilteredLeadsCsv(filtered),
                icon: const Icon(Icons.download_outlined, size: 18),
                label: const Text('Download CSV'),
              ),
              FilledButton.icon(
                onPressed: _showQuickAddLeadDialog,
                icon: const Icon(Icons.person_add_alt_1, size: 18),
                label: const Text('+ Quick Add Lead'),
              ),
            ],
          ),
        ),
        if (_bannerMsg != null) ...[
          const SizedBox(height: 10),
          AppBanner(
            message: _bannerMsg!,
            color: p.clinicalTealBright,
            icon: Icons.check_circle_outline,
            onDismiss: () => setState(() => _bannerMsg = null),
          ),
        ],
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: TextField(
                onChanged: (v) => setState(() => _search = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search doctor, hospital, pharmacy, zone...',
                  isDense: true,
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _trackFilter,
                decoration: const InputDecoration(labelText: 'Track', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'All', child: Text('All Tracks')),
                  DropdownMenuItem(value: 'Rx', child: Text('Rx (Clinical)')),
                  DropdownMenuItem(value: 'OTC', child: Text('OTC (Trade)')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _trackFilter = v);
                },
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _priorityFilter,
                decoration: const InputDecoration(labelText: 'Priority', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'All', child: Text('All Priority')),
                  DropdownMenuItem(value: 'Hot', child: Text('Hot')),
                  DropdownMenuItem(value: 'Warm', child: Text('Warm')),
                  DropdownMenuItem(value: 'Cold', child: Text('Cold')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _priorityFilter = v);
                },
              ),
            ),
            SizedBox(
              width: 205,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _stageFilter,
                decoration: const InputDecoration(labelText: 'Lifecycle Stage', isDense: true),
                items: _stageOptions
                    .map(
                      (st) => DropdownMenuItem(
                        value: st,
                        child: Text(st == 'All' ? 'All Stages' : st.replaceAll('_', ' ')),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _stageFilter = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const EmptyStateCard(
            icon: Icons.layers_clear_outlined,
            title: 'No matching leads',
            subtitle: 'Adjust your search or track/priority/stage filters, or quick-add a new lead.',
          )
        else
          ...filtered.map(
            (lead) => Card(
              color: p.surface,
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: p.hairlineBorder),
              ),
              child: ListTile(
                onTap: () => _openLeadDetailSheet(lead),
                leading: CircleAvatar(
                  backgroundColor: lead.trackType == 'Rx'
                      ? p.infoSky.withValues(alpha: 0.16)
                      : p.warmWarning.withValues(alpha: 0.16),
                  child: Text(
                    lead.trackType,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: lead.trackType == 'Rx' ? p.infoSky : p.warmWarning,
                    ),
                  ),
                ),
                title: Text(
                  lead.fullName,
                  style: TextStyle(fontWeight: FontWeight.w700, color: p.textPrimary),
                ),
                subtitle: Text(
                  '${lead.organizationName} · ${lead.cityZone} · Rep: ${lead.assignedRepName ?? 'Auto'}',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${lead.priority} · ${lead.mlScore.toStringAsFixed(1)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: lead.priority == 'Hot' ? p.hotCritical : p.clinicalTealBright,
                      ),
                    ),
                    Text(
                      lead.slaBreached ? 'SLA BREACHED' : lead.stage.replaceAll('_', ' '),
                      style: TextStyle(
                        fontSize: 10,
                        color: lead.slaBreached ? p.hotCritical : p.textSecondary,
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
                            style: TextStyle(
                              fontSize: 12,
                              color: context.palette.textSecondary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StatusBadge(
                          label: 'ML ${widget.lead.mlScore.toStringAsFixed(1)} · Conf ${(widget.lead.aiConfidence * 100).toStringAsFixed(0)}%',
                          color: context.palette.clinicalTealBright,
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
            Text(_toast!, style: TextStyle(color: context.palette.warmWarning, fontSize: 12)),
          ],

          const SizedBox(height: 14),

          // SHAP BarChart
          if (shapList.isNotEmpty)
            GlassCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    icon: Icons.bar_chart_rounded,
                    title: 'SHAP FEATURE ATTRIBUTIONS',
                    accentColor: context.palette.clinicalTealBright,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 130,
                    child: BarChart(
                      BarChartData(
                        gridData: FlGridData(
                          show: true,
                          getDrawingHorizontalLine: (_) => FlLine(
                            color: context.palette.hairlineBorder,
                            strokeWidth: 1,
                          ),
                          getDrawingVerticalLine: (_) => FlLine(
                            color: context.palette.hairlineBorder,
                            strokeWidth: 1,
                          ),
                        ),
                        borderData: FlBorderData(show: false),
                        titlesData: FlTitlesData(
                          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                          leftTitles: AxisTitles(
                            sideTitles: SideTitles(
                              showTitles: true,
                              reservedSize: 30,
                              getTitlesWidget: (v, meta) => Text(
                                meta.formattedValue,
                                style: TextStyle(fontSize: 9, color: context.palette.textSecondary),
                              ),
                            ),
                          ),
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
                                  style: TextStyle(fontSize: 9, color: context.palette.textSecondary),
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
                                    ? context.palette.clinicalTealBright
                                    : context.palette.hotCritical,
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
              borderColor: context.palette.warmWarning.withValues(alpha: 0.45),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    icon: Icons.lightbulb_outline,
                    title: 'WHAT-IF COUNTERFACTUAL TIPS',
                    accentColor: context.palette.warmWarning,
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
                          context: context,
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),

          const SizedBox(height: 12),

          // Opportunity Stage Progression
          Text(
            'OPPORTUNITY STAGE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: context.palette.textSecondary,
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
            Text(
              'MANUAL REP OVERRIDE (AUDITED)',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: context.palette.textSecondary,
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
          if (widget.lead.enrichmentJson.isNotEmpty) ...[
            Text(
              '6-AGENT DISCOVERY & SCRAPER INTELLIGENCE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: context.palette.clinicalTealBright,
              ),
            ),
            const SizedBox(height: 8),
            AgentIntelligenceSections(leadJson: widget.lead.toJson()),
            const SizedBox(height: 14),
          ],
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'UCPMP ANNUAL QUOTA USED',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: context.palette.textSecondary,
                      ),
                    ),
                    StatusBadge(
                      label: '$ytdPacks / 12 Packs',
                      color: ytdPacks >= 12
                          ? context.palette.hotCritical
                          : (ytdPacks >= 9
                              ? context.palette.warmWarning
                              : context.palette.compliantGreen),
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
                        ? context.palette.hotCritical
                        : (ytdPacks >= 9
                            ? context.palette.warmWarning
                            : context.palette.clinicalTealBright),
                    backgroundColor: context.palette.inputFill,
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
