import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/rep_auth_provider.dart';
import 'auth/rep_auth_screen.dart';
import 'features/capture/capture_hub_screen.dart';
import 'features/offline/sync_quotas_screen.dart';
import 'features/territory/territory_screen.dart';
import 'services/firebase_client.dart';
import 'theme/pharmalead_theme.dart';
import 'theme/pharmalead_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileFirebaseClient.ensureInitialized();
  runApp(const ProviderScope(child: PharmaLeadSalesMobileApp()));
}

class PharmaLeadSalesMobileApp extends StatelessWidget {
  const PharmaLeadSalesMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaLead Rep — Field Companion',
      debugShowCheckedModeBanner: false,
      theme: PharmaLeadTheme.darkTheme,
      home: const SalesCompanionShell(),
    );
  }
}

class SalesCompanionShell extends ConsumerStatefulWidget {
  const SalesCompanionShell({super.key});

  @override
  ConsumerState<SalesCompanionShell> createState() => _SalesCompanionShellState();
}

class _SalesCompanionShellState extends ConsumerState<SalesCompanionShell> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(repAppProvider.notifier).initialize();
    });
  }

  Future<void> _openApiSettingsDialog() async {
    final currentUrl = ref.read(repAppProvider).apiBaseUrl;
    final controller = TextEditingController(text: currentUrl);

    final selectedUrl = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D131E),
        title: const Text('Backend FastAPI Endpoint'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Default Android Emulator URL: http://10.0.2.2:8000',
              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'FastAPI Base URL',
                hintText: 'http://10.0.2.2:8000',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
      await ref.read(repAppProvider.notifier).setApiBaseUrl(selectedUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repAppProvider);
    if (!state.isAuthenticated) {
      return RepAuthScreen(onOpenEndpointDialog: _openApiSettingsDialog);
    }

    const tabs = <Widget>[
      TerritoryScreen(),
      CaptureHubScreen(),
      SyncQuotasScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Icon(Icons.health_and_safety, color: PharmaLeadColors.clinicalTeal, size: 22),
            const SizedBox(width: 8),
            const Text(
              'PharmaLead Rep',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            const Spacer(),
            StatusBadge(
              label: state.pendingSyncCount > 0
                  ? 'Offline Queued (${state.pendingSyncCount})'
                  : (state.isOnline ? 'Live Sync' : 'Offline'),
              icon: state.isOnline ? Icons.cloud_done_outlined : Icons.cloud_off,
            ),
            IconButton(
              tooltip: 'API Endpoint (${state.apiBaseUrl})',
              onPressed: _openApiSettingsDialog,
              icon: const Icon(Icons.tune, size: 20, color: PharmaLeadColors.textSecondary),
            ),
          ],
        ),
      ),
      drawer: Drawer(
        child: ListView(
          children: [
            DrawerHeader(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Icon(Icons.health_and_safety, color: PharmaLeadColors.clinicalTeal, size: 32),
                  const SizedBox(height: 8),
                  Text(
                    state.repName.isNotEmpty ? state.repName : 'Field Rep Companion',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    [
                      if (state.repTerritory.isNotEmpty) state.repTerritory,
                      if (state.activeOrgName.isNotEmpty)
                        state.orgCode != null && state.orgCode!.isNotEmpty
                            ? '${state.activeOrgName} (${state.orgCode})'
                            : state.activeOrgName,
                    ].join(' · '),
                    style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sync, color: PharmaLeadColors.clinicalTeal),
              title: const Text('Sync Territory & Offline Queue'),
              onTap: () async {
                Navigator.pop(context);
                await ref.read(repAppProvider.notifier).refreshData();
                await ref.read(repAppProvider.notifier).syncPendingQueue();
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune, color: PharmaLeadColors.infoSky),
              title: const Text('Configure Backend Endpoint'),
              onTap: () {
                Navigator.pop(context);
                _openApiSettingsDialog();
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: PharmaLeadColors.hotCritical),
              title: const Text('Sign Out'),
              onTap: () {
                Navigator.pop(context);
                ref.read(repAppProvider.notifier).signOut();
              },
            ),
          ],
        ),
      ),
      body: IndexedStack(index: _tabIndex, children: tabs),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'My Territory',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner_outlined),
            selectedIcon: Icon(Icons.qr_code_scanner),
            label: 'Capture Hub',
          ),
          NavigationDestination(
            icon: Icon(Icons.sync_outlined),
            selectedIcon: Icon(Icons.sync),
            label: 'Offline Sync & Limits',
          ),
        ],
      ),
    );
  }
}
