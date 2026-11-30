import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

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

  Future<void> _simulateSurge() async {
    try {
      final res = await ref.read(apiClientProvider).simulateSurge();
      await ref.read(fieldAppProvider.notifier).refreshData();
      setState(
        () => _bannerMsg =
            'Simulated Conference Surge: ${res['injected'] ?? 5} Rx & OTC leads injected.',
      );
    } catch (e) {
      setState(() => _bannerMsg = 'Surge failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final t = state.telemetry;
    final sourceAttr = (t['source_attribution'] as List?) ?? [];
    final funnel = (t['revenue_funnel'] as List?) ?? [];
    final territories = (t['territory_performance'] as List?) ?? [];

    return RefreshIndicator(
      color: const Color(0xFF14B8A6),
      onRefresh: () => ref.read(fieldAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Top Controls: Track Toggle + BI Query + Simulate Surge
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
                    .read(fieldAppProvider.notifier)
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
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black,
                ),
                onPressed: _simulateSurge,
                icon: const Icon(Icons.bolt),
                label: const Text('Simulate Conference Surge'),
              ),
            ],
          ),

          if (_biAnswer != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF14B8A6).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF14B8A6)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'BI Answer: $_biAnswer',
                      style: const TextStyle(color: Color(0xFF5EEAD4)),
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
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF141C2B),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Text(_bannerMsg!, style: const TextStyle(color: Color(0xFFFDE68A))),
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
                const Color(0xFF14B8A6),
              ),
              _kpiCard(
                'Conversion Rate',
                '${t['conversion_rate_pct'] ?? 0}%',
                '${t['hot_leads'] ?? 0} Hot leads',
                const Color(0xFF34D399),
              ),
              _kpiCard(
                'Avg Assignment Speed',
                '<${t['avg_assignment_speed_sec'] ?? 1.4}s',
                'Multi-constraint solver',
                const Color(0xFF38BDF8),
              ),
              _kpiCard(
                'Pipeline Revenue',
                '₹${((t['pipeline_value_inr'] as num?) ?? 0).toStringAsFixed(0)}',
                'Active opportunities',
                const Color(0xFFF59E0B),
              ),
              _kpiCard(
                'SLA Breach Alerts',
                '${t['sla_breached_count'] ?? 0}',
                '${t['severe_adrs'] ?? 0} Severe ADRs',
                const Color(0xFFFB7185),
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
                  barColor: const Color(0xFF14B8A6),
                ),
                _buildBarChartCard(
                  title: 'RX VS OTC REVENUE FUNNEL (₹ IN K)',
                  items: funnel,
                  labelKey: 'stage',
                  valueKey: 'rx_value',
                  secondaryKey: 'otc_value',
                  scaleDivisor: 1000.0,
                  barColor: const Color(0xFF38BDF8),
                  secondaryColor: const Color(0xFFF59E0B),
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
                const Text(
                  'REGIONAL TERRITORY PERFORMANCE',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF38BDF8),
                  ),
                ),
                const SizedBox(height: 10),
                if (territories.isEmpty)
                  const Text('No territory telemetry yet.', style: TextStyle(color: Color(0xFF94A3B8)))
                else
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: territories.map((z) {
                      final m = Map<String, dynamic>.from(z as Map);
                      return Container(
                        width: 180,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141C2B),
                          borderRadius: BorderRadius.circular(10),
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
                              style: const TextStyle(fontSize: 11, color: Color(0xFF14B8A6)),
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

  Widget _kpiCard(String title, String value, String sub, Color accent) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0D131E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1F2A3C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: accent),
          ),
          const SizedBox(height: 4),
          Text(sub, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B))),
        ],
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
    return Container(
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
            title,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: barColor),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 210,
            child: safeItems.isEmpty
                ? const Center(
                    child: Text('Waiting for telemetry...', style: TextStyle(color: Color(0xFF64748B))),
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
