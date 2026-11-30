import 'dart:io';

import '../lib/models/lead_model.dart';
import '../lib/services/csv_dropzone_parser.dart';
import '../lib/services/ucpmp_guard.dart';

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

  const normalRx = ProductItem(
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

  const sedativeRx = ProductItem(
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

  final ok = validateRxSampleDispatch(
    lead: rxLead,
    product: normalRx,
    ytdPacksUsed: 10,
    requestedPacks: 2,
    patientCourses: 2,
  );
  assert(ok.allowed, 'Expected valid Rx sample <=12 packs to pass');

  final overCap = validateRxSampleDispatch(
    lead: rxLead,
    product: normalRx,
    ytdPacksUsed: 11,
    requestedPacks: 2,
    patientCourses: 1,
  );
  assert(!overCap.allowed, 'Expected >12 packs/year to be blocked');

  final overCourses = validateRxSampleDispatch(
    lead: rxLead,
    product: normalRx,
    ytdPacksUsed: 0,
    requestedPacks: 4,
    patientCourses: 4,
  );
  assert(!overCourses.allowed, 'Expected >3 patient courses to be blocked');

  final sedative = validateRxSampleDispatch(
    lead: rxLead,
    product: sedativeRx,
    ytdPacksUsed: 0,
    requestedPacks: 1,
    patientCourses: 1,
  );
  assert(!sedative.allowed, 'Expected controlled sedative sample to be blocked');

  final nonPrescriber = validateRxSampleDispatch(
    lead: otcLead,
    product: normalRx,
    ytdPacksUsed: 0,
    requestedPacks: 1,
    patientCourses: 1,
  );
  assert(!nonPrescriber.allowed, 'Expected non-prescriber Rx sample to be blocked');

  final slab = calculateOtcTradeSlab(
    mrpInr: 100.0,
    baseMarginPct: 20.0,
    paidBoxes: 25,
    includeMonsoonBundle: true,
    includePosCounterKit: true,
  );
  assert(slab.bonusBoxes == 3, 'Expected 25-box tier to include 3 bonus boxes');
  assert(slab.totalBoxes == 28, 'Expected totalBoxes == 28');
  assert(slab.effectiveMarginPct > 20.0, 'Expected bonus boxes to lift effective margin');

  final distKm = haversineKm(12.9716, 77.5946, 12.9742, 77.6010);
  assert(distKm < 2.0, 'Expected nearby Bengaluru pharmacy within 2km');

  // Verify bundled sample_dropzone CSV files parse cleanly
  final cardioCsv = File('assets/sample_dropzone/bengaluru_cardiology_conference.csv').readAsStringSync();
  final cardioParsed = parseAndValidateCsv(cardioCsv, 'bengaluru_cardiology_conference.csv');
  assert(cardioParsed.cleanRows.length == 10 && cardioParsed.malformedRows.isEmpty);

  final stockoutCsv = File('assets/sample_dropzone/indiranagar_pharmacy_stockouts.csv').readAsStringSync();
  final stockoutParsed = parseAndValidateCsv(stockoutCsv, 'indiranagar_pharmacy_stockouts.csv');
  assert(stockoutParsed.cleanRows.length == 8 && stockoutParsed.malformedRows.isEmpty);

  final erpCsv = File('assets/sample_dropzone/secondary_sales_erp_export.csv').readAsStringSync();
  final erpParsed = parseAndValidateCsv(erpCsv, 'secondary_sales_erp_export.csv');
  assert(erpParsed.cleanRows.length == 4 && erpParsed.malformedRows.length == 1);

  print('ALL_MOBILE_DART_CHECKS_PASSED');
}
