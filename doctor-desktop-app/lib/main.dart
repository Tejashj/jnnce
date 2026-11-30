import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/doctor_auth_provider.dart';
import 'auth/doctor_auth_screen.dart';
import 'features/consultation/patient_consultation_view.dart';
import 'features/consultation/patient_history_view.dart';
import 'features/drug_safety/doctor_drug_safety_view.dart';
import 'features/pharmacovigilance/doctor_safety_msl_view.dart';
import 'services/firebase_client.dart';
import 'theme/pharmalead_theme.dart';
import 'theme/pharmalead_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DesktopFirebaseClient.ensureInitialized();
  runApp(const ProviderScope(child: PharmaLeadDoctorDesktopApp()));
}

class PharmaLeadDoctorDesktopApp extends StatelessWidget {
  const PharmaLeadDoctorDesktopApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaLead MD — Clinical Decision & Safety Workstation',
      debugShowCheckedModeBanner: false,
      theme: PharmaLeadTheme.darkTheme,
      home: const DoctorWorkstationShell(),
    );
  }
}

class DoctorWorkstationShell extends ConsumerStatefulWidget {
  const DoctorWorkstationShell({super.key});

  @override
  ConsumerState<DoctorWorkstationShell> createState() => _DoctorWorkstationShellState();
}

class _DoctorWorkstationShellState extends ConsumerState<DoctorWorkstationShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(doctorAppProvider.notifier).initialize();
    });
  }

  Future<void> _openApiSettingsDialog() async {
    final currentUrl = ref.read(doctorAppProvider).apiBaseUrl;
    final controller = TextEditingController(text: currentUrl);

    final selectedUrl = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D131E),
        title: const Text('Backend FastAPI Endpoint'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'FastAPI Base URL',
            hintText: 'http://localhost:8000',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Save & Connect'),
          ),
        ],
      ),
    );

    if (selectedUrl != null && selectedUrl.isNotEmpty) {
      await ref.read(doctorAppProvider.notifier).setApiBaseUrl(selectedUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(doctorAppProvider);
    if (!state.isAuthenticated) {
      return DoctorAuthScreen(onOpenEndpointDialog: _openApiSettingsDialog);
    }

    if (state.pendingTabIndex != null && state.pendingTabIndex != _selectedIndex) {
      final target = state.pendingTabIndex!.clamp(0, 3);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _selectedIndex = target);
        ref.read(doctorAppProvider.notifier).clearPendingTab();
      });
    }

    const views = <Widget>[
      PatientConsultationView(),
      PatientHistoryView(),
      DoctorDrugSafetyView(),
      DoctorSafetyMslView(),
    ];

    final docName = state.doctorName.isNotEmpty ? state.doctorName : 'Clinician';
    final docSub = [
      if (state.doctorSeniority.isNotEmpty) state.doctorSeniority,
      if (state.doctorKmcRegNo.isNotEmpty) state.doctorKmcRegNo,
      if (state.doctorHospital.isNotEmpty) state.doctorHospital,
    ].join(' · ');

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: PharmaLeadColors.surface,
                border: Border(bottom: BorderSide(color: PharmaLeadColors.hairlineBorder)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.local_hospital, color: PharmaLeadColors.clinicalTeal, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Clinical Workstation · $docName',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          docSub,
                          style: const TextStyle(
                            fontSize: 11,
                            color: PharmaLeadColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state.activeOrgName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: StatusBadge(
                        icon: Icons.apartment,
                        label: state.orgCode != null && state.orgCode!.isNotEmpty
                            ? '${state.activeOrgName} (${state.orgCode})'
                            : state.activeOrgName,
                        color: PharmaLeadColors.clinicalTealBright,
                      ),
                    ),
                  IconButton(
                    tooltip: 'Sync Clinical Workspace',
                    onPressed: () => ref.read(doctorAppProvider.notifier).refreshData(),
                    icon: const Icon(Icons.sync, size: 20, color: PharmaLeadColors.textSecondary),
                  ),
                  IconButton(
                    tooltip: 'Backend Endpoint (${state.apiBaseUrl})',
                    onPressed: _openApiSettingsDialog,
                    icon: const Icon(Icons.tune, size: 20, color: PharmaLeadColors.textSecondary),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    onPressed: () => ref.read(doctorAppProvider.notifier).signOut(),
                    icon: const Icon(Icons.logout, size: 15),
                    label: const Text('Sign Out'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  NavigationRail(
                    extended: MediaQuery.of(context).size.width >= 1120,
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.medical_information_outlined),
                        label: Text('Treat Patient (Rx)'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.history_outlined),
                        label: Text('Patient History'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.medication_outlined),
                        label: Text('Drug & Dose Check'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.health_and_safety_outlined),
                        label: Text('Side Effects & Q&A'),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: views[_selectedIndex]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
