import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers/app_providers.dart';
import 'screens/action_drawer_screen.dart';
import 'screens/auth_screen.dart';
import 'screens/capture_hub_screen.dart';
import 'screens/manager/command_center_view.dart';
import 'screens/manager/compliance_redteam_view.dart';
import 'screens/manager/kol_stockout_view.dart';
import 'screens/manager/model_governance_view.dart';
import 'screens/manager/pipeline_manager_view.dart';
import 'screens/manager/product_inventory_view.dart';
import 'screens/manager/workforce_failover_view.dart';
import 'screens/sync_quotas_screen.dart';
import 'screens/territory_screen.dart';
import 'services/firebase_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseClient.ensureInitialized();
  runApp(const ProviderScope(child: PharmaLeadUnifiedApp()));
}

class PharmaLeadUnifiedApp extends StatelessWidget {
  const PharmaLeadUnifiedApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaLead AI — Unified Command Center & Field Companion',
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
      home: const AdaptiveShellScreen(),
    );
  }
}

class AdaptiveShellScreen extends ConsumerStatefulWidget {
  const AdaptiveShellScreen({super.key});

  @override
  ConsumerState<AdaptiveShellScreen> createState() => _AdaptiveShellScreenState();
}

class _AdaptiveShellScreenState extends ConsumerState<AdaptiveShellScreen> {
  // Compact mobile tabs: 0=Territory, 1=Capture, 2=Sync&Quotas
  int _compactTabIndex = 0;

  // Expanded desktop/web index: 0..6 Manager Views, 7..9 Field Rep Views
  int _expandedNavIndex = 0;

