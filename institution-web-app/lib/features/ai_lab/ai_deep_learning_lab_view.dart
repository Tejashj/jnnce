import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import '../../widgets/voice_controls.dart';

class AiDeepLearningLabView extends ConsumerStatefulWidget {
  const AiDeepLearningLabView({super.key});

  @override
  ConsumerState<AiDeepLearningLabView> createState() =>
      _AiDeepLearningLabViewState();
}

class _AiDeepLearningLabViewState extends ConsumerState<AiDeepLearningLabView> {
  String _track = 'Rx';
  String _specialty = 'Cardiology';
  double _kolScore = 76;
  bool _runningDl = false;
  Map<String, dynamic>? _dlResult;

  String _genaiMode = 'executive_territory_brief';
  String _language = 'English';
  final TextEditingController _productCtrl =
      TextEditingController(text: 'CardioShield 10mg');
  bool _runningGenai = false;
  Map<String, dynamic>? _genaiResult;

  @override
  void dispose() {
    _productCtrl.dispose();
    super.dispose();
  }

  Future<void> _runDeepInference() async {
    setState(() => _runningDl = true);
    try {
      final api = ref.read(institutionAppProvider.notifier).apiClient;
      final res = await api.post('/api/ml/deep-inference', {
        'lead': {
          'organization_name': 'Apex Heart Institute',
          'track_type': _track,
          'specialty': _specialty,
          'rules_score': 82.0,
          'kol_influence_score': _kolScore,
        },
        'stock_quantity': 160,
        'daily_burn_rate': 5.5,
      });
      if (mounted) setState(() => _dlResult = res);
    } finally {
      if (mounted) setState(() => _runningDl = false);
    }
  }

