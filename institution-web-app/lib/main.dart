import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/institution_auth_provider.dart';
import 'auth/institution_auth_screen.dart';
import 'features/command_center/command_center_view.dart';
import 'features/command_center/kol_stockout_view.dart';
import 'features/compliance_ml/compliance_redteam_view.dart';
import 'features/compliance_ml/model_governance_view.dart';
import 'features/pipeline/pipeline_manager_view.dart';
import 'features/safety_inventory/product_inventory_view.dart';
import 'features/workforce/workforce_failover_view.dart';
import 'services/firebase_client.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WebFirebaseClient.ensureInitialized();
  runApp(const ProviderScope(child: PharmaLeadInstitutionWebApp()));
}

class PharmaLeadInstitutionWebApp extends StatelessWidget {
  const PharmaLeadInstitutionWebApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaLead AI — Institution Command Center',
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
      home: const InstitutionWebShell(),
    );
  }
}

class InstitutionWebShell extends ConsumerStatefulWidget {
  const InstitutionWebShell({super.key});

  @override
  ConsumerState<InstitutionWebShell> createState() => _InstitutionWebShellState();
}

class _InstitutionWebShellState extends ConsumerState<InstitutionWebShell> {
  int _navIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(institutionAppProvider.notifier).initialize();
    });
  }

  Future<void> _openApiSettingsDialog() async {
    final currentUrl = ref.read(institutionAppProvider).apiBaseUrl;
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
            child: const Text('Apply & Reconnect'),
          ),
        ],
      ),
    );

    if (selectedUrl != null && selectedUrl.isNotEmpty) {
      await ref.read(institutionAppProvider.notifier).setApiBaseUrl(selectedUrl);
    }
  }

  Widget _buildInfraPill(InstitutionAppState state) {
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
    final state = ref.watch(institutionAppProvider);
    if (!state.isAuthenticated) {
      return InstitutionAuthScreen(onOpenEndpointDialog: _openApiSettingsDialog);
    }

    const managerViews = <Widget>[
      CommandCenterView(),
      PipelineManagerView(),
      ProductInventoryView(),
      KolStockoutView(),
      WorkforceFailoverView(),
      ComplianceRedTeamView(),
      ModelGovernanceView(),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF0D131E),
            title: Row(
              children: [
                const Icon(Icons.health_and_safety, color: Color(0xFF14B8A6)),
                const SizedBox(width: 10),
                const Text(
                  'PharmaLead Command Center',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14B8A6).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      state.orgCode != null && state.orgCode!.isNotEmpty
                          ? '${state.activeOrgName} (${state.orgCode})'
                          : state.activeOrgName,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF2DD4BF),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (constraints.maxWidth >= 900) _buildInfraPill(state),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Refresh Telemetry',
                onPressed: () => ref.read(institutionAppProvider.notifier).refreshData(),
                icon: const Icon(Icons.refresh, color: Color(0xFF94A3B8)),
              ),
              IconButton(
                tooltip: 'API Endpoint (${state.apiBaseUrl})',
                onPressed: _openApiSettingsDialog,
                icon: const Icon(Icons.tune, color: Color(0xFF94A3B8)),
              ),
              IconButton(
                tooltip: 'Sign Out',
                onPressed: () => ref.read(institutionAppProvider.notifier).signOut(),
                icon: const Icon(Icons.logout, color: Color(0xFF94A3B8)),
              ),
            ],
          ),
          body: Row(
            children: [
              NavigationRail(
                backgroundColor: const Color(0xFF0D131E),
                extended: constraints.maxWidth >= 1120,
                selectedIndex: _navIndex,
                indicatorColor: const Color(0xFF14B8A6).withValues(alpha: 0.2),
                onDestinationSelected: (idx) => setState(() => _navIndex = idx),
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
                ],
              ),
              const VerticalDivider(width: 1, color: Color(0xFF1F2A3C)),
              Expanded(
                child: IndexedStack(index: _navIndex, children: managerViews),
              ),
            ],
          ),
        );
      },
    );
  }
}
