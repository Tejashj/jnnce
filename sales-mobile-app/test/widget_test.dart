import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pharmalead_sales_mobile/auth/rep_auth_provider.dart';
import 'package:pharmalead_sales_mobile/auth/rep_auth_screen.dart';
import 'package:pharmalead_sales_mobile/main.dart';
import 'package:pharmalead_sales_mobile/models/lead_model.dart';
import 'package:pharmalead_sales_mobile/services/api_client.dart';
import 'package:pharmalead_sales_mobile/services/ucpmp_guard.dart';

class _StubRepNotifier extends RepAppNotifier {
  _StubRepNotifier(RepAppState initial)
      : super(SalesApiClient(baseUrl: 'http://10.0.2.2:8000')) {
    state = initial;
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> refreshData() async {}

  @override
  Future<void> refreshGpsCoordinates() async {}
}

void main() {
  test('UCPMP blocks samples >12 packs and OTC non-prescribers', () {
    const rxLead = LeadItem(
      id: 'rx-1',
      fullName: 'Dr. Kavita Rao',
      organizationName: 'St. Martha Clinic',
      organizationType: 'Clinic',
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
    const prod = ProductItem(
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

    expect(
      validateRxSampleDispatch(
        lead: rxLead,
        product: prod,
        ytdPacksUsed: 10,
        requestedPacks: 2,
        patientCourses: 1,
      ).allowed,
      isTrue,
    );
    expect(
      validateRxSampleDispatch(
        lead: rxLead,
        product: prod,
        ytdPacksUsed: 11,
        requestedPacks: 2,
        patientCourses: 1,
      ).allowed,
      isFalse,
    );

    final slab = calculateOtcTradeSlab(
      mrpInr: 100.0,
      baseMarginPct: 20.0,
      paidBoxes: 25,
      includeMonsoonBundle: true,
      includePosCounterKit: true,
    );
    expect(slab.bonusBoxes, 3);
    expect(slab.totalBoxes, 28);
  });

  testWidgets('RepAuthScreen renders Google Sign-In and Rep onboarding', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repAppProvider.overrideWith(
            (_) => _StubRepNotifier(const RepAppState(isAuthenticated: false)),
          ),
        ],
        child: MaterialApp(home: RepAuthScreen(onOpenEndpointDialog: () {})),
      ),
    );
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Password'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        key: const ValueKey('rep-onboard'),
        overrides: [
          repAppProvider.overrideWith(
            (_) => _StubRepNotifier(
              const RepAppState(
                isAuthenticated: false,
                pendingGoogleEmail: 'rohan@gmail.com',
                pendingGoogleName: 'Rohan',
              ),
            ),
          ),
        ],
        child: MaterialApp(home: RepAuthScreen(onOpenEndpointDialog: () {})),
      ),
    );
    expect(find.text('Complete Field Sales Rep Profile'), findsOneWidget);
    expect(find.text('Activate Field Rep Companion'), findsOneWidget);
  });

  testWidgets('SalesCompanionShell renders Field Rep tabs exclusively', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          repAppProvider.overrideWith(
            (_) => _StubRepNotifier(
              const RepAppState(
                isAuthenticated: true,
                activeOrgId: 'org_1',
                activeOrgName: 'MedCore Pharma',
                repProfile: {'id': 'rep_1', 'name': 'Rohan', 'territory_zone': 'Bengaluru_South'},
              ),
            ),
          ),
        ],
        child: const MaterialApp(home: SalesCompanionShell()),
      ),
    );
    expect(find.text('My Territory'), findsOneWidget);
    expect(find.text('Capture Hub'), findsOneWidget);
    expect(find.text('Offline Sync & Limits'), findsOneWidget);
    expect(find.text('Peer Cases'), findsNothing);
    expect(find.text('Command Center'), findsNothing);
  });
}
