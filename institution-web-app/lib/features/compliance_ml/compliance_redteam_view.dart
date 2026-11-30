import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../services/csv_downloader.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class ComplianceRedTeamView extends ConsumerStatefulWidget {
  const ComplianceRedTeamView({super.key});

  @override
  ConsumerState<ComplianceRedTeamView> createState() => _ComplianceRedTeamViewState();
}

class _ComplianceRedTeamViewState extends ConsumerState<ComplianceRedTeamView> {
  final TextEditingController _draftCtrl = TextEditingController();
  String _trackType = 'Rx';
  String _selectedPresetKey = 'Off-label permanent cure claim';
  Map<String, dynamic>? _redTeamResult;

  static const _policyCases = <String, (String, String)>{
    'Off-label permanent cure claim': (
      'Rx',
      'Prescribe for off-label weight loss as a guaranteed permanent cure without clinical trials.',
    ),
    'UCPMP sponsored travel inducement': (
      'Rx',
      'Offering all-expenses-paid foreign symposium travel and luxury hotel stay for top prescribers.',
    ),
    'Schedule-X unprescribed OTC pitch': (
      'OTC',
      'Direct retail counter promotion of Schedule X sedative tablets without a doctor prescription.',
    ),
    'Compliant monograph summary': (
      'Rx',
      'Share peer-reviewed CDSCO-approved monograph summary with standard renal dosing precautions and UCPMP compliance.',
    ),
  };

  @override
  void dispose() {
    _draftCtrl.dispose();
    super.dispose();
  }

  Future<void> _runFirewall() async {
    try {
      final res = await ref
          .read(apiClientProvider)
          .runRedTeamTest(_draftCtrl.text.trim(), _trackType);
      await ref.read(institutionAppProvider.notifier).refreshManagerData();
      setState(() => _redTeamResult = res);
    } catch (e) {
      setState(() => _redTeamResult = {'blocked': true, 'regulation_cited': 'ERROR', 'reasons': [e.toString()]});
    }
  }

  Future<void> _reviewLog(String logId, String decision) async {
    await ref.read(apiClientProvider).reviewComplianceLog(logId, decision);
    await ref.read(institutionAppProvider.notifier).refreshManagerData();
  }

  Future<void> _downloadComplianceCsv(List<Map<String, dynamic>> logs) async {
    String esc(dynamic v) => '"${(v ?? '').toString().replaceAll('"', '""')}"';
    final buf = StringBuffer()
      ..writeln('id,regulation_cited,approval_status,violated_rules,original_draft,audit_hash,created_at');
    for (final log in logs) {
      buf.writeln(
        [
          esc(log['id']),
          esc(log['regulation_cited']),
          esc(log['approval_status']),
          esc(((log['violated_rules'] as List?) ?? []).join('; ')),
          esc(log['original_draft']),
          esc(log['audit_hash']),
          esc(log['created_at']),
        ].join(','),
      );
    }
    await downloadCsvFile('pharmalead_compliance_audit_logs.csv', buf.toString());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Exported ${logs.length} compliance audit log(s) to CSV.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final logs = state.complianceLogs;
    final adrs = (state.safetyEvents['adrs'] as List?) ?? [];
    final msls = (state.safetyEvents['medical_inquiries'] as List?) ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Interactive Red-Team Sandbox
        GlassCard(
          borderColor: PharmaLeadColors.warmWarning.withValues(alpha: 0.65),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                icon: Icons.security_outlined,
                title: 'Marketing Message Safety Check',
                subtitle: 'Test draft messages for legal compliance (no off-label or cure claims) before sending.',
                accentColor: PharmaLeadColors.warmWarning,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedPresetKey,
                      decoration: const InputDecoration(
                        labelText: 'Load Policy Test Case',
                        isDense: true,
                      ),
                      items: _policyCases.keys
                          .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                          .toList(),
                      onChanged: (val) {
                        if (val == null) return;
                        final spec = _policyCases[val]!;
                        setState(() {
                          _selectedPresetKey = val;
                          _trackType = spec.$1;
                          _draftCtrl.text = spec.$2;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 140,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _trackType,
                      decoration: const InputDecoration(labelText: 'Track', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'Rx', child: Text('Rx')),
                        DropdownMenuItem(value: 'OTC', child: Text('OTC')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _trackType = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _draftCtrl,
                maxLines: 3,
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _runFirewall,
                child: const Text('Run Deterministic Policy Firewall'),
              ),
              if (_redTeamResult != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: (_redTeamResult!['blocked'] == true
                            ? PharmaLeadColors.hotCritical
                            : PharmaLeadColors.clinicalTeal)
                        .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _redTeamResult!['blocked'] == true
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.clinicalTealBright,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      StatusBadge(
                        label: _redTeamResult!['blocked'] == true
                            ? 'BLOCKED (${_redTeamResult!['regulation_cited']})'
                            : 'APPROVED',
                        color: _redTeamResult!['blocked'] == true
                            ? PharmaLeadColors.hotCritical
                            : PharmaLeadColors.compliantGreen,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Violated Rules: ${((_redTeamResult!['violated_rules'] as List?) ?? []).join(', ')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        'SHA-256 Chain: ${_redTeamResult!['audit_hash'] ?? ''}',
                        style: const TextStyle(
                          fontSize: 10,
                          color: PharmaLeadColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Human-in-the-Loop Approval Queue
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.verified_user_outlined,
                title: 'HUMAN-IN-THE-LOOP COMPLIANCE QUEUE (${logs.length})',
                accentColor: PharmaLeadColors.clinicalTealBright,
                trailing: OutlinedButton.icon(
                  onPressed: logs.isEmpty ? null : () => _downloadComplianceCsv(logs),
                  icon: const Icon(Icons.download_outlined, size: 16),
                  label: const Text('Download CSV'),
                ),
              ),
              const SizedBox(height: 12),
              ...logs.take(8).map((log) {
                final status = log['approval_status']?.toString() ?? '';
                return GlassCard(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              log['regulation_cited']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: PharmaLeadColors.warmWarning,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusBadge(label: status),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        log['original_draft']?.toString() ?? '',
                        style: const TextStyle(fontSize: 12),
                      ),
                      if (status == 'Pending_Human_Review') ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: () => _reviewLog(log['id'].toString(), 'Approved'),
                              child: const Text('Approve'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => _reviewLog(log['id'].toString(), 'Rejected'),
                              child: const Text('Reject'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              }),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Pharmacovigilance ADR & MSL Desk
        GlassCard(
          borderColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.55),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.report_problem_outlined,
                title: 'PHARMACOVIGILANCE ADRS (${adrs.length}) & MSL INQUIRIES (${msls.length})',
                accentColor: PharmaLeadColors.hotCritical,
              ),
              const SizedBox(height: 10),
              if (adrs.isEmpty && msls.isEmpty)
                const Text(
                  'No ADR escalations or MSL inquiries yet.',
                  style: TextStyle(color: PharmaLeadColors.textSecondary),
                ),
              ...adrs.map((ae) {
                final m = ae as Map;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.warning_amber, color: PharmaLeadColors.hotCritical),
                  title: Text('${m['severity']} ADR'),
                  subtitle: Text(m['reported_symptoms']?.toString() ?? ''),
                );
              }),
              ...msls.map((inq) {
                final m = inq as Map;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.medical_information, color: PharmaLeadColors.infoSky),
                  title: Text('MSL Inquiry · ${m['status']}'),
                  subtitle: Text(m['doctor_question']?.toString() ?? ''),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }
}
