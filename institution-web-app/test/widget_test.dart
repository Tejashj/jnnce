import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmalead_institution_web/auth/institution_auth_provider.dart';
import 'package:pharmalead_institution_web/auth/institution_auth_screen.dart';
import 'package:pharmalead_institution_web/main.dart';
import 'package:pharmalead_institution_web/services/api_client.dart';
import 'package:pharmalead_institution_web/services/csv_dropzone_parser.dart';
import 'package:pharmalead_institution_web/theme/pharmalead_theme.dart';
import 'package:pharmalead_institution_web/theme/theme_provider.dart';

class _StubInstitutionNotifier extends InstitutionAppNotifier {
  _StubInstitutionNotifier(InstitutionAppState initial)
      : super(InstitutionApiClient(baseUrl: 'http://localhost:8000')) {
    state = initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refreshData() async {}

  @override
  Future<Map<String, dynamic>> fetchDiscoveryStatus() async => const {
        'online': false,
        'status': 'offline',
        'llm_provider': 'offline',
      };
}

void main() {
  test('CSV dropzone parser separates clean and malformed rows', () {
    const csv = 'doctor_name,track,phone\nDr. Rao,Rx,9845011223\n,INVALID,123\n';
    final parsed = parseAndValidateCsv(csv, 'demo.csv');
    expect(parsed.cleanRows.length, 1);
    expect(parsed.malformedRows.length, 1);
  });

  testWidgets('InstitutionAuthScreen renders Google Sign-In and Org onboarding', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          institutionAppProvider.overrideWith(
            (_) => _StubInstitutionNotifier(const InstitutionAppState(isAuthenticated: false)),
          ),
        ],
        child: MaterialApp(home: InstitutionAuthScreen(onOpenEndpointDialog: () {})),
      ),
    );
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Password'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('org-onboard'),
        overrides: [
          institutionAppProvider.overrideWith(
            (_) => _StubInstitutionNotifier(
              const InstitutionAppState(
                isAuthenticated: false,
                pendingGoogleEmail: 'ops@medcore.in',
              ),
            ),
          ),
        ],
        child: MaterialApp(home: InstitutionAuthScreen(onOpenEndpointDialog: () {})),
      ),
    );
    expect(find.text('Complete Institution Profile'), findsOneWidget);
    expect(find.text('Create Organization Workspace'), findsOneWidget);
  });

  testWidgets('InstitutionWebShell renders 8 manager navigation items exclusively', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          institutionAppProvider.overrideWith(
            (_) => _StubInstitutionNotifier(
              const InstitutionAppState(
                isAuthenticated: true,
                activeOrgId: 'org_1',
                activeOrgName: 'MedCore Lifesciences',
                orgCode: 'PL-MED100',
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: InstitutionWebShell()),
      ),
    );

    expect(find.text('Overview'), findsOneWidget);
    expect(find.text('Leads & Pipeline'), findsOneWidget);
    expect(find.text('AI Lead Discovery'), findsOneWidget);
    expect(find.text('Medicines & Stock'), findsOneWidget);
    expect(find.text('Hospital Network & Alerts'), findsOneWidget);
    expect(find.text('Sales Team & Leave'), findsOneWidget);
    expect(find.text('Safety & Rules'), findsOneWidget);
    expect(find.text('AI & Bulk Import'), findsOneWidget);
    expect(find.text('My Territory'), findsNothing);
    expect(find.text('Samples (UCPMP)'), findsNothing);
  });

  test('ThemeModeNotifier parses and toggles Light/Dark/System modes', () {
    expect(parseThemeMode('light'), ThemeMode.light);
    expect(parseThemeMode('dark'), ThemeMode.dark);
    expect(parseThemeMode('system'), ThemeMode.system);
    expect(parseThemeMode(null), ThemeMode.dark);

    final notifier = ThemeModeNotifier(ThemeMode.dark);
    expect(notifier.state, ThemeMode.dark);
    notifier.toggleLightDark(Brightness.dark);
    expect(notifier.state, ThemeMode.light);
    notifier.toggleLightDark(Brightness.light);
    expect(notifier.state, ThemeMode.dark);
  });

  testWidgets('InstitutionWebShell renders in Light Mode and Mobile Drawer', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          institutionAppProvider.overrideWith(
            (_) => _StubInstitutionNotifier(
              const InstitutionAppState(
                isAuthenticated: true,
                activeOrgId: 'org_1',
                activeOrgName: 'MedCore Lifesciences',
                orgCode: 'PL-MED100',
              ),
            ),
          ),
          themeModeProvider.overrideWith((_) => ThemeModeNotifier(ThemeMode.light)),
        ],
        child: MaterialApp(
          theme: PharmaLeadTheme.lightTheme,
          darkTheme: PharmaLeadTheme.darkTheme,
          themeMode: ThemeMode.light,
          home: const InstitutionWebShell(),
        ),
      ),
    );

    expect(find.text('PharmaLead'), findsOneWidget);
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });
}
