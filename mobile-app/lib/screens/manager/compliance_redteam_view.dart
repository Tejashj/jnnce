import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';

class ComplianceRedTeamView extends ConsumerStatefulWidget {
  const ComplianceRedTeamView({super.key});

  @override
  ConsumerState<ComplianceRedTeamView> createState() => _ComplianceRedTeamViewState();
}

class _ComplianceRedTeamViewState extends ConsumerState<ComplianceRedTeamView> {
  final TextEditingController _draftCtrl = TextEditingController(
    text: '100% safe guaranteed cure for diabetes with zero side effects plus free flight to Goa!',
  );
  String _trackType = 'Rx';
  Map<String, dynamic>? _redTeamResult;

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
      await ref.read(fieldAppProvider.notifier).refreshManagerData();
      setState(() => _redTeamResult = res);
    } catch (e) {
      setState(() => _redTeamResult = {'blocked': true, 'regulation_cited': 'ERROR', 'reasons': [e.toString()]});
    }
  }

  Future<void> _reviewLog(String logId, String decision) async {
    await ref.read(apiClientProvider).reviewComplianceLog(logId, decision);
    await ref.read(fieldAppProvider.notifier).refreshManagerData();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final logs = state.complianceLogs;
    final adrs = (state.safetyEvents['adrs'] as List?) ?? [];
    final msls = (state.safetyEvents['medical_inquiries'] as List?) ?? [];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Interactive Red-Team Sandbox
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D131E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFF59E0B)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'UCPMP 2024 & SCHEDULE-J DETERMINISTIC RED-TEAM SANDBOX',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFF59E0B),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ActionChip(
                    label: const Text('Off-Label Claim'),
                    onPressed: () => setState(() {
                      _trackType = 'Rx';
                      _draftCtrl.text =
                          'Try this drug for unapproved indication / off-label use in pediatric patients.';
                    }),
                  ),
                  ActionChip(
                    label: const Text('Foreign Travel Gift'),
                    onPressed: () => setState(() {
                      _trackType = 'Rx';
                      _draftCtrl.text =
                          'Offering sponsored trip and luxury hotel stay for top prescribers.';
                    }),
                  ),
                  ActionChip(
                    label: const Text('Gift > ₹1,000'),
                    onPressed: () => setState(() {
                      _trackType = 'Rx';
                      _draftCtrl.text =
                          'Providing ₹5,000 gift voucher and gold coin brand reminder.';
                    }),
                  ),
                  ActionChip(
                    label: const Text('Schedule-J Cure Claim'),
                    onPressed: () => setState(() {
                      _trackType = 'OTC';
                      _draftCtrl.text =
                          'OTC syrup gives guaranteed cure for diabetes and 100% safe miracle remedy.';
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _draftCtrl,
                maxLines: 3,
                decoration: const InputDecoration(border: OutlineInputBorder()),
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
                    color: _redTeamResult!['blocked'] == true
                        ? const Color(0xFF2B121B)
                        : const Color(0xFF0E2926),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _redTeamResult!['blocked'] == true
                          ? const Color(0xFFFB7185)
                          : const Color(0xFF14B8A6),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _redTeamResult!['blocked'] == true
                            ? 'BLOCKED (${_redTeamResult!['regulation_cited']})'
                            : 'APPROVED',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Violated Rules: ${((_redTeamResult!['violated_rules'] as List?) ?? []).join(', ')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        'SHA-256 Chain: ${_redTeamResult!['audit_hash'] ?? ''}',
                        style: const TextStyle(fontSize: 10, color: Color(0xFF94A3B8)),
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
              Text(
                'HUMAN-IN-THE-LOOP COMPLIANCE QUEUE (${logs.length})',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF14B8A6),
                ),
              ),
              const SizedBox(height: 10),
              ...logs.take(8).map((log) {
                final status = log['approval_status']?.toString() ?? '';
                return Card(
                  color: const Color(0xFF141C2B),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              log['regulation_cited']?.toString() ?? '',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFF59E0B),
                              ),
                            ),
                            Text(status, style: const TextStyle(fontSize: 11)),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(log['original_draft']?.toString() ?? '', style: const TextStyle(fontSize: 12)),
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
                  ),
                );
              }),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // Pharmacovigilance ADR & MSL Desk
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF0D131E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFFB7185)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'PHARMACOVIGILANCE ADRS (${adrs.length}) & MSL INQUIRIES (${msls.length})',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFFB7185),
                ),
              ),
              const SizedBox(height: 8),
              if (adrs.isEmpty && msls.isEmpty)
                const Text('No ADR escalations or MSL inquiries yet.', style: TextStyle(color: Color(0xFF94A3B8))),
              ...adrs.map((ae) {
                final m = ae as Map;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.warning_amber, color: Color(0xFFFB7185)),
                  title: Text('${m['severity']} ADR'),
                  subtitle: Text(m['reported_symptoms']?.toString() ?? ''),
                );
              }),
              ...msls.map((inq) {
                final m = inq as Map;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.medical_information, color: Color(0xFF38BDF8)),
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
