import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers/app_providers.dart';
import 'screens/capture_hub_screen.dart';
import 'screens/territory_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: PharmaLeadMobileApp()));
}

class PharmaLeadMobileApp extends StatelessWidget {
  const PharmaLeadMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PharmaLead AI Field Companion',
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
      home: const MainShellScreen(),
    );
  }
}

class MainShellScreen extends ConsumerStatefulWidget {
  const MainShellScreen({super.key});

  @override
  ConsumerState<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends ConsumerState<MainShellScreen> {
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(fieldAppProvider.notifier).initialize());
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
              'Switch between Android Emulator and physical phone LAN/hotspot IP:',
              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  label: const Text('Android Emulator (10.0.2.2)'),
                  onPressed: () => controller.text = 'http://10.0.2.2:8000',
                ),
                ActionChip(
                  label: const Text('Localhost (8000)'),
                  onPressed: () => controller.text = 'http://localhost:8000',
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final screens = const [
      TerritoryScreen(),
      CaptureHubScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D131E),
        title: Row(
          children: [
            const Icon(Icons.health_and_safety, color: Color(0xFF14B8A6)),
            const SizedBox(width: 8),
            const Text(
              'PharmaLead AI',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: state.isOnline
                    ? const Color(0xFF14B8A6).withValues(alpha: 0.16)
                    : const Color(0xFFF59E0B).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                state.pendingSyncCount > 0
                    ? 'Offline Queue (${state.pendingSyncCount} pending)'
                    : (state.isOnline ? 'Live Sync' : 'Offline Mode'),
                style: TextStyle(
                  fontSize: 11,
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
      body: IndexedStack(index: _tabIndex, children: screens),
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
        ],
      ),
    );
  }
}
