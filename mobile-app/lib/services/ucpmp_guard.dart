import '../models/lead_model.dart';

class UcpmpValidationResult {
  final bool allowed;
  final String? blockReason;
  final int annualCap;

  const UcpmpValidationResult({
    required this.allowed,
    this.blockReason,
    required this.annualCap,
  });
}

class OtcSlabCalculation {
  final int paidBoxes;
  final int bonusBoxes;
  final int totalBoxes;
  final double basePtr;
  final double netInvoiceInr;
  final double totalMrpValueInr;
  final double effectiveMarginPct;
  final String bundleSuggestion;

  const OtcSlabCalculation({
    required this.paidBoxes,
    required this.bonusBoxes,
    required this.totalBoxes,
    required this.basePtr,
    required this.netInvoiceInr,
    required this.totalMrpValueInr,
    required this.effectiveMarginPct,
    required this.bundleSuggestion,
  });
}

/// Deterministic UCPMP 2024 mobile pre-flight validator mirroring backend policy.
UcpmpValidationResult validateRxSampleDispatch({
  required LeadItem lead,
  required ProductItem product,
  required int ytdPacksUsed,
  required int requestedPacks,
  required int patientCourses,
}) {
  final int cap = product.annualSampleCap > 0 && product.annualSampleCap <= 12
      ? product.annualSampleCap
      : 12;

  if (!lead.isPrescriber) {
    return UcpmpValidationResult(
      allowed: false,
      blockReason:
          'UCPMP 2024 Block: Free Rx samples are restricted to licensed prescribers. ${lead.organizationType} accounts are ineligible.',
      annualCap: cap,
    );
  }

  if (product.isControlledSedative) {
    return UcpmpValidationResult(
      allowed: false,
      blockReason:
          'UCPMP 2024 Block: ${product.name} is a controlled sedative/hypnotic and cannot be issued as a free sample.',
      annualCap: cap,
    );
  }

  if (patientCourses > 3) {
    return UcpmpValidationResult(
      allowed: false,
      blockReason:
          'UCPMP 2024 Block: $patientCourses patient courses exceeds the 3-patient dosage course maximum.',
      annualCap: cap,
    );
  }

  if (ytdPacksUsed + requestedPacks > cap) {
    return UcpmpValidationResult(
      allowed: false,
      blockReason:
          'UCPMP 2024 Cap Reached: $ytdPacksUsed + $requestedPacks packs exceeds annual limit ($cap/year).',
      annualCap: cap,
    );
  }

  return UcpmpValidationResult(allowed: true, annualCap: cap);
}

/// Interactive OTC Retailer Margin & Volume Slab Calculator.
OtcSlabCalculation calculateOtcTradeSlab({
  required double mrpInr,
  required double baseMarginPct,
  required int paidBoxes,
  required bool includeMonsoonBundle,
  required bool includePosCounterKit,
}) {
  int bonusBoxes = 0;
  if (paidBoxes >= 50) {
    bonusBoxes = (paidBoxes ~/ 50) * 8;
  } else if (paidBoxes >= 25) {
    bonusBoxes = (paidBoxes ~/ 25) * 3;
  } else if (paidBoxes >= 10) {
    bonusBoxes = paidBoxes ~/ 10;
  }

  final double basePtr = mrpInr * (1.0 - baseMarginPct / 100.0);
  final double netInvoice = basePtr * paidBoxes;
  final int totalBoxes = paidBoxes + bonusBoxes;
  final double totalMrpValue = mrpInr * totalBoxes;
  final double effectiveMargin =
      totalMrpValue > 0 ? ((totalMrpValue - netInvoice) / totalMrpValue) * 100.0 : baseMarginPct;

  final List<String> extras = [];
  if (includeMonsoonBundle) extras.add('Seasonal Monsoon/Winter Restock Pack');
  if (includePosCounterKit) extras.add('POS Counter Display Stand');

  return OtcSlabCalculation(
    paidBoxes: paidBoxes,
    bonusBoxes: bonusBoxes,
    totalBoxes: totalBoxes,
    basePtr: double.parse(basePtr.toStringAsFixed(2)),
    netInvoiceInr: double.parse(netInvoice.toStringAsFixed(2)),
    totalMrpValueInr: double.parse(totalMrpValue.toStringAsFixed(2)),
    effectiveMarginPct: double.parse(effectiveMargin.toStringAsFixed(1)),
    bundleSuggestion: extras.isEmpty ? 'Standard Trade Slab' : extras.join(' + '),
  );
}
