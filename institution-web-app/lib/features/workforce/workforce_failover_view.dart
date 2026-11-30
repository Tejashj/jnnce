import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class WorkforceFailoverView extends ConsumerStatefulWidget {
  const WorkforceFailoverView({super.key});

  @override
  ConsumerState<WorkforceFailoverView> createState() => _WorkforceFailoverViewState();
}

class _WorkforceFailoverViewState extends ConsumerState<WorkforceFailoverView> {
  String? _failoverBanner;

  Future<void> _toggleRep(Map<String, dynamic> rep, bool newAvailable) async {
    try {
      final res = await ref
          .read(apiClientProvider)
          .toggleRepAvailability(rep['id'].toString(), newAvailable);
      await ref.read(institutionAppProvider.notifier).refreshData();
      setState(() {
        _failoverBanner = newAvailable
            ? '${rep['name']} marked Available.'
            : '${rep['name']} set On Leave — ${res['failover_reassigned_count'] ?? 0} lead(s) cascaded to backup reps.';
      });
    } catch (e) {
      setState(() => _failoverBanner = 'Failover toggle failed: $e');
    }
  }

  Future<void> _showAddRepDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final specialtyCtrl = TextEditingController();
    final territoryCtrl = TextEditingController();
    final latCtrl = TextEditingController();
    final lngCtrl = TextEditingController();
    final capCtrl = TextEditingController(text: '50');
    String selectedTrack = 'MR_Rx';
    String? dialogError;
    bool saving = false;

    final createdName = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add Sales Rep'),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Full Name *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Work Email *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Phone',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: selectedTrack,
                    decoration: const InputDecoration(
                      labelText: 'Field Track *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const [
                      DropdownMenuItem(value: 'MR_Rx', child: Text('MR_Rx (Clinical Rep)')),
                      DropdownMenuItem(value: 'Trade_OTC', child: Text('Trade_OTC (Retail Trade)')),
                    ],
                    onChanged: (val) => setDialogState(() => selectedTrack = val ?? 'MR_Rx'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: specialtyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Specialty (comma-separated)',
                      hintText: 'e.g. Cardiology, General_Medicine',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: territoryCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Territory Zone *',
                      hintText: 'e.g. Bengaluru_Central',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: latCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                          decoration: const InputDecoration(
                            labelText: 'Latitude',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: lngCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                          decoration: const InputDecoration(
                            labelText: 'Longitude',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: capCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Max Lead Capacity',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 10),
                    Text(dialogError!, style: const TextStyle(color: Color(0xFFFB7185), fontSize: 12)),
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
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final name = nameCtrl.text.trim();
                      final email = emailCtrl.text.trim();
                      final territory = territoryCtrl.text.trim();
                      if (name.isEmpty || email.isEmpty || territory.isEmpty) {
                        setDialogState(() => dialogError = 'Name, email, and territory are required.');
                        return;
                      }
                      setDialogState(() {
                        saving = true;
                        dialogError = null;
                      });
                      try {
                        await ref.read(institutionAppProvider.notifier).createSalesRep({
                          'name': name,
                          'email': email,
                          if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
                          'track': selectedTrack,
                          'specialty': specialtyCtrl.text.trim().isNotEmpty
                              ? specialtyCtrl.text.trim()
                              : (selectedTrack == 'Trade_OTC' ? 'OTC_Retail' : 'General_Medicine'),
                          'territory': territory,
                          if (double.tryParse(latCtrl.text.trim()) != null)
                            'latitude': double.parse(latCtrl.text.trim()),
                          if (double.tryParse(lngCtrl.text.trim()) != null)
                            'longitude': double.parse(lngCtrl.text.trim()),
                          'max_capacity': int.tryParse(capCtrl.text.trim()) ?? 50,
                        });
                        if (ctx.mounted) Navigator.of(ctx).pop(name);
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          dialogError = 'Failed to add rep: $e';
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Onboard Rep'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    emailCtrl.dispose();
    phoneCtrl.dispose();
    specialtyCtrl.dispose();
    territoryCtrl.dispose();
    latCtrl.dispose();
    lngCtrl.dispose();
    capCtrl.dispose();

    if (createdName != null && mounted) {
      setState(() => _failoverBanner = 'Onboarded sales rep "$createdName".');
    }
  }

  @override
  Widget build(BuildContext context) {
    final reps = ref.watch(institutionAppProvider).reps;
    final rxReps = reps.where((r) => r['role_type'] == 'MR_Rx').toList();
    final otcReps = reps.where((r) => r['role_type'] == 'Trade_OTC').toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SectionHeader(
          icon: Icons.groups_outlined,
          title: 'Sales Team & Leave (${reps.length} registered)',
          subtitle: 'Manage field reps, monitor capacity, and toggle availability to auto-reroute leads when someone is on leave.',
          accentColor: PharmaLeadColors.textSecondary,
          trailing: FilledButton.icon(
            onPressed: _showAddRepDialog,
            icon: const Icon(Icons.person_add, size: 18),
            label: const Text('Add Sales Rep'),
          ),
        ),
        const SizedBox(height: 14),
        if (_failoverBanner != null)
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
            child: Text(
              _failoverBanner!,
              style: const TextStyle(color: PharmaLeadColors.clinicalTealBright),
            ),
          ),
        _buildGroup('CLINICAL MEDICAL REPRESENTATIVES (MR_RX)', rxReps),
        const SizedBox(height: 20),
        _buildGroup('OTC RETAIL TRADE EXECUTIVES (TRADE_OTC)', otcReps),
      ],
    );
  }

  Widget _buildGroup(String title, List<Map<String, dynamic>> group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          icon: Icons.badge_outlined,
          title: '$title (${group.length})',
          accentColor: PharmaLeadColors.clinicalTealBright,
        ),
        const SizedBox(height: 10),
        if (group.isEmpty)
          const Text(
            'No reps registered in this track yet. Click "Add Sales Rep" to onboard field reps.',
            style: TextStyle(color: PharmaLeadColors.textSecondary),
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: group.map((rep) {
              final active = (rep['active_lead_count'] as num?)?.toInt() ?? 0;
              final maxCap = (rep['max_capacity'] as num?)?.toInt() ?? 50;
              final winRate = ((rep['historical_win_rate'] as num?)?.toDouble() ?? 0.3) * 100;
              final isAvail = rep['is_available'] == true;
              final statusClr =
                  isAvail ? PharmaLeadColors.clinicalTealBright : PharmaLeadColors.hotCritical;

              return SizedBox(
                width: 290,
                child: GlassCard(
                  padding: const EdgeInsets.all(14),
                  borderColor: statusClr.withValues(alpha: 0.35),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  rep['name']?.toString() ?? '',
                                  style: const TextStyle(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  rep['territory_zone']?.toString() ?? '',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: PharmaLeadColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Switch(
                            value: isAvail,
                            activeThumbColor: PharmaLeadColors.clinicalTealBright,
                            onChanged: (val) => _toggleRep(rep, val),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Capacity: $active / $maxCap',
                            style: PharmaLeadTheme.numericStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: PharmaLeadColors.textPrimary,
                            ),
                          ),
                          StatusBadge(
                            label: 'Win ${winRate.toStringAsFixed(0)}%',
                            color: PharmaLeadColors.infoSky,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          minHeight: 7,
                          value: (active / (maxCap > 0 ? maxCap : 1)).clamp(0.0, 1.0),
                          backgroundColor: PharmaLeadColors.inputFill,
                          color: statusClr,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }
}
