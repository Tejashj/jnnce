import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmalead_mobile/main.dart';
import 'package:pharmalead_mobile/models/lead_model.dart';
import 'package:pharmalead_mobile/providers/app_providers.dart';
import 'package:pharmalead_mobile/screens/auth_screen.dart';
import 'package:pharmalead_mobile/screens/doctor/doctor_workstation_shell.dart';
import 'package:pharmalead_mobile/services/api_client.dart';
import 'package:pharmalead_mobile/services/csv_dropzone_parser.dart';
import 'package:pharmalead_mobile/services/ucpmp_guard.dart';

class _StubFieldAppNotifier extends FieldAppNotifier {
  _StubFieldAppNotifier(FieldAppState initial)
      : super(PharmaApiClient(baseUrl: 'http://127.0.0.1:8000')) {
    state = initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refreshData() async {}

  @override
  Future<void> refreshManagerData() async {}

  @override
  Future<void> refreshGpsCoordinates() async {}
}

void main() {
  const rxLead = LeadItem(
    id: 'rx-1',
    fullName: 'Dr. Arvind Kulkarni',
    organizationName: 'Manipal Hospital',
    organizationType: 'Hospital',
    trackType: 'Rx',
    specialty: 'Cardiology',
    cityZone: 'Bengaluru_Central',
    lat: 12.9716,
    lng: 77.5946,
    priority: 'Hot',
    mlScore: 88.0,
    aiConfidence: 0.91,
    consentVerified: true,
  );

  const otcLead = LeadItem(
    id: 'otc-1',
    fullName: 'MedPlus Flagship',
    organizationName: 'MedPlus',
    organizationType: 'Pharmacy',
    trackType: 'OTC',
    specialty: 'OTC_Retail',
    cityZone: 'Bengaluru_East',
    lat: 12.9784,
    lng: 77.6408,
    priority: 'Hot',
    mlScore: 82.0,
    aiConfidence: 0.87,
    consentVerified: true,
  );

  const normalRxProduct = ProductItem(
    id: 'p1',
    skuCode: 'RX-CARD-10',
    name: 'CardioShield 10mg',
    trackType: 'Rx',
    therapeuticCategory: 'Cardiology',
    approvedIndications: 'Hypertension',
    contraindications: 'Hypotension',
    isControlledSedative: false,
    annualSampleCap: 12,
    mrpInr: 245.0,
    retailerMarginPct: 16.0,
  );

  const sedativeProduct = ProductItem(
    id: 'p2',
    skuCode: 'RX-NEUR-05',
    name: 'NeuroCalm 5mg',
    trackType: 'Rx',
    therapeuticCategory: 'Neurology',
    approvedIndications: 'Seizures',
    contraindications: 'Respiratory depression',
    isControlledSedative: true,
    annualSampleCap: 0,
    mrpInr: 195.0,
    retailerMarginPct: 14.0,
  );

  test('UCPMP blocks Rx samples >12 packs, sedatives, and non-prescribers', () {
    final valid = validateRxSampleDispatch(
      lead: rxLead,
      product: normalRxProduct,
      ytdPacksUsed: 10,
      requestedPacks: 2,
      patientCourses: 2,
    );
    expect(valid.allowed, isTrue);

    final overCap = validateRxSampleDispatch(
      lead: rxLead,
      product: normalRxProduct,
      ytdPacksUsed: 11,
      requestedPacks: 2,
      patientCourses: 1,
    );
    expect(overCap.allowed, isFalse);

    final sedative = validateRxSampleDispatch(
      lead: rxLead,
      product: sedativeProduct,
      ytdPacksUsed: 0,
      requestedPacks: 1,
      patientCourses: 1,
    );
    expect(sedative.allowed, isFalse);

    final nonPrescriber = validateRxSampleDispatch(
      lead: otcLead,
      product: normalRxProduct,
      ytdPacksUsed: 0,
      requestedPacks: 1,
      patientCourses: 1,
    );
    expect(nonPrescriber.allowed, isFalse);
  });

  test('OTC volume slab calculator computes bonus boxes and effective margin', () {
    final calc = calculateOtcTradeSlab(
      mrpInr: 100.0,
      baseMarginPct: 20.0,
      paidBoxes: 25,
      includeMonsoonBundle: true,
      includePosCounterKit: true,
    );
    expect(calc.bonusBoxes, 3);
    expect(calc.totalBoxes, 28);
    expect(calc.effectiveMarginPct, greaterThan(20.0));
  });

  test('CSV dropzone parser separates clean and malformed rows', () {
    const csv = 'doctor_name,track,phone\nDr. Rao,Rx,9845011223\n,INVALID,123\n';
    final parsed = parseAndValidateCsv(csv, 'demo.csv');
    expect(parsed.cleanRows.length, 1);
    expect(parsed.malformedRows.length, 1);
  });

  testWidgets(
    'AuthScreen offers Google Sign-In only and Doctor onboarding on Windows',
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fieldAppProvider.overrideWith(
              (_) => _StubFieldAppNotifier(const FieldAppState(isAuthenticated: false)),
            ),
          ],
          child: MaterialApp(
            home: AuthScreen(onOpenEndpointDialog: () {}),
          ),
        ),
      );
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Password'), findsNothing);

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('doctor-onboarding'),
          overrides: [
            fieldAppProvider.overrideWith(
              (_) => _StubFieldAppNotifier(
                const FieldAppState(
                  isAuthenticated: false,
                  isDoctorMode: true,
                  pendingGoogleEmail: 'dr.kavita@gmail.com',
                  pendingGoogleName: 'Dr. Kavita',
                ),
              ),
            ),
          ],
          child: MaterialApp(
            home: AuthScreen(onOpenEndpointDialog: () {}),
          ),
        ),
      );
      expect(find.text('Complete Doctor Clinical Profile'), findsOneWidget);
      expect(find.text('Activate Doctor Workstation'), findsOneWidget);
    },
  );

  testWidgets('DoctorWorkstationShell renders 4 clinical navigation tabs without rep views', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fieldAppProvider.overrideWith(
            (_) => _StubFieldAppNotifier(
              const FieldAppState(
                isAuthenticated: true,
                isDoctorMode: true,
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
        child: MaterialApp(
          home: DoctorWorkstationShell(onOpenEndpointDialog: () {}),
        ),
      ),
    );

    expect(find.text('Peer Cases'), findsOneWidget);
    expect(find.text('Drug Safety'), findsOneWidget);
    expect(find.text('Samples (UCPMP)'), findsOneWidget);
    expect(find.text('ADR & MSL Desk'), findsOneWidget);
    expect(find.text('Workforce & Failover'), findsNothing);
    expect(find.text('My Territory'), findsNothing);
  });

  testWidgets(
    'AdaptiveShellScreen routes Android exclusively to Field Rep Companion',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fieldAppProvider.overrideWith(
              (_) => _StubFieldAppNotifier(
                const FieldAppState(
                  isAuthenticated: true,
                  isDoctorMode: false,
                  activeOrgId: 'org_1',
                  activeOrgName: 'JNNCE Pharma',
                ),
              ),
            ),
          ],
          child: const MaterialApp(home: AdaptiveShellScreen()),
        ),
      );

      expect(find.text('PharmaLead Rep'), findsOneWidget);
      expect(find.text('My Territory'), findsOneWidget);
      expect(find.text('Capture Hub'), findsOneWidget);
      expect(find.text('Sync & Quotas'), findsOneWidget);
      expect(find.text('Peer Cases'), findsNothing);
      expect(find.text('Command Center'), findsNothing);
    },
  );

  testWidgets(
    'AuthScreen renders Field Sales Rep onboarding profile on Android',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fieldAppProvider.overrideWith(
              (_) => _StubFieldAppNotifier(
                const FieldAppState(
                  isAuthenticated: false,
                  isRepMode: true,
                  pendingGoogleEmail: 'rohan.rep@gmail.com',
                  pendingGoogleName: 'Rohan Deshmukh',
                ),
              ),
            ),
          ],
          child: MaterialApp(home: AuthScreen(onOpenEndpointDialog: () {})),
        ),
      );

      expect(find.text('Complete Field Sales Rep Profile'), findsOneWidget);
      expect(find.text('Activate Field Rep Companion'), findsOneWidget);
      expect(find.text('Field Track'), findsOneWidget);
      expect(find.text('Assigned Territory'), findsOneWidget);
    },
  );
}