  // Allows mobile/tablet users to jump into a Manager view via Drawer
  int? _mobileManagerOverrideIndex;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(fieldAppProvider.notifier).initialize();
    });
  }

  Future<void> _openApiSettingsDialog() async {
    final currentUrl = ref.read(fieldAppProvider).apiBaseUrl;
    final controller = TextEditingController(text: currentUrl);

    final selectedUrl = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D131E),
        title: const Text('Backend API Endpoint'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Switch between localhost (Web/Desktop), 10.0.2.2 (Android Emulator), or phone hotspot LAN IP:',
              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  label: const Text('Localhost (Web/Desktop)'),
                  onPressed: () => controller.text = 'http://localhost:8000',
                ),
                ActionChip(
                  label: const Text('Android Emulator (10.0.2.2)'),
                  onPressed: () => controller.text = 'http://10.0.2.2:8000',
                ),
                ActionChip(
                  label: const Text('Hotspot LAN Example'),
                  onPressed: () => controller.text = 'http://192.168.1.100:8000',
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'FastAPI Base URL',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Apply & Reconnect'),
          ),
        ],
      ),
    );

    if (selectedUrl != null && selectedUrl.isNotEmpty) {
      await ref.read(fieldAppProvider.notifier).setApiBaseUrl(selectedUrl);
    }
  }

  Widget _buildInfraPill(FieldAppState state) {
    final h = state.health;
    final dbMode = h['database_mode']?.toString() ?? 'local_sqlite';
    final bus = h['realtime_bus']?.toString() ?? 'local_memory_bus';
    final llm = h['llm_provider']?.toString() ?? 'grounded_monograph_templates';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF06090F),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFF1F2A3C)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            dbMode == 'supabase_postgres' ? 'DB:Supabase' : 'DB:SQLite',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: dbMode == 'supabase_postgres'
                  ? const Color(0xFF34D399)
                  : const Color(0xFFF59E0B),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            bus == 'firebase_firestore' ? 'Sync:Firestore' : 'Sync:Local',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: bus == 'firebase_firestore'
                  ? const Color(0xFF34D399)
                  : const Color(0xFFF59E0B),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            llm == 'grounded_monograph_templates' ? 'AI:KB' : 'AI:$llm',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: llm == 'grounded_monograph_templates'
                  ? const Color(0xFFF59E0B)
                  : const Color(0xFF34D399),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);

    if (!state.isAuthenticated) {
      return AuthScreen(onOpenEndpointDialog: _openApiSettingsDialog);
    }

    const managerViews = [
      CommandCenterView(),
      PipelineManagerView(),
      ProductInventoryView(),
      KolStockoutView(),
      WorkforceFailoverView(),
      ComplianceRedTeamView(),
      ModelGovernanceView(),
    ];

    const fieldViews = [
      TerritoryScreen(),
      CaptureHubScreen(),
      SyncQuotasScreen(),
    ];

    const allExpandedViews = [
      ...managerViews,
      ...fieldViews,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isExpanded = constraints.maxWidth >= 840;

        if (isExpanded) {
          return Scaffold(
            appBar: AppBar(
              backgroundColor: const Color(0xFF0D131E),
              title: Row(
                children: [
                  const Icon(Icons.health_and_safety, color: Color(0xFF14B8A6)),
                  const SizedBox(width: 10),
                  const Text(
                    'PharmaLead AI',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14B8A6).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      state.activeOrgName,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF2DD4BF),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _buildInfraPill(state),
                  const Spacer(),
                  if (state.pendingSyncCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Chip(
                        label: Text('Offline Queue (${state.pendingSyncCount} pending)'),
                        backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.16),
                      ),
                    ),
                  IconButton(
                    tooltip: 'API Endpoint (${state.apiBaseUrl})',
                    onPressed: _openApiSettingsDialog,
                    icon: const Icon(Icons.tune, color: Color(0xFF94A3B8)),
                  ),
                  IconButton(
                    tooltip: 'Switch Organization / Sign Out',
                    onPressed: () => ref.read(fieldAppProvider.notifier).logoutOrganization(),
                    icon: const Icon(Icons.logout, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
            body: Row(
              children: [
                NavigationRail(
                  backgroundColor: const Color(0xFF0D131E),
                  extended: constraints.maxWidth >= 1120,
                  selectedIndex: _expandedNavIndex,
                  indicatorColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
                  onDestinationSelected: (idx) => setState(() => _expandedNavIndex = idx),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.bar_chart_outlined),
                      selectedIcon: Icon(Icons.bar_chart, color: Color(0xFF14B8A6)),
                      label: Text('Command Center'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.layers_outlined),
                      selectedIcon: Icon(Icons.layers, color: Color(0xFF14B8A6)),
                      label: Text('Pipeline Manager'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.medication_outlined),
                      selectedIcon: Icon(Icons.medication, color: Color(0xFF14B8A6)),
                      label: Text('Safety & Stock'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.hub_outlined),
                      selectedIcon: Icon(Icons.hub, color: Color(0xFF14B8A6)),
                      label: Text('KOL & Stockout'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.groups_outlined),
                      selectedIcon: Icon(Icons.groups, color: Color(0xFF14B8A6)),
                      label: Text('Workforce & Failover'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.verified_user_outlined),
                      selectedIcon: Icon(Icons.verified_user, color: Color(0xFF14B8A6)),
                      label: Text('Compliance & ADR'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.memory_outlined),
                      selectedIcon: Icon(Icons.memory, color: Color(0xFF14B8A6)),
                      label: Text('Model & Dropzone'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.map_outlined),
                      selectedIcon: Icon(Icons.map, color: Color(0xFF38BDF8)),
                      label: Text('Field Territory'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.qr_code_scanner_outlined),
                      selectedIcon: Icon(Icons.qr_code_scanner, color: Color(0xFF38BDF8)),
                      label: Text('Capture Hub'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.sync_outlined),
                      selectedIcon: Icon(Icons.sync, color: Color(0xFF38BDF8)),
                      label: Text('Sync & Quotas'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1, color: Color(0xFF1F2A3C)),
                Expanded(
                  child: IndexedStack(
                    index: _expandedNavIndex,
                    children: allExpandedViews,
                  ),
                ),
              ],
            ),
          );
        }

        // Compact Mode (<840px): Field Rep Mobile Mode + Drawer access to Manager Views
        final activeBody = _mobileManagerOverrideIndex != null
            ? managerViews[_mobileManagerOverrideIndex!]
            : IndexedStack(index: _compactTabIndex, children: fieldViews);

        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF0D131E),
            title: Row(
              children: [
                const Text(
                  'PharmaLead AI',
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
                      color: state.isOnline
                          ? const Color(0xFF2DD4BF)
                          : const Color(0xFFF59E0B),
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
                      const Text('PharmaLead AI', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      Text(
                        '${state.activeOrgName} (${state.activeOrgId})',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.person_pin_circle, color: Color(0xFF38BDF8)),
                  title: const Text('Field Rep Mode'),
                  onTap: () {
                    setState(() => _mobileManagerOverrideIndex = null);
                    Navigator.pop(context);
                  },
                ),
                const Divider(),
                ...[
                  'Command Center',
                  'Pipeline Manager',
                  'Safety & Stock Ledger',
                  'KOL & Stockout Radar',
                  'Workforce & Failover',
                  'Compliance & Red-Team',
                  'Model & Dropzone',
                ].asMap().entries.map(
                      (e) => ListTile(
                        leading: const Icon(Icons.analytics_outlined, color: Color(0xFF14B8A6)),
                        title: Text(e.value),
                        onTap: () {
                          setState(() => _mobileManagerOverrideIndex = e.key);
                          Navigator.pop(context);
                        },
                      ),
                    ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout, color: Color(0xFFFB7185)),
                  title: const Text('Switch Organization / Sign Out'),
                  onTap: () {
                    Navigator.pop(context);
                    ref.read(fieldAppProvider.notifier).logoutOrganization();
                  },
                ),
              ],
            ),
          ),
          body: activeBody,
          bottomNavigationBar: NavigationBar(
            backgroundColor: const Color(0xFF0D131E),
            indicatorColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
            selectedIndex: _compactTabIndex,
            onDestinationSelected: (idx) => setState(() {
              _mobileManagerOverrideIndex = null;
              _compactTabIndex = idx;
            }),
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
      },
    );
  }
}
