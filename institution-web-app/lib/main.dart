import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth/institution_auth_provider.dart';
import 'auth/institution_auth_screen.dart';
import 'features/ai_lab/ai_deep_learning_lab_view.dart';
import 'features/command_center/command_center_view.dart';
import 'features/command_center/kol_stockout_view.dart';
import 'features/compliance_ml/compliance_redteam_view.dart';
import 'features/compliance_ml/model_governance_view.dart';
import 'features/discovery/ai_discovery_view.dart';
import 'features/pipeline/pipeline_manager_view.dart';
import 'features/safety_inventory/add_medicines_studio_view.dart';
import 'features/safety_inventory/product_inventory_view.dart';
import 'features/ai_lab/ai_deep_learning_lab_view.dart';
import 'widgets/judge_walkthrough_dock.dart';
import 'features/workforce/workforce_failover_view.dart';
import 'services/firebase_client.dart';
import 'theme/pharmalead_theme.dart';
import 'theme/pharmalead_widgets.dart';
import 'theme/theme_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await WebFirebaseClient.ensureInitialized();
  runApp(const ProviderScope(child: PharmaLeadInstitutionWebApp()));
}

class PharmaLeadInstitutionWebApp extends ConsumerWidget {
  const PharmaLeadInstitutionWebApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'PharmaLead AI — Institution Command Center',
      debugShowCheckedModeBanner: false,
      theme: PharmaLeadTheme.lightTheme,
      darkTheme: PharmaLeadTheme.darkTheme,
      themeMode: themeMode,
      home: const InstitutionWebShell(),
    );
  }
}

class _NavDestinationSpec {
  final String label;
  final String subtitle;
  final IconData icon;
  final IconData selectedIcon;

  const _NavDestinationSpec({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selectedIcon,
  });
}

class InstitutionWebShell extends ConsumerStatefulWidget {
  const InstitutionWebShell({super.key});

  @override
  ConsumerState<InstitutionWebShell> createState() => _InstitutionWebShellState();
}

class _InstitutionWebShellState extends ConsumerState<InstitutionWebShell> {
  int _navIndex = 0;
  bool _populatingSampleData = false;