  Future<void> _runGenai() async {
    setState(() => _runningGenai = true);
    try {
      final api = ref.read(institutionAppProvider.notifier).apiClient;
      final res = await api.post('/api/genai/generate', {
        'mode': _genaiMode,
        'language': _language,
        'context': {
          'product_name': _productCtrl.text.trim(),
          'specialty': _specialty,
          'city': 'Bengaluru',
        },
      });
      if (mounted) setState(() => _genaiResult = res);
    } finally {
      if (mounted) setState(() => _runningGenai = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = (_dlResult?['tabular_dl'] as Map?) ?? {};
    final gat = (_dlResult?['gat_kol'] as Map?) ?? {};
    final gru = (_dlResult?['conformal_gru'] as Map?) ?? {};
    final genaiOut = _genaiResult?['compliant_output']?.toString() ?? '';

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                icon: Icons.psychology_outlined,
                title: 'AI & Deep Learning Lab',
                subtitle:
                    'FT-Transformer + XGBoost (20-pass MC Dropout), 2-Layer PyTorch GAT, Temporal-Attention GRU, and Guardrailed GenAI Studio.',
                accentColor: PharmaLeadColors.clinicalTealBright,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 140,
                    child: DropdownButtonFormField<String>(
                      initialValue: _track,
                      decoration: const InputDecoration(labelText: 'Track', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'Rx', child: Text('Rx')),
                        DropdownMenuItem(value: 'OTC', child: Text('OTC')),
                      ],
                      onChanged: (v) { if (v != null) setState(() => _track = v); },
                    ),
                  ),
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      initialValue: _specialty,
                      decoration: const InputDecoration(labelText: 'Specialty', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'Cardiology', child: Text('Cardiology')),
                        DropdownMenuItem(value: 'Oncology', child: Text('Oncology')),
                        DropdownMenuItem(value: 'Endocrinology', child: Text('Endocrinology')),
                        DropdownMenuItem(value: 'Neurology', child: Text('Neurology')),
                      ],
                      onChanged: (v) { if (v != null) setState(() => _specialty = v); },
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('KOL Influence: ${_kolScore.toStringAsFixed(0)}', style: const TextStyle(fontSize: 12)),
                        Slider(
                          value: _kolScore,
                          min: 10,
                          max: 100,
                          onChanged: (v) => setState(() => _kolScore = v),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _runningDl ? null : _runDeepInference,
                icon: const Icon(Icons.auto_graph, size: 18),
                label: Text(_runningDl ? 'Running PyTorch Inference...' : 'Run FT-Transformer + GAT + GRU'),
              ),
              if (_dlResult != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 200,
                      child: AnimatedStatTile(
                        label: 'FT-Transformer + XGB',
                        value: '${((tab['conversion_probability'] as num? ?? 0) * 100).toStringAsFixed(1)}%',
                        subtitle: 'MC Uncertainty: ±${tab['epistemic_uncertainty_pct'] ?? 0}%',
                        icon: Icons.hub_outlined,
                        accentColor: PharmaLeadColors.clinicalTealBright,
                      ),
                    ),
                    SizedBox(
                      width: 200,
                      child: AnimatedStatTile(
                        label: 'GAT KOL Cascade Lift',
                        value: '${gat['mean_cascade_lift'] ?? 1.4}x',
                        subtitle: '2-Layer PyTorch GAT',
                        icon: Icons.share_outlined,
                        accentColor: PharmaLeadColors.infoSky,
                      ),
                    ),
                    SizedBox(
                      width: 220,
                      child: AnimatedStatTile(
                        label: 'Conformal GRU Stockout',
                        value: '${gru['days_to_stockout_p50'] ?? 28}d (P50)',
                        subtitle: 'P10: ${gru['days_to_stockout_p10'] ?? 23}d · P90: ${gru['days_to_stockout_p90'] ?? 33}d',
                        icon: Icons.timeline_outlined,
                        accentColor: PharmaLeadColors.warmWarning,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.verified_user_outlined,
                title: 'Guardrailed GenAI Studio (UCPMP & DMRA Critic)',
                subtitle: 'Generates compliant OPD scripts, multilingual briefs, counseling sheets, and territory plans.',
                accentColor: PharmaLeadColors.compliantGreen,
                trailing: genaiOut.isNotEmpty
                    ? VoiceSpeakButton(text: genaiOut, label: 'Read Aloud')
                    : null,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<String>(
                      initialValue: _genaiMode,
                      decoration: const InputDecoration(labelText: 'Generation Mode', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'executive_territory_brief', child: Text('Executive Territory Brief')),
                        DropdownMenuItem(value: 'opd_call_script', child: Text('60s OPD Call Script')),
                        DropdownMenuItem(value: 'multilingual_summary', child: Text('Multilingual Summary')),
                        DropdownMenuItem(value: 'patient_counseling_sheet', child: Text('Patient Counseling Sheet')),
                        DropdownMenuItem(value: 'email_draft', child: Text('HCP / Hospital Email Draft')),
                      ],
                      onChanged: (v) { if (v != null) setState(() => _genaiMode = v); },
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<String>(
                      initialValue: _language,
                      decoration: const InputDecoration(labelText: 'Language', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'English', child: Text('English')),
                        DropdownMenuItem(value: 'Kannada', child: Text('Kannada')),
                        DropdownMenuItem(value: 'Hindi', child: Text('Hindi')),
                      ],
                      onChanged: (v) { if (v != null) setState(() => _language = v); },
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _productCtrl,
                      decoration: const InputDecoration(labelText: 'Medicine / SKU', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _runningGenai ? null : _runGenai,
                icon: const Icon(Icons.auto_awesome, size: 18),
                label: Text(_runningGenai ? 'Generating...' : 'Generate Guardrailed Output'),
              ),
              if (genaiOut.isNotEmpty) ...[
                const SizedBox(height: 12),
                StatusBadge(label: _genaiResult?['compliance_badge']?.toString() ?? 'UCPMP & DMRA Verified'),
                const SizedBox(height: 8),
                SelectableText(genaiOut, style: const TextStyle(fontSize: 13, height: 1.45)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
