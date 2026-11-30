import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class ModelGovernanceView extends ConsumerStatefulWidget {
  const ModelGovernanceView({super.key});

  @override
  ConsumerState<ModelGovernanceView> createState() => _ModelGovernanceViewState();
}

class _ModelGovernanceViewState extends ConsumerState<ModelGovernanceView> {
  bool _retraining = false;
  String? _retrainMessage;

  Future<void> _pickAndImportCsv(BuildContext context) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    if (file.bytes == null) return;
    final text = utf8.decode(file.bytes!, allowMalformed: true);
    await ref.read(institutionAppProvider.notifier).processCsvContent(file.name, text);
  }

  Future<void> _handleRetrain() async {
    setState(() {
      _retraining = true;
      _retrainMessage = null;
    });
    try {
      final res = await ref.read(institutionAppProvider.notifier).retrainEnsemble();
      if (mounted) {
        setState(() {
          _retrainMessage =
              'Retrained ${res['model_version'] ?? 'ensemble'} · AUC ${res['roc_auc']} · Brier ${res['brier_score']} (${res['sample_count']} samples)';
        });
      }
    } catch (e) {
      if (mounted) setState(() => _retrainMessage = 'Retrain failed: $e');
    } finally {
      if (mounted) setState(() => _retraining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final notifier = ref.read(institutionAppProvider.notifier);
    final ml = state.mlMetrics;
    final val = (ml['validation_metrics'] as Map?) ?? {};
    final drift = (ml['drift'] as Map?) ?? {};
    final psi = (drift['psi'] as num?)?.toDouble() ?? 0.0;
    final k8sActive = (ml['kubernetes_active'] ?? state.health['kubernetes_active']) == true;
    final podName =
        (ml['pod_name'] ?? state.health['pod_name'])?.toString() ?? 'local-container';
    final ragChunks = (ml['rag_indexed_chunks'] as num?)?.toInt() ?? 0;
    final rocAucVal = (val['roc_auc'] as num?)?.toDouble() ?? 0.0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // ML Validation Metrics
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _metricCard('Precision', val['precision_score']),
            _metricCard('Recall', val['recall_score']),
            _metricCard('F1-Score', val['f1_score']),
            _metricCard('ROC-AUC', val['roc_auc']),
            _metricCard('Brier Score', val['brier_score']),
          ],
        ),

        const SizedBox(height: 16),

        // Deep Learning Ensemble, Hybrid RAG & Kubernetes Governance
        GlassCard(
          borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.55),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.hub_outlined,
                title: 'Deep Learning Ensemble & Hybrid RAG Governance',
                subtitle: 'XGBoost + PyTorch Stacking · Dense+BM25+RRF Vector Store',
                accentColor: PharmaLeadColors.infoSky,
                trailing: StatusBadge(
                  label: k8sActive ? 'K8s · $podName' : 'Docker · $podName',
                  color: k8sActive
                      ? PharmaLeadColors.compliantGreen
                      : PharmaLeadColors.clinicalTealBright,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  StatusBadge(
                    label:
                        'Ensemble: ${ml['ml_ensemble'] ?? 'xgboost_pytorch_stacked'} · AUC ${rocAucVal.toStringAsFixed(4)}',
                    color: PharmaLeadColors.clinicalTealBright,
                  ),
                  StatusBadge(
                    label: 'RAG (${ml['rag_mode'] ?? 'hybrid_neural_rrf'}): $ragChunks Vectors',
                    color: PharmaLeadColors.infoSky,
                  ),
                  FilledButton.icon(
                    onPressed: _retraining ? null : _handleRetrain,
                    icon: const Icon(Icons.model_training, size: 18),
                    label: Text(
                      _retraining
                          ? 'Retraining Ensemble...'
                          : 'Retrain Neural + XGBoost Ensemble',
                    ),
                  ),
                ],
              ),
              if (_retrainMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _retrainMessage!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: PharmaLeadColors.clinicalTealBright,
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // PSI Drift Gauge & RLHF Feedback Counters
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.monitor_heart_outlined,
                title: 'PSI DRIFT GAUGE & RLHF FEEDBACK',
                accentColor: PharmaLeadColors.warmWarning,
                trailing: StatusBadge(
                  label: 'PSI: ${psi.toStringAsFixed(4)} (${drift['drift_status'] ?? 'Normal'})',
                  color: psi >= 0.25
                      ? PharmaLeadColors.hotCritical
                      : PharmaLeadColors.clinicalTealBright,
                ),
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (psi / 0.35).clamp(0.0, 1.0),
                  minHeight: 10,
                  backgroundColor: PharmaLeadColors.inputFill,
                  color: psi >= 0.25
                      ? PharmaLeadColors.hotCritical
                      : PharmaLeadColors.clinicalTealBright,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Model: ${ml['model_version'] ?? 'xgb-calibrated-v1.0.0'} · Positive Feedback: ${ml['feedback_positive'] ?? 0} · Negative: ${ml['feedback_negative'] ?? 0}',
                style: PharmaLeadTheme.numericStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: PharmaLeadColors.textSecondary,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Cross-Platform Dropzone CSV Importer + Reconciliation Drawer
        GlassCard(
          borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                icon: Icons.upload_file_outlined,
                title: 'Bulk CSV Lead Importer',
                subtitle: 'Upload spreadsheets of doctor or pharmacy leads to score and assign them automatically.',
                accentColor: PharmaLeadColors.clinicalTealBright,
              ),
              const SizedBox(height: 8),
              Text(
                notifier.supportsDirectoryWatch
                    ? 'Watching local folder: ${state.dropzoneDirPath}'
                    : 'Mode: Cross-platform File Picker (Select CSV files)',
                style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _pickAndImportCsv(context),
                icon: const Icon(Icons.upload_file),
                label: const Text('Pick & Upload CSV File'),
              ),

              if (state.dropzoneLogs.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Processed Files',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                ),
                const SizedBox(height: 6),
                ...state.dropzoneLogs.map(
                  (log) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(log.fileName),
                    subtitle: Text(
                      'Clean: ${log.cleanCount} · Malformed: ${log.malformedCount} · ${log.status}',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: PharmaLeadColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],

              if (state.malformedCsvRows.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Reconciliation Drawer (Malformed Rows)',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    color: PharmaLeadColors.hotCritical,
                  ),
                ),
                const SizedBox(height: 6),
                ...state.malformedCsvRows.map(
                  (m) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: PharmaLeadColors.hotCritical.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: PharmaLeadColors.hotCritical.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      '${m.fileName} Row #${m.rowNumber}: ${m.errors.join('; ')}',
                      style: const TextStyle(fontSize: 11, color: PharmaLeadColors.hotCritical),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _metricCard(String label, dynamic val) {
    final numVal = (val as num?)?.toDouble() ?? 0.0;
    return SizedBox(
      width: 175,
      child: AnimatedStatTile(
        label: label,
        value: numVal.toStringAsFixed(4),
        accentColor: PharmaLeadColors.clinicalTealBright,
        icon: Icons.analytics_outlined,
      ),
    );
  }
}
