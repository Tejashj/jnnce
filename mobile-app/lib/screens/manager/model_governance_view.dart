import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

class ModelGovernanceView extends ConsumerWidget {
  const ModelGovernanceView({super.key});

  Future<void> _pickAndImportCsv(BuildContext context, WidgetRef ref) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return;
    final file = result.files.first;
    if (file.bytes == null) return;
    final text = utf8.decode(file.bytes!, allowMalformed: true);
    await ref.read(fieldAppProvider.notifier).processCsvContent(file.name, text);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(fieldAppProvider);
    final notifier = ref.read(fieldAppProvider.notifier);
    final ml = state.mlMetrics;
    final val = (ml['validation_metrics'] as Map?) ?? {};
    final drift = (ml['drift'] as Map?) ?? {};
    final psi = (drift['psi'] as num?)?.toDouble() ?? 0.0;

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

        // PSI Drift Gauge & RLHF Feedback Counters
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'PSI DRIFT GAUGE & RLHF FEEDBACK',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFF59E0B),
                    ),
                  ),
                  Text(
                    'PSI: ${psi.toStringAsFixed(4)} (${drift['drift_status'] ?? 'Normal'})',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF14B8A6)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (psi / 0.35).clamp(0.0, 1.0),
                minHeight: 10,
                backgroundColor: const Color(0xFF141C2B),
                color: psi >= 0.25 ? const Color(0xFFFB7185) : const Color(0xFF14B8A6),
              ),
              const SizedBox(height: 10),
              Text(
                'Model: ${ml['model_version'] ?? 'xgb-calibrated-v1.0.0'} · Positive Feedback: ${ml['feedback_positive'] ?? 0} · Negative: ${ml['feedback_negative'] ?? 0}',
                style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Cross-Platform Dropzone CSV Importer + Reconciliation Drawer
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D131E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF14B8A6)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'DESKTOP / WEB DROPZONE CSV IMPORTER & RECONCILIATION',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF14B8A6),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                notifier.supportsDirectoryWatch
                    ? 'Watching local folder: ${state.dropzoneDirPath}'
                    : 'Mode: Cross-platform File Picker + Bundled Demo CSV Assets',
                style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF59E0B),
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () => notifier.seedBundledSampleCsvs(),
                    icon: const Icon(Icons.playlist_add_check),
                    label: const Text('Seed Demo Dropzone CSVs'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pickAndImportCsv(context, ref),
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Pick CSV File'),
                  ),
                ],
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
                      style: const TextStyle(fontSize: 11),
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
                    color: Color(0xFFFB7185),
                  ),
                ),
                const SizedBox(height: 6),
                ...state.malformedCsvRows.map(
                  (m) => Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2B121B),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${m.fileName} Row #${m.rowNumber}: ${m.errors.join('; ')}',
                      style: const TextStyle(fontSize: 11, color: Color(0xFFFECDD3)),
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
    return Container(
      width: 170,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF0D131E),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1F2A3C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
          const SizedBox(height: 6),
          Text(
            numVal.toStringAsFixed(4),
            style: const TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Color(0xFF14B8A6),
            ),
          ),
        ],
      ),
    );
  }
}
