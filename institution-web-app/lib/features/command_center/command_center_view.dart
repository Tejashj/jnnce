import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class CommandCenterView extends ConsumerStatefulWidget {
  const CommandCenterView({super.key});

  @override
  ConsumerState<CommandCenterView> createState() => _CommandCenterViewState();
}

class _CommandCenterViewState extends ConsumerState<CommandCenterView> {
  final TextEditingController _biController = TextEditingController();
  String? _biAnswer;
  String? _bannerMsg;

  @override
  void dispose() {
    _biController.dispose();
    super.dispose();
  }

  Future<void> _askBi() async {
    final q = _biController.text.trim();
    if (q.isEmpty) return;
    try {
      final res = await ref.read(apiClientProvider).askBiCopilot(q);
      setState(() => _biAnswer = res['answer']?.toString() ?? 'No answer returned.');
    } catch (e) {
      setState(() => _bannerMsg = 'BI query failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final t = state.telemetry;
    final sourceAttr = (t['source_attribution'] as List?) ?? [];
    final funnel = (t['revenue_funnel'] as List?) ?? [];
    final territories = (t['territory_performance'] as List?) ?? [];
    final avgSpeed = (t['avg_assignment_speed_sec'] as num?)?.toDouble() ?? 0.0;

    return RefreshIndicator(
      color: const Color(0xFF14B8A6),
      onRefresh: () => ref.read(institutionAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Track live doctor & pharmacy inquiries, conversion health, and territory response times at a glance.',
              style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
            ),
          ),
          // Top Controls: Track Toggle + BI Query
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'All', label: Text('All Tracks')),
                  ButtonSegment(value: 'Rx', label: Text('Rx Clinical')),
                  ButtonSegment(value: 'OTC', label: Text('OTC Preventive')),
                ],
                selected: {state.managerTrackFilter},
                onSelectionChanged: (sel) => ref
                    .read(institutionAppProvider.notifier)
                    .setManagerTrackFilter(sel.first),
              ),
              SizedBox(
                width: 340,
                child: TextField(
                  controller: _biController,
                  onSubmitted: (_) => _askBi(),
                  decoration: InputDecoration(
                    hintText: 'Ask PharmaLead AI... (SLA breaches, hot Rx)',
                    isDense: true,
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.send, size: 18),
                      onPressed: _askBi,
                    ),
                  ),
                ),
              ),
            ],
          ),

          if (_biAnswer != null) ...[
            const SizedBox(height: 12),
            GlassCard(
              padding: const EdgeInsets.all(12),
              borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'BI Answer: $_biAnswer',
                      style: const TextStyle(color: PharmaLeadColors.clinicalTealBright),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    onPressed: () => setState(() => _biAnswer = null),
                  ),
                ],
              ),
            ),
          ],

          if (_bannerMsg != null) ...[
            const SizedBox(height: 10),
            GlassCard(
              padding: const EdgeInsets.all(10),
              borderColor: PharmaLeadColors.warmWarning.withValues(alpha: 0.6),
              child: Text(_bannerMsg!, style: const TextStyle(color: PharmaLeadColors.warmWarning)),
            ),
          ],

          const SizedBox(height: 16),

          // 5 Executive KPI Cards
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _kpiCard(
                'Active Leads',
                '${t['total_leads'] ?? state.leads.length}',
                '${t['rx_leads'] ?? 0} Rx · ${t['otc_leads'] ?? 0} OTC',
                PharmaLeadColors.clinicalTealBright,
                Icons.layers_outlined,
              ),
              _kpiCard(
                'Conversion Rate',
                '${t['conversion_rate_pct'] ?? 0}%',
                '${t['hot_leads'] ?? 0} Hot leads',
                PharmaLeadColors.compliantGreen,
                Icons.trending_up,
              ),
              _kpiCard(
                'Avg Assignment Speed',
                avgSpeed > 0 ? '<${avgSpeed.toStringAsFixed(1)}s' : '0s',
                'Multi-constraint solver',
                PharmaLeadColors.infoSky,
                Icons.speed,
              ),
              _kpiCard(
                'Pipeline Revenue',
                '₹${((t['pipeline_value_inr'] as num?) ?? 0).toStringAsFixed(0)}',
                'Active opportunities',
                PharmaLeadColors.warmWarning,
                Icons.currency_rupee,
              ),
              _kpiCard(
                'SLA Breach Alerts',
                '${t['sla_breached_count'] ?? 0}',
                '${t['severe_adrs'] ?? 0} Severe ADRs',
                PharmaLeadColors.hotCritical,
                Icons.warning_amber_rounded,
              ),
            ],
          ),

          const SizedBox(height: 20),

          // Charts Row using fl_chart
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 780;
              final charts = [
                _buildBarChartCard(
                  title: 'SOURCE ATTRIBUTION ROI (HOT %)',
                  items: sourceAttr,
                  labelKey: 'source',
                  valueKey: 'conversion_roi_pct',
                  barColor: PharmaLeadColors.clinicalTealBright,
                ),
                _buildBarChartCard(
                  title: 'RX VS OTC REVENUE FUNNEL (₹ IN K)',
                  items: funnel,
                  labelKey: 'stage',
                  valueKey: 'rx_value',
                  secondaryKey: 'otc_value',
                  scaleDivisor: 1000.0,
                  barColor: PharmaLeadColors.infoSky,
                  secondaryColor: PharmaLeadColors.warmWarning,
                ),
              ];
              if (twoCol) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: charts[0]),
                    const SizedBox(width: 14),
                    Expanded(child: charts[1]),
                  ],
                );
              }
              return Column(
                children: [
                  charts[0],
                  const SizedBox(height: 14),
                  charts[1],
                ],
              );
            },
          ),

          const SizedBox(height: 16),

          // Territory Breakdown
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  icon: Icons.public_outlined,
                  title: 'REGIONAL TERRITORY PERFORMANCE',
                  accentColor: PharmaLeadColors.infoSky,
                ),
                const SizedBox(height: 12),
                if (territories.isEmpty)
                  const Text(
                    'No territory telemetry yet.',
                    style: TextStyle(color: PharmaLeadColors.textSecondary),
                  )
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: territories.map((z) {
                      final m = Map<String, dynamic>.from(z as Map);
                      return Container(
                        width: 185,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: PharmaLeadColors.inputFill,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: PharmaLeadColors.hairlineBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              m['zone']?.toString() ?? '',
                              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${m['leads'] ?? 0} Leads · ${m['hot'] ?? 0} Hot',
                              style: PharmaLeadTheme.numericStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: PharmaLeadColors.clinicalTealBright,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiCard(String title, String value, String sub, Color accent, IconData icon) {
    return SizedBox(
      width: 215,
      child: AnimatedStatTile(
        label: title,
        value: value,
        subtitle: sub,
        icon: icon,
        accentColor: accent,
      ),
    );
  }

  Widget _buildBarChartCard({
    required String title,
    required List<dynamic> items,
    required String labelKey,
    required String valueKey,
    String? secondaryKey,
    double scaleDivisor = 1.0,
    required Color barColor,
    Color? secondaryColor,
  }) {
    final safeItems = items.take(6).toList();
    final hasNonZero = safeItems.any((raw) {
      final row = raw as Map;
      final v1 = (row[valueKey] as num?)?.toDouble() ?? 0.0;
      final v2 = secondaryKey != null ? ((row[secondaryKey] as num?)?.toDouble() ?? 0.0) : 0.0;
      return v1 > 0 || v2 > 0;
    });
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            icon: Icons.bar_chart_rounded,
            title: title,
            accentColor: barColor,
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 210,
            child: (safeItems.isEmpty || !hasNonZero)
                ? const Center(
                    child: Text(
                      'No telemetry data yet. Ingest real leads to populate charts.',
                      style: TextStyle(color: PharmaLeadColors.coldMuted),
                    ),
                  )
                : BarChart(
                    BarChartData(
                      gridData: const FlGridData(show: true),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            getTitlesWidget: (val, _) {
                              final idx = val.toInt();
                              if (idx < 0 || idx >= safeItems.length) {
                                return const SizedBox.shrink();
                              }
                              final raw = (safeItems[idx] as Map)[labelKey]?.toString() ?? '';
                              final short = raw.length > 9 ? raw.substring(0, 9) : raw;
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(short, style: const TextStyle(fontSize: 9)),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: List.generate(safeItems.length, (i) {
                        final row = safeItems[i] as Map;
                        final v1 = ((row[valueKey] as num?)?.toDouble() ?? 0.0) / scaleDivisor;
                        final rods = [
                          BarChartRodData(
                            toY: v1,
                            color: barColor,
                            width: secondaryKey != null ? 10 : 16,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ];
                        if (secondaryKey != null && secondaryColor != null) {
                          final v2 =
                              ((row[secondaryKey] as num?)?.toDouble() ?? 0.0) / scaleDivisor;
                          rods.add(
                            BarChartRodData(
                              toY: v2,
                              color: secondaryColor,
                              width: 10,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          );
                        }
                        return BarChartGroupData(x: i, barRods: rods);
                      }),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
