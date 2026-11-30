import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmalead_doctor_desktop/auth/doctor_auth_provider.dart';
import 'package:pharmalead_doctor_desktop/auth/doctor_auth_screen.dart';
import 'package:pharmalead_doctor_desktop/main.dart';
import 'package:pharmalead_doctor_desktop/services/api_client.dart';

class _StubDoctorNotifier extends DoctorAppNotifier {
  _StubDoctorNotifier(DoctorAppState initial)
      : super(DoctorApiClient(baseUrl: 'http://127.0.0.1:8000')) {
    state = initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refreshData() async {}
}

void main() {
  testWidgets('DoctorAuthScreen renders Google Sign-In and Doctor Clinical onboarding', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          doctorAppProvider.overrideWith(
            (_) => _StubDoctorNotifier(const DoctorAppState(isAuthenticated: false)),
          ),
        ],
        child: MaterialApp(home: DoctorAuthScreen(onOpenEndpointDialog: () {})),
      ),
    );
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Password'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('doc-onboard'),
        overrides: [
          doctorAppProvider.overrideWith(
            (_) => _StubDoctorNotifier(
              const DoctorAppState(
                isAuthenticated: false,
                pendingGoogleEmail: 'dr.kavita@gmail.com',
                pendingGoogleName: 'Dr. Kavita Mehta',
              ),
            ),
          ),
        ],
        child: MaterialApp(home: DoctorAuthScreen(onOpenEndpointDialog: () {})),
      ),
    );
    expect(find.text('Complete Doctor Clinical Profile'), findsOneWidget);
    expect(find.text('Activate Doctor Workstation'), findsOneWidget);
  });

  testWidgets('DoctorWorkstationShell renders 4 clinical navigation tabs only', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          doctorAppProvider.overrideWith(
            (_) => _StubDoctorNotifier(
              const DoctorAppState(
                isAuthenticated: true,
                activeOrgId: 'org_doc_1',
                activeOrgName: 'JNNCE Hospital',
                doctorProfile: {
                  'doctor_id': 'doc_1',
                  'doctor_name': 'Dr. Kavita Mehta',
                  'seniority': 'Senior_KOL',
                  'kmc_reg_no': 'KMC-88412',
                  'specialty': 'Cardiology',
                  'hospital_name': 'JNNCE Heart Centre',
                },
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: DoctorWorkstationShell()),
      ),
    );

    expect(find.text('Treat Patient (Rx)'), findsOneWidget);
    expect(find.text('Patient History'), findsOneWidget);
    expect(find.text('Drug & Dose Check'), findsOneWidget);
    expect(find.text('Side Effects & Q&A'), findsOneWidget);
    expect(find.text('My Territory'), findsNothing);
    expect(find.text('Command Center'), findsNothing);
  });
}
