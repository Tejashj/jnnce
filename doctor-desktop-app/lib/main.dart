import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/doctor_auth_provider.dart';
import 'auth/doctor_auth_screen.dart';
import 'features/drug_safety/doctor_drug_safety_view.dart';
import 'features/peer_cases/doctor_peer_cases_view.dart';
import 'features/pharmacovigilance/doctor_safety_msl_view.dart';
import 'features/samples/doctor_samples_view.dart';
import 'services/firebase_client.dart';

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
      title: 'PharmaLead Clinical Workstation',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF06090F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF14B8A6),
          secondary: Color(0xFFF59E0B),
          surface: Color(0xFF0D131E),
          error: Color(0xFFFB7185),
        ),
        useMaterial3: true,
      ),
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

    const views = <Widget>[
      DoctorPeerCasesView(),
      DoctorDrugSafetyView(),
      DoctorSamplesView(),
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
              decoration: const BoxDecoration(
                color: Color(0xFF0A101A),
                border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.local_hospital, color: Color(0xFF14B8A6), size: 22),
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
                          style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                        ),
                      ],
                    ),
                  ),
                  if (state.activeOrgName.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Chip(
                        avatar: const Icon(Icons.apartment, size: 15, color: Color(0xFF14B8A6)),
                        label: Text(
                          state.orgCode != null && state.orgCode!.isNotEmpty
                              ? '${state.activeOrgName} (${state.orgCode})'
                              : state.activeOrgName,
                          style: const TextStyle(fontSize: 11),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  IconButton(
                    tooltip: 'Sync Clinical Workspace',
                    onPressed: () => ref.read(doctorAppProvider.notifier).refreshData(),
                    icon: const Icon(Icons.sync, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Backend Endpoint (${state.apiBaseUrl})',
                    onPressed: _openApiSettingsDialog,
                    icon: const Icon(Icons.tune, size: 20),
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
                    backgroundColor: const Color(0xFF0A101A),
                    extended: MediaQuery.of(context).size.width >= 1120,
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: (idx) => setState(() => _selectedIndex = idx),
                    selectedIconTheme: const IconThemeData(color: Color(0xFF14B8A6)),
                    selectedLabelTextStyle: const TextStyle(
                      color: Color(0xFF14B8A6),
                      fontWeight: FontWeight.w700,
                    ),
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.psychology_outlined),
                        label: Text('Peer Cases'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.medication_outlined),
                        label: Text('Drug Safety'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.inventory_2_outlined),
                        label: Text('Samples (UCPMP)'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.health_and_safety_outlined),
                        label: Text('ADR & MSL Desk'),
                      ),
                    ],
                  ),
                  const VerticalDivider(width: 1, color: Color(0xFF1E293B)),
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
