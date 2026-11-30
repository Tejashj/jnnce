import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/rep_auth_provider.dart';
import '../../models/lead_model.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import '../detailing/action_drawer_screen.dart';

class TerritoryScreen extends ConsumerStatefulWidget {
  const TerritoryScreen({super.key});

  @override
  ConsumerState<TerritoryScreen> createState() => _TerritoryScreenState();
}

class _TerritoryScreenState extends ConsumerState<TerritoryScreen> {
  String _trackFilter = 'All';
  String _priorityFilter = 'All';
  String? _quickAddBanner;
  final Map<String, String> _checkedInVisits = {};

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

  String _formatSlaCountdown(LeadItem lead) {
    if (lead.slaBreached) return 'SLA BREACHED';
    if (lead.slaDeadlineAt == null) return '2h 00m SLA';
    final deadline = DateTime.tryParse(lead.slaDeadlineAt!);
    if (deadline == null) return '2h SLA';
    final diff = deadline.difference(DateTime.now().toUtc());
    if (diff.isNegative) return 'SLA BREACHED';
    final mins = diff.inMinutes;
    if (mins >= 60) {
      return '${mins ~/ 60}h ${mins % 60}m left';
    }
    return '${mins}m left';
  }

  Future<void> _openQuickAddLeadSheet(RepAppState state, RepAppNotifier notifier) async {
    final nameCtrl = TextEditingController();
    final orgCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    String track = state.activeRole.trackType;
    String specialty = track == 'OTC' ? 'Retail_Pharmacy' : 'Cardiology';
    String hub = _cityHubs.keys.contains(state.repTerritory)
        ? state.repTerritory
        : 'Bengaluru Central';
    String? sheetError;
    bool saving = false;

    final resultMsg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PharmaLeadColors.surfaceModal,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(
                  icon: Icons.person_add_alt_1,
                  title: 'Quick Add Field Lead',
                  subtitle: 'Syncs directly or queues offline in SQLite if signal drops.',
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Doctor / Pharmacy Contact Name *',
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
                        decoration: const InputDecoration(labelText: 'Track *', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'Rx', child: Text('Rx (Clinical)')),
                          DropdownMenuItem(value: 'OTC', child: Text('OTC (Trade)')),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setSheetState(() {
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
                        decoration: const InputDecoration(labelText: 'Specialty *', isDense: true),
                        items: _specialties
                            .map((s) => DropdownMenuItem(
                                  value: s,
                                  child: Text(s.replaceAll('_', ' ')),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheetState(() => specialty = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: hub,
                  decoration: InputDecoration(
                    labelText: 'City Hub (Auto GPS)',
                    helperText:
                        'GPS: ${_cityHubs[hub]!.$1.toStringAsFixed(4)}, ${_cityHubs[hub]!.$2.toStringAsFixed(4)}',
                    isDense: true,
                  ),
                  items: _cityHubs.keys
                      .map((h) => DropdownMenuItem(value: h, child: Text(h)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setSheetState(() => hub = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: orgCtrl,
                  decoration: InputDecoration(
                    labelText:
                        track == 'Rx' ? 'Hospital / Clinic Name *' : 'Pharmacy / Distributor Name *',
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
                        decoration: const InputDecoration(labelText: 'Phone', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email', isDense: true),
                      ),
                    ),
                  ],
                ),
                if (sheetError != null) ...[
                  const SizedBox(height: 8),
                  Text(sheetError!, style: const TextStyle(color: PharmaLeadColors.hotCritical, fontSize: 12)),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: saving
                        ? null
                        : () async {
                            final fullName = nameCtrl.text.trim();
                            final orgName = orgCtrl.text.trim();
                            if (fullName.isEmpty || orgName.isEmpty) {
                              setSheetState(
                                () => sheetError = 'Contact name and Hospital/Pharmacy are required.',
                              );
                              return;
                            }
                            final coords = _cityHubs[hub]!;
                            setSheetState(() {
                              saving = true;
                              sheetError = null;
                            });
                            final msg = await notifier.submitOrQueueLead({
                              'full_name': fullName,
                              'organization_name': orgName,
                              'organization_type': track == 'Rx' ? 'Hospital' : 'Pharmacy',
                              'track_type': track,
                              'specialty': specialty,
                              'city': hub.split(' ').first,
                              'city_zone': hub,
                              'lat': coords.$1,
                              'lng': coords.$2,
                              if (phoneCtrl.text.trim().isNotEmpty) 'phone': phoneCtrl.text.trim(),
                              if (emailCtrl.text.trim().isNotEmpty) 'email': emailCtrl.text.trim(),
                              'source': 'Mobile_Quick_Add',
                              'consent_verified': true,
                            });
                            if (ctx.mounted) Navigator.of(ctx).pop(msg);
                          },
                    icon: const Icon(Icons.check_circle_outline),
                    label: Text(saving ? 'Saving...' : 'Save Field Lead'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    nameCtrl.dispose();
    orgCtrl.dispose();
    phoneCtrl.dispose();
    emailCtrl.dispose();

    if (resultMsg != null && mounted) {
      setState(() => _quickAddBanner = resultMsg);
    }
  }

  Future<void> _checkInLead(LeadItem lead, RepAppNotifier notifier) async {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ts = '$hh:$mm';
    setState(() {
      _checkedInVisits[lead.id] = ts;
      _quickAddBanner = 'Checked in at ${lead.fullName} ($ts). Logging GPS visit...';
    });
    final msg = await notifier.submitOrQueueVoiceDebrief(
      leadId: lead.id,
      transcript: '1-Tap Beat Route Check-In at ${lead.organizationName} ($ts).',
      language: 'en',
    );
    if (mounted) {
      setState(() => _quickAddBanner = 'Visited ${lead.fullName} at $ts · $msg');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repAppProvider);
    final notifier = ref.read(repAppProvider.notifier);
    final baseLeads = _trackFilter == 'All' ? state.leads : state.leads.where((l) => l.trackType == _trackFilter).toList();
    final leads = baseLeads.where((l) => _priorityFilter == 'All' || l.priority == _priorityFilter).toList()
      ..sort((a, b) => b.mlScore.compareTo(a.mlScore));
    final nearbyStockouts = state.nearbyStockouts2km;
    final visitedCount = leads.where((l) => _checkedInVisits.containsKey(l.id)).length;
    final remainingCount = (leads.length - visitedCount).clamp(0, leads.length);
    final hotCount = leads.where((l) => l.priority == 'Hot').length;
    final warmCount = leads.where((l) => l.priority == 'Warm').length;
    final coldCount = leads.where((l) => l.priority == 'Cold').length;

    return RefreshIndicator(
      color: PharmaLeadColors.clinicalTeal,
      onRefresh: notifier.refreshData,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_quickAddBanner != null)
            GlassCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
              child: Text(
                _quickAddBanner!,
                style: const TextStyle(color: PharmaLeadColors.clinicalTealBright, fontSize: 12),
              ),
            ),
          GlassCard(
            margin: const EdgeInsets.only(bottom: 12),
            borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.55),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  icon: Icons.route_outlined,
                  title: "Today's Beat Route",
                  subtitle: '$visitedCount visited · $remainingCount stops remaining today',
                  accentColor: PharmaLeadColors.clinicalTealBright,
                  trailing: StatusBadge(
                    label: '$visitedCount / ${leads.length} Done',
                    color: visitedCount > 0
                        ? PharmaLeadColors.compliantGreen
                        : PharmaLeadColors.infoSky,
                  ),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: leads.isEmpty ? 0.0 : (visitedCount / leads.length).clamp(0.0, 1.0),
                    backgroundColor: PharmaLeadColors.inputFill,
                    color: PharmaLeadColors.compliantGreen,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusBadge(label: 'Hot: $hotCount', color: PharmaLeadColors.hotCritical),
                    StatusBadge(label: 'Warm: $warmCount', color: PharmaLeadColors.warmWarning),
                    StatusBadge(label: 'Cold: $coldCount', color: PharmaLeadColors.coldMuted),
                  ],
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 112,
                child: AnimatedStatTile(
                  label: 'Queue',
                  value: '${leads.length}',
                  icon: Icons.people_outline,
                  accentColor: PharmaLeadColors.clinicalTeal,
                ),
              ),
              SizedBox(
                width: 112,
                child: AnimatedStatTile(
                  label: '2km Alerts',
                  value: '${nearbyStockouts.length}',
                  icon: Icons.radar,
                  accentColor: nearbyStockouts.isNotEmpty
                      ? PharmaLeadColors.hotCritical
                      : PharmaLeadColors.compliantGreen,
                ),
              ),
              SizedBox(
                width: 112,
                child: AnimatedStatTile(
                  label: 'Offline Q',
                  value: '${state.pendingSyncCount}',
                  icon: Icons.cloud_sync_outlined,
                  accentColor: state.pendingSyncCount > 0
                      ? PharmaLeadColors.signalOrange
                      : PharmaLeadColors.clinicalTeal,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionHeader(
                  icon: Icons.my_location,
                  title: 'My Territory & Check-In',
                  subtitle: state.repTerritory.isNotEmpty
                      ? 'Showing your assigned leads in ${state.repTerritory}.'
                      : 'Filter doctor visits (Rx) and pharmacy visits (OTC).',
                  trailing: TextButton.icon(
                    onPressed: notifier.refreshGpsCoordinates,
                    icon: const Icon(Icons.refresh, size: 14),
                    label: Text(
                      '${state.currentLat.toStringAsFixed(2)}, ${state.currentLng.toStringAsFixed(2)}',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 11,
                        color: PharmaLeadColors.clinicalTealBright,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _openQuickAddLeadSheet(state, notifier),
                    icon: const Icon(Icons.person_add_alt_1, size: 18),
                    label: const Text('+ Quick Add Lead'),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _trackFilter,
                        decoration: const InputDecoration(labelText: 'Track', isDense: true),
                        items: const [
                          DropdownMenuItem(value: 'All', child: Text('All Tracks')),
                          DropdownMenuItem(value: 'Rx', child: Text('Rx (Clinical MR)')),
                          DropdownMenuItem(value: 'OTC', child: Text('OTC (Retail Trade)')),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          setState(() => _trackFilter = v);
                          if (v == 'Rx') {
                            notifier.switchRole(RepRoleProfile.mrRx);
                          } else if (v == 'OTC') {
                            notifier.switchRole(RepRoleProfile.tradeOtc);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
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
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (state.pendingSyncCount > 0 || !state.isOnline)
            GlassCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              borderColor: PharmaLeadColors.warmWarning.withValues(alpha: 0.6),
              child: Row(
                children: [
                  const StatusBadge(label: 'Offline Queued', icon: Icons.cloud_off),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${state.pendingSyncCount} action(s) queued in SQLite',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: PharmaLeadColors.warmWarning,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: state.isSyncing ? null : () => notifier.syncPendingQueue(),
                    child: Text(state.isSyncing ? 'Syncing...' : 'Sync Now'),
                  ),
                ],
              ),
            ),
          if (nearbyStockouts.isNotEmpty)
            GlassCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              borderColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.65),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.radar, color: PharmaLeadColors.hotCritical, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '2 KM MICRO-CLUSTER STOCKOUT ALERT',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: PharmaLeadColors.hotCritical,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${nearbyStockouts.first.pharmacyName} (${nearbyStockouts.first.skuCode}) — ${nearbyStockouts.first.shortageLevel} Shortage within 2 km.',
                          style: const TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SectionHeader(
            icon: Icons.alt_route,
            title: '${state.activeRole.trackType} Priority Queue',
            subtitle: '${leads.length} active account(s) sorted by ML score',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 10),
          if (leads.isEmpty)
            GlassCard(
              padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 16),
              child: const Center(
                child: Text(
                  'No leads assigned for this track yet. Pull down to sync.',
                  style: TextStyle(color: PharmaLeadColors.textSecondary),
                ),
              ),
            )
          else
            ...leads.map((lead) {
              final distKm = haversineKm(
                state.currentLat,
                state.currentLng,
                lead.lat,
                lead.lng,
              );
              final visitedAt = _checkedInVisits[lead.id];
              return GlassCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: EdgeInsets.zero,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => ActionDrawerScreen(lead: lead)),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            StatusBadge(
                              label: '${lead.priority} · ${lead.mlScore.toStringAsFixed(0)}',
                            ),
                            const SizedBox(width: 8),
                            StatusBadge(label: lead.trackType),
                            if (visitedAt != null) ...[
                              const SizedBox(width: 8),
                              StatusBadge(
                                label: 'Visited $visitedAt',
                                color: PharmaLeadColors.compliantGreen,
                                icon: Icons.check_circle_outline,
                              ),
                            ],
                            const Spacer(),
                            Text(
                              _formatSlaCountdown(lead),
                              style: PharmaLeadTheme.numericStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: lead.slaBreached
                                    ? PharmaLeadColors.hotCritical
                                    : PharmaLeadColors.signalOrange,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          lead.fullName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: PharmaLeadColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${lead.organizationName} · ${lead.specialty.replaceAll('_', ' ')}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: PharmaLeadColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(
                              Icons.near_me_outlined,
                              size: 14,
                              color: PharmaLeadColors.clinicalTeal,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                '${distKm.toStringAsFixed(1)} km away · ${lead.cityZone}',
                                overflow: TextOverflow.ellipsis,
                                style: PharmaLeadTheme.numericStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: PharmaLeadColors.textSecondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.tonalIcon(
                              onPressed: () => _checkInLead(lead, notifier),
                              icon: Icon(
                                visitedAt != null ? Icons.verified : Icons.pin_drop_outlined,
                                size: 15,
                              ),
                              label: Text(visitedAt != null ? 'Checked In' : 'Check In'),
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, color: PharmaLeadColors.coldMuted),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