  static const _navItems = <_NavDestinationSpec>[
    _NavDestinationSpec(
      label: 'Overview',
      subtitle: 'Live telemetry, conversion funnel, and territory response times',
      icon: Icons.bar_chart_outlined,
      selectedIcon: Icons.bar_chart,
    ),
    _NavDestinationSpec(
      label: 'Leads & Pipeline',
      subtitle: 'Search, filter, assign, and inspect 360° doctor & pharmacy leads',
      icon: Icons.layers_outlined,
      selectedIcon: Icons.layers,
    ),
    _NavDestinationSpec(
      label: 'AI Lead Discovery',
      subtitle: 'Autonomous AI prospect discovery and targeted website scraping',
      icon: Icons.travel_explore_outlined,
      selectedIcon: Icons.travel_explore,
    ),
    _NavDestinationSpec(
      label: 'Medicines & Stock',
      subtitle: 'Product safety evaluation, shelf-life monitoring, and batch stock',
      icon: Icons.medication_outlined,
      selectedIcon: Icons.medication,
    ),
    _NavDestinationSpec(
      label: 'Add Medicines',
      subtitle: 'Interactive medicine catalog builder and bulk CSV/JSON import',
      icon: Icons.playlist_add_check_outlined,
      selectedIcon: Icons.playlist_add_check,
    ),
    _NavDestinationSpec(
      label: 'Hospital Network & Alerts',
      subtitle: '2 km pharmacy shortage radar, KOL influence graph, and clinical peer match',
      icon: Icons.hub_outlined,
      selectedIcon: Icons.hub,
    ),
    _NavDestinationSpec(
      label: 'Sales Team & Leave',
      subtitle: 'Field rep capacity, leave failover, and territory rebalancing',
      icon: Icons.groups_outlined,
      selectedIcon: Icons.groups,
    ),
    _NavDestinationSpec(
      label: 'Safety & Rules',
      subtitle: 'UCPMP/CDSCO compliance firewall, red-team testing, and audit logs',
      icon: Icons.verified_user_outlined,
      selectedIcon: Icons.verified_user,
    ),
    _NavDestinationSpec(
      label: 'AI & Bulk Import',
      subtitle: 'ML ensemble metrics, drift monitoring, and CSV dropzone ingestion',
      icon: Icons.memory_outlined,
      selectedIcon: Icons.memory,
    ),
    _NavDestinationSpec(
      label: 'AI & DL Lab',
      subtitle: 'Tabular deep inference, GAT KOL scoring, and GenAI executive briefs',
      icon: Icons.psychology_outlined,
      selectedIcon: Icons.psychology,
    ),
  ];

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
      builder: (ctx) {
        final p = ctx.palette;
        return AlertDialog(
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
                        backgroundColor: ok ? p.compliantGreen : p.hotCritical,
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
        );
      },
    );

    if (selectedUrl != null && selectedUrl.isNotEmpty) {
      await ref.read(institutionAppProvider.notifier).setApiBaseUrl(selectedUrl);
    }
  }

  Widget _buildInfraPill(BuildContext context, InstitutionAppState state) {
    final p = context.palette;
    final h = state.health;
    final dbMode = h['database_mode']?.toString() ?? 'local_sqlite';
    final bus = h['realtime_bus']?.toString() ?? 'local_memory_bus';
    final llm = h['llm_provider']?.toString() ?? 'grounded_monograph_templates';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: p.scaffold,
        borderRadius: BorderRadius.circular(PharmaLeadRadii.pill),
        border: Border.all(color: p.hairlineBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            dbMode == 'supabase_postgres' ? 'DB:Supabase' : 'DB:SQLite',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: dbMode == 'supabase_postgres' ? p.compliantGreen : p.warmWarning,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            bus == 'firebase_firestore' ? 'Sync:Firestore' : 'Sync:Local',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: bus == 'firebase_firestore' ? p.compliantGreen : p.warmWarning,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            llm == 'grounded_monograph_templates' ? 'AI:KB' : 'AI:$llm',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: llm == 'grounded_monograph_templates' ? p.warmWarning : p.compliantGreen,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrgCodePill(BuildContext context, InstitutionAppState state) {
    final p = context.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(PharmaLeadRadii.pill),
      onTap: () => _copyOrgCode(state),
      child: Tooltip(
        message: 'Click to copy Org Code for Doctor/Rep sign-in',
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: p.clinicalTeal.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(PharmaLeadRadii.pill),
            border: Border.all(color: p.clinicalTeal.withValues(alpha: 0.45)),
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
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: p.clinicalTealBright,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.copy, size: 12, color: p.clinicalTealBright),
              const SizedBox(width: 3),
              Text(
                'Copy Code',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: p.clinicalTealBright,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileDrawer(BuildContext context, InstitutionAppState state) {
    final p = context.palette;
    return Drawer(
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(PharmaLeadSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.health_and_safety, color: p.clinicalTealBright),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'PharmaLead AI',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _buildOrgCodePill(context, state),
                  const SizedBox(height: 8),
                  _buildInfraPill(context, state),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: _navItems.length,
                itemBuilder: (ctx, idx) {
                  final item = _navItems[idx];
                  final selected = idx == _navIndex;
                  return ListTile(
                    selected: selected,
                    selectedTileColor: p.clinicalTeal.withValues(alpha: 0.14),
                    leading: Icon(
                      selected ? item.selectedIcon : item.icon,
                      color: selected ? p.clinicalTealBright : p.textSecondary,
                    ),
                    title: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? p.clinicalTealBright : p.textPrimary,
                      ),
                    ),
                    onTap: () {
                      setState(() => _navIndex = idx);
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    if (!state.isAuthenticated) {
      return InstitutionAuthScreen(onOpenEndpointDialog: _openApiSettingsDialog);
    }

    final p = context.palette;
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

    final activeNav = _navItems[_navIndex];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isMobile = constraints.maxWidth < 720;
        final isExtendedRail = constraints.maxWidth >= 1120;

        return Scaffold(
          drawer: isMobile ? _buildMobileDrawer(context, state) : null,
          appBar: AppBar(
            title: Row(
              children: [
                if (!isMobile) ...[
                  Icon(Icons.health_and_safety, color: p.clinicalTealBright),
                  const SizedBox(width: 10),
                ],
                Flexible(
                  child: Text(
                    isMobile ? 'PharmaLead' : 'PharmaLead Command Center',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ),
                if (!isMobile) ...[
                  const SizedBox(width: 10),
                  Flexible(child: _buildOrgCodePill(context, state)),
                ],
                if (constraints.maxWidth >= 1340) ...[
                  const SizedBox(width: 10),
                  _buildInfraPill(context, state),
                ],
              ],
            ),
            actions: [
              if (!isMobile) ...[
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
                  icon: Icon(Icons.refresh, color: p.textSecondary),
                ),
                IconButton(
                  tooltip: 'API Endpoint (${state.apiBaseUrl})',
                  onPressed: _openApiSettingsDialog,
                  icon: Icon(Icons.tune, color: p.textSecondary),
                ),
                const ThemeModeToggleButton(),
                IconButton(
                  tooltip: 'Sign Out',
                  onPressed: () => ref.read(institutionAppProvider.notifier).signOut(),
                  icon: Icon(Icons.logout, color: p.textSecondary),
                ),
              ] else ...[
                const ThemeModeToggleButton(),
                PopupMenuButton<String>(
                  tooltip: 'Workspace Actions',
                  icon: Icon(Icons.more_vert, color: p.textSecondary),
                  onSelected: (action) {
                    if (action == 'sample' && !_populatingSampleData) {
                      _populateSampleWorkspace();
                    } else if (action == 'refresh') {
                      ref.read(institutionAppProvider.notifier).refreshData();
                    } else if (action == 'endpoint') {
                      _openApiSettingsDialog();
                    } else if (action == 'signout') {
                      ref.read(institutionAppProvider.notifier).signOut();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'sample',
                      enabled: !_populatingSampleData,
                      child: const Text('Populate Sample Data'),
                    ),
                    const PopupMenuItem(
                      value: 'refresh',
                      child: Text('Refresh Telemetry'),
                    ),
                    const PopupMenuItem(
                      value: 'endpoint',
                      child: Text('API Endpoint'),
                    ),
                    const PopupMenuItem(
                      value: 'signout',
                      child: Text('Sign Out'),
                    ),
                  ],
                ),
              ],
            ],
          ),
          floatingActionButton: JudgeWalkthroughDock(
            onNavigateTab: (idx) => setState(() => _navIndex = idx),
          ),
          body: Row(
            children: [
              if (!isMobile) ...[
                LayoutBuilder(
                  builder: (context, railConstraints) {
                    return SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: railConstraints.maxHeight),
                        child: IntrinsicHeight(
                          child: NavigationRail(
                            extended: isExtendedRail,
                            selectedIndex: _navIndex,
                            onDestinationSelected: (idx) => setState(() => _navIndex = idx),
                            destinations: _navItems
                                .map(
                                  (item) => NavigationRailDestination(
                                    icon: Icon(item.icon),
                                    selectedIcon: Icon(
                                      item.selectedIcon,
                                      color: p.clinicalTealBright,
                                    ),
                                    label: Text(item.label),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                VerticalDivider(width: 1, color: p.hairlineBorder),
              ],
              Expanded(
                child: Column(
                  children: [
                    PageHeaderBar(
                      icon: activeNav.selectedIcon,
                      title: 'Workspace / ${activeNav.label}',
                      subtitle: activeNav.subtitle,
                    ),
                    Expanded(
                      child: IndexedStack(index: _navIndex, children: managerViews),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
