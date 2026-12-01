import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/institution_auth_provider.dart';
import 'auth/institution_auth_screen.dart';
import 'features/command_center/command_center_view.dart';
import 'features/command_center/kol_stockout_view.dart';
import 'features/compliance_ml/compliance_redteam_view.dart';
import 'features/compliance_ml/model_governance_view.dart';
import 'features/discovery/ai_discovery_view.dart';
import 'features/pipeline/pipeline_manager_view.dart';
import 'features/safety_inventory/product_inventory_view.dart';
import 'features/safety_inventory/add_medicines_studio_view.dart';
import 'features/ai_lab/ai_deep_learning_lab_view.dart';
import 'widgets/judge_walkthrough_dock.dart';
import 'features/workforce/workforce_failover_view.dart';
import 'services/firebase_client.dart';
import 'theme/pharmalead_theme.dart';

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
      theme: PharmaLeadTheme.darkTheme,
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
  bool _populatingSampleData = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(institutionAppProvider.notifier).initialize();
    });
  }

  Future<void> _copyOrgCode(InstitutionAppState state) async {
    final code = (state.orgCode != null && state.orgCode!.isNotEmpty)
        ? state.orgCode!
        : state.activeOrgId;
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Copied org code "$code" to clipboard.')),
      );
    }
  }

  Future<void> _populateSampleWorkspace() async {
    setState(() => _populatingSampleData = true);
    try {
      final res = await ref.read(institutionAppProvider.notifier).populateWorkspaceSampleData();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Populated workspace: ${res['reps_ready']} reps, ${res['products_ready']} medicines, ${res['leads_total']} leads, ${res['encounters_added']} new encounters.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Populate sample data error: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _populatingSampleData = false);
    }
  }

  Future<void> _openApiSettingsDialog() async {
    final currentUrl = ref.read(institutionAppProvider).apiBaseUrl;
    final controller = TextEditingController(text: currentUrl);

    final selectedUrl = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PharmaLeadColors.surfaceModal,
        title: const Text('Backend FastAPI Endpoint'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'FastAPI Base URL',
            hintText: 'http://localhost:8000',
          ),
        ),
        actions: [
          StatefulBuilder(
            builder: (ctx2, setLocal) {
              return TextButton.icon(
                onPressed: () async {
                  final ok = await ref
                      .read(institutionAppProvider.notifier)
                      .apiClient
                      .testConnection(controller.text.trim());
                  if (!ctx2.mounted) return;
                  ScaffoldMessenger.of(ctx2).showSnackBar(
                    SnackBar(
                      content: Text(ok
                          ? 'Connected to ${controller.text.trim()}'
                          : 'Cannot reach ${controller.text.trim()}'),
                      backgroundColor: ok
                          ? PharmaLeadColors.compliantGreen
                          : PharmaLeadColors.hotCritical,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                icon: const Icon(Icons.network_check, size: 16),
                label: const Text('Test Connection'),
              );
            },
          ),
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
        color: PharmaLeadColors.scaffold,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: PharmaLeadColors.hairlineBorder),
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
                  ? PharmaLeadColors.compliantGreen
                  : PharmaLeadColors.warmWarning,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            bus == 'firebase_firestore' ? 'Sync:Firestore' : 'Sync:Local',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: bus == 'firebase_firestore'
                  ? PharmaLeadColors.compliantGreen
                  : PharmaLeadColors.warmWarning,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            llm == 'grounded_monograph_templates' ? 'AI:KB' : 'AI:$llm',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: llm == 'grounded_monograph_templates'
                  ? PharmaLeadColors.warmWarning
                  : PharmaLeadColors.compliantGreen,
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
      AiDiscoveryView(),
      ProductInventoryView(),
      AddMedicinesStudioView(),
      KolStockoutView(),
      WorkforceFailoverView(),
      ComplianceRedTeamView(),
      ModelGovernanceView(),
      AiDeepLearningLabView(),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        return Scaffold(
          appBar: AppBar(
            backgroundColor: PharmaLeadColors.surface,
            title: Row(
              children: [
                const Icon(Icons.health_and_safety, color: PharmaLeadColors.clinicalTealBright),
                const SizedBox(width: 10),
                const Text(
                  'PharmaLead Command Center',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _copyOrgCode(state),
                    child: Tooltip(
                      message: 'Click to copy Org Code for Doctor/Rep sign-in',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                state.orgCode != null && state.orgCode!.isNotEmpty
                                    ? '${state.activeOrgName} (${state.orgCode})'
                                    : state.activeOrgName,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: PharmaLeadColors.clinicalTealBright,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(
                              Icons.copy,
                              size: 12,
                              color: PharmaLeadColors.clinicalTealBright,
                            ),
                            const SizedBox(width: 3),
                            const Text(
                              'Copy Code',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: PharmaLeadColors.clinicalTealBright,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (constraints.maxWidth >= 1340) _buildInfraPill(state),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: FilledButton.tonalIcon(
                  onPressed: _populatingSampleData ? null : _populateSampleWorkspace,
                  icon: Icon(
                    _populatingSampleData ? Icons.sync : Icons.dataset_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _populatingSampleData ? 'Populating...' : 'Populate Sample Data',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Refresh Telemetry',
                onPressed: () => ref.read(institutionAppProvider.notifier).refreshData(),
                icon: const Icon(Icons.refresh, color: PharmaLeadColors.textSecondary),
              ),
              IconButton(
                tooltip: 'API Endpoint (${state.apiBaseUrl})',
                onPressed: _openApiSettingsDialog,
                icon: const Icon(Icons.tune, color: PharmaLeadColors.textSecondary),
              ),
              IconButton(
                tooltip: 'Sign Out',
                onPressed: () => ref.read(institutionAppProvider.notifier).signOut(),
                icon: const Icon(Icons.logout, color: PharmaLeadColors.textSecondary),
              ),
            ],
          ),
          floatingActionButton: JudgeWalkthroughDock(
            onNavigateTab: (idx) => setState(() => _navIndex = idx),
          ),
          body: Row(
            children: [
              NavigationRail(
                backgroundColor: PharmaLeadColors.surface,
                extended: constraints.maxWidth >= 1120,
                selectedIndex: _navIndex,
                indicatorColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.2),
                onDestinationSelected: (idx) => setState(() => _navIndex = idx),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.bar_chart_outlined),
                    selectedIcon: Icon(Icons.bar_chart, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Overview'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.layers_outlined),
                    selectedIcon: Icon(Icons.layers, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Leads & Pipeline'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.travel_explore_outlined),
                    selectedIcon: Icon(Icons.travel_explore, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('AI Lead Discovery'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.medication_outlined),
                    selectedIcon: Icon(Icons.medication, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Medicines & Stock'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.playlist_add_check_outlined),
                    selectedIcon: Icon(Icons.playlist_add_check, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Add Medicines'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.hub_outlined),
                    selectedIcon: Icon(Icons.hub, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Hospital Network & Alerts'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.groups_outlined),
                    selectedIcon: Icon(Icons.groups, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Sales Team & Leave'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.verified_user_outlined),
                    selectedIcon: Icon(Icons.verified_user, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('Safety & Rules'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.memory_outlined),
                    selectedIcon: Icon(Icons.memory, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('AI & Bulk Import'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.psychology_outlined),
                    selectedIcon: Icon(Icons.psychology, color: PharmaLeadColors.clinicalTealBright),
                    label: Text('AI & DL Lab'),
                  ),
                ],
              ),
              VerticalDivider(width: 1, color: PharmaLeadColors.hairlineBorder),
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
