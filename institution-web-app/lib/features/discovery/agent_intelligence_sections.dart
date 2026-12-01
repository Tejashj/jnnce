import 'package:flutter/material.dart';

import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class AgentIntelligenceSections extends StatelessWidget {
  final Map<String, dynamic> leadJson;

  const AgentIntelligenceSections({super.key, required this.leadJson});

  static String _strOrFallback(dynamic val, [String fallback = 'Not disclosed']) {
    final s = val?.toString().trim() ?? '';
    return s.isEmpty || s.toLowerCase() == 'null' ? fallback : s;
  }

  static List<String> _strList(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    }
    return const [];
  }

  static Color _lossRiskColor(PharmaLeadPalette p, String risk) {
    switch (risk.toLowerCase()) {
      case 'high':
        return p.hotCritical;
      case 'medium':
        return p.warmWarning;
      default:
        return p.compliantGreen;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enrichment = (leadJson['enrichment_json'] as Map?) != null
        ? Map<String, dynamic>.from(leadJson['enrichment_json'] as Map)
        : const <String, dynamic>{};
    final classification = Map<String, dynamic>.from((enrichment['classification'] as Map?) ?? {});
    final potential = Map<String, dynamic>.from((enrichment['potential'] as Map?) ?? {});
    final assignment = Map<String, dynamic>.from((enrichment['assignment'] as Map?) ?? {});
    final nextAction = Map<String, dynamic>.from((enrichment['next_action'] as Map?) ?? {});
    final oppPred =
        Map<String, dynamic>.from((enrichment['opportunity_prediction'] as Map?) ?? {});

    final orgName = _strOrFallback(
      leadJson['organization_name'] ?? enrichment['organization_name'],
      'Account',
    );
    final website = _strOrFallback(
      enrichment['website'] ?? leadJson['source_provenance_url'],
    );
    final contactPerson = _strOrFallback(enrichment['public_contact_person']);
    final designation = _strOrFallback(enrichment['designation']);
    final email = _strOrFallback(enrichment['business_email'] ?? leadJson['email']);
    final phone = _strOrFallback(enrichment['business_phone'] ?? leadJson['phone']);

    final completeness = (enrichment['data_completeness_score'] as num?)?.toDouble();
    final entityType = _strOrFallback(
      classification['entity_type'],
      leadJson['organization_type']?.toString() ?? 'Unknown',
    );
    final classConf = (classification['confidence'] as num?)?.toDouble();
    final classEvidence = _strList(classification['evidence']);
    final services = _strList(enrichment['services']);
    final departments = _strList(enrichment['departments']);

    final overallPot = (potential['overall_score'] as num?)?.toDouble();
    final directScore = (potential['direct_score'] as num?)?.toDouble();
    final networkScore = (potential['network_score'] as num?)?.toDouble();
    final potPriority = _strOrFallback(potential['priority'], leadJson['priority']?.toString() ?? 'Warm');
    final networkConns = (enrichment['network_connections'] as List?) ?? [];
    final identifiedOpps = _strList(potential['identified_opportunities']);
    final recApproach = _strOrFallback(potential['recommended_approach'], '');

    final assignedRep = _strOrFallback(
      assignment['assigned_rep_name'] ?? leadJson['assigned_rep_name'],
      'Pending Rep Roster Match',
    );
    final matchScore = (assignment['match_score'] as num?)?.toDouble() ??
        ((assignment['routing_score'] as num?)?.toDouble() != null
            ? (assignment['routing_score'] as num).toDouble() * 100.0
            : null);
    final alignReasons = _strList(assignment['reasoning'] ?? assignment['alignment_reasons']);
    final workload = _strOrFallback(assignment['workload'], 'Live org roster');

    final actionType = _strOrFallback(nextAction['action_type'], 'Follow Up');
    final urgency = _strOrFallback(nextAction['urgency'], 'Normal');
    final timing = _strOrFallback(nextAction['recommended_timing'], 'Within 24h');
    final actionGoal = _strOrFallback(nextAction['action_goal'], '');
    final talkingPoint = _strOrFallback(nextAction['talking_point'], '');
    final researchTasks = _strList(nextAction['research_tasks']);

    final convScore = (oppPred['conversion_score'] as num?)?.toDouble() ??
        (oppPred['blended_conversion_score'] as num?)?.toDouble();
    final convCat = _strOrFallback(oppPred['conversion_category'], 'Standard');
    final lossRisk = _strOrFallback(oppPred['loss_risk'], 'Low');
    final posFactors = _strList(oppPred['positive_factors']);
    final riskFactors = _strList(oppPred['risk_factors']);
    final salesFocus = _strOrFallback(oppPred['recommended_sales_focus'], '');
    final explanation = _strOrFallback(oppPred['explanation'], '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Agent 1 & 2: Profile & Classification
        GlassCard(
          padding: const EdgeInsets.all(12),
          borderColor: p.clinicalTeal.withValues(alpha: 0.4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'AGENT 1 & 2 · PROFILE & CLASSIFICATION',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.clinicalTealBright,
                      ),
                    ),
                  ),
                  StatusBadge(label: entityType, color: p.infoSky),
                  if (completeness != null) ...[
                    const SizedBox(width: 6),
                    StatusBadge(
                      label:
                          '${(completeness <= 1.0 ? completeness * 100 : completeness).toStringAsFixed(0)}% Complete',
                      color: p.clinicalTealBright,
                    ),
                  ],
                  if (classConf != null) ...[
                    const SizedBox(width: 6),
                    StatusBadge(
                      label: 'Conf ${(classConf <= 1.0 ? classConf * 100 : classConf).toStringAsFixed(0)}%',
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(orgName, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textPrimary)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  SelectableText('Website: $website',
                      style: TextStyle(fontSize: 11, color: p.infoSky)),
                  Text('Contact: $contactPerson ($designation)',
                      style: TextStyle(fontSize: 11, color: p.textSecondary)),
                  Text('Email: $email',
                      style: TextStyle(fontSize: 11, color: p.textSecondary)),
                  Text('Phone: $phone',
                      style: TextStyle(fontSize: 11, color: p.textSecondary)),
                ],
              ),
              if (services.isNotEmpty || departments.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...departments.take(5).map((d) => StatusBadge(label: d)),
                    ...services.take(5).map((s) => StatusBadge(label: s, color: p.clinicalTealBright)),
                  ],
                ),
              ],
              if (classEvidence.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Evidence: ${classEvidence.join(' · ')}',
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Agent 3: Potential & Network Intelligence
        GlassCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'AGENT 3 · POTENTIAL & NETWORK INTELLIGENCE',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.warmWarning,
                      ),
                    ),
                  ),
                  StatusBadge(label: 'Priority: $potPriority'),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  StatusBadge(
                    label: 'Overall ${overallPot?.toStringAsFixed(0) ?? '--'}/100',
                    color: p.clinicalTealBright,
                  ),
                  StatusBadge(
                    label: 'Direct ${directScore?.toStringAsFixed(0) ?? '--'}',
                    color: p.infoSky,
                  ),
                  StatusBadge(
                    label: 'Network ${networkScore?.toStringAsFixed(0) ?? '--'}',
                    color: p.warmWarning,
                  ),
                ],
              ),
              if (networkConns.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: networkConns.take(4).map((c) {
                    final label = c is Map
                        ? '${c['entity'] ?? c['name'] ?? 'Partner'} (${c['relationship'] ?? c['type'] ?? 'Link'})'
                        : c.toString();
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.inputFill,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.hairlineBorder),
                      ),
                      child: Text(label, style: TextStyle(fontSize: 11, color: p.textPrimary)),
                    );
                  }).toList(),
                ),
              ],
              if (identifiedOpps.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Opportunities: ${identifiedOpps.join(' · ')}',
                  style: TextStyle(fontSize: 11, color: p.textPrimary),
                ),
              ],
              if (recApproach.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Recommended Approach: $recApproach',
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Agent 4: Sales Rep Assignment
        GlassCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'AGENT 4 · SALES REP ASSIGNMENT',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.infoSky,
                      ),
                    ),
                  ),
                  if (matchScore != null)
                    StatusBadge(
                      label: 'Match ${matchScore.toStringAsFixed(0)}%',
                      color: p.compliantGreen,
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Assigned Rep: $assignedRep · Workload: $workload',
                style: PharmaLeadTheme.numericStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  context: context,
                ),
              ),
              if (alignReasons.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  alignReasons.join(' · '),
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Agent 5: Next Best Action
        GlassCard(
          padding: const EdgeInsets.all(12),
          borderColor: p.signalOrange.withValues(alpha: 0.45),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'AGENT 5 · NEXT BEST ACTION',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.signalOrange,
                      ),
                    ),
                  ),
                  StatusBadge(label: actionType, color: p.signalOrange),
                  const SizedBox(width: 6),
                  StatusBadge(label: '$urgency · $timing'),
                ],
              ),
              if (actionGoal.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('Goal: $actionGoal',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
              ],
              if (talkingPoint.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('Talking Point: "$talkingPoint"',
                    style: TextStyle(fontSize: 12, color: p.textPrimary)),
              ],
              if (researchTasks.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  'Research Tasks: ${researchTasks.join(' · ')}',
                  style: TextStyle(fontSize: 11, color: p.textSecondary),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),

        // Agent 6: Opportunity Prediction
        GlassCard(
          padding: const EdgeInsets.all(12),
          borderColor: _lossRiskColor(p, lossRisk).withValues(alpha: 0.45),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'AGENT 6 · OPPORTUNITY PREDICTION',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: p.compliantGreen,
                      ),
                    ),
                  ),
                  if (convScore != null) ...[
                    StatusBadge(
                      label: 'Conversion ${convScore.toStringAsFixed(0)}/100 ($convCat)',
                      color: p.compliantGreen,
                    ),
                    const SizedBox(width: 6),
                  ],
                  StatusBadge(label: 'Loss Risk: $lossRisk', color: _lossRiskColor(p, lossRisk)),
                ],
              ),
              if (salesFocus.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('Sales Focus: $salesFocus',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textPrimary)),
              ],
              if (explanation.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(explanation,
                    style: TextStyle(fontSize: 11, color: p.textSecondary)),
              ],
              if (posFactors.isNotEmpty || riskFactors.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...posFactors.map((f) => StatusBadge(label: '+ $f', color: p.compliantGreen)),
                    ...riskFactors.map((f) => StatusBadge(label: '! $f', color: p.hotCritical)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
