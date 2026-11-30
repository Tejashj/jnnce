import 'package:flutter_test/flutter_test.dart';
import 'package:pharmalead_mobile/models/lead_model.dart';
import 'package:pharmalead_mobile/services/csv_dropzone_parser.dart';
import 'package:pharmalead_mobile/services/ucpmp_guard.dart';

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
}
