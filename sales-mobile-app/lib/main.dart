import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/rep_auth_provider.dart';
import 'auth/rep_auth_screen.dart';
import 'features/capture/capture_hub_screen.dart';
import 'features/offline/sync_quotas_screen.dart';
import 'features/territory/territory_screen.dart';
import 'services/firebase_client.dart';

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
        backgroundColor: const Color(0xFF0D131E),
        title: Row(
          children: [
            const Text(
              'PharmaLead Rep',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: state.isOnline
                    ? const Color(0xFF14B8A6).withValues(alpha: 0.16)
                    : const Color(0xFFF59E0B).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                state.pendingSyncCount > 0
                    ? 'Offline (${state.pendingSyncCount})'
                    : (state.isOnline ? 'Live Sync' : 'Offline'),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: state.isOnline ? const Color(0xFF2DD4BF) : const Color(0xFFF59E0B),
                ),
              ),
            ),
            IconButton(
              tooltip: 'API Endpoint (${state.apiBaseUrl})',
              onPressed: _openApiSettingsDialog,
              icon: const Icon(Icons.tune, size: 20, color: Color(0xFF94A3B8)),
            ),
          ],
        ),
      ),
      drawer: Drawer(
        backgroundColor: const Color(0xFF0D131E),
        child: ListView(
          children: [
            DrawerHeader(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  const Icon(Icons.health_and_safety, color: Color(0xFF14B8A6), size: 32),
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
                    style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sync, color: Color(0xFF14B8A6)),
              title: const Text('Sync Territory & Offline Queue'),
              onTap: () async {
                Navigator.pop(context);
                await ref.read(repAppProvider.notifier).refreshData();
                await ref.read(repAppProvider.notifier).syncPendingQueue();
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune, color: Color(0xFF38BDF8)),
              title: const Text('Configure Backend Endpoint'),
              onTap: () {
                Navigator.pop(context);
                _openApiSettingsDialog();
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Color(0xFFFB7185)),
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
        backgroundColor: const Color(0xFF0D131E),
        indicatorColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
        selectedIndex: _tabIndex,
        onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map, color: Color(0xFF14B8A6)),
            label: 'My Territory',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner_outlined),
            selectedIcon: Icon(Icons.qr_code_scanner, color: Color(0xFF14B8A6)),
            label: 'Capture Hub',
          ),
          NavigationDestination(
            icon: Icon(Icons.sync_outlined),
            selectedIcon: Icon(Icons.sync, color: Color(0xFF14B8A6)),
            label: 'Sync & Quotas',
          ),
        ],
      ),
    );
  }
}
