import 'dart:convert';
import 'dart:math' as math;

enum RepRoleProfile {
  mrRx,
  tradeOtc,
}

extension RepRoleProfileExt on RepRoleProfile {
  String get trackType => this == RepRoleProfile.mrRx ? 'Rx' : 'OTC';
  String get roleType => this == RepRoleProfile.mrRx ? 'MR_Rx' : 'Trade_OTC';
  String get label =>
      this == RepRoleProfile.mrRx ? 'Clinical MR (Rx)' : 'Retail Trade Rep (OTC)';
}

class LeadItem {
  final String id;
  final String fullName;
  final String organizationName;
  final String organizationType;
  final String trackType;
  final String specialty;
  final String cityZone;
  final double lat;
  final double lng;
  final String priority;
  final double mlScore;
  final double aiConfidence;
  final bool consentVerified;
  final String? phone;
  final String? email;
  final String? slaDeadlineAt;
  final bool slaBreached;
  final String stage;
  final String stallRisk;
  final double estimatedValueInr;
  final String? assignedRepId;
  final String? assignedRepName;
  final String? productInterest;
  final int ytdSamplesUsed;
  final Map<String, dynamic> enrichmentJson;

  const LeadItem({
    required this.id,
    required this.fullName,
    required this.organizationName,
    required this.organizationType,
    required this.trackType,
    required this.specialty,
    required this.cityZone,
    required this.lat,
    required this.lng,
    required this.priority,
    required this.mlScore,
    required this.aiConfidence,
    required this.consentVerified,
    this.phone,
    this.email,
    this.slaDeadlineAt,
    this.slaBreached = false,
    this.stage = 'Discovery_Meeting',
    this.stallRisk = 'Low',
    this.estimatedValueInr = 0.0,
    this.assignedRepId,
    this.assignedRepName,
    this.productInterest,
    this.ytdSamplesUsed = 0,
    this.enrichmentJson = const {},
  });

  bool get isRx => trackType == 'Rx';

  bool get isPrescriber =>
      organizationType == 'Hospital' ||
      organizationType == 'Clinic' ||
      organizationType == 'Diagnostic_Lab';

  static Map<String, dynamic> _parseEnrichment(dynamic raw) {
    if (raw is Map) return Map<String, dynamic>.from(raw);
    if (raw is String && raw.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return const {};
  }

  factory LeadItem.fromJson(Map<String, dynamic> json) {
    return LeadItem(
      id: json['id']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? 'Unknown Lead',
      organizationName: json['organization_name']?.toString() ?? 'Independent',
      organizationType: json['organization_type']?.toString() ?? 'Clinic',
      trackType: json['track_type']?.toString() ?? 'Rx',
      specialty: json['specialty']?.toString() ?? 'General_Medicine',
      cityZone: json['city_zone']?.toString() ?? 'Unassigned',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
      priority: json['priority']?.toString() ?? 'Warm',
      mlScore: (json['ml_score'] as num?)?.toDouble() ?? 50.0,
      aiConfidence: (json['ai_confidence'] as num?)?.toDouble() ?? 0.75,
      consentVerified: json['consent_verified'] == true || json['consent_verified'] == 1,
      phone: json['phone']?.toString(),
      email: json['email']?.toString(),
      slaDeadlineAt: json['sla_deadline_at']?.toString(),
      slaBreached: json['sla_breached'] == true || json['sla_breached'] == 1,
      stage: json['stage']?.toString() ?? 'Discovery_Meeting',
      stallRisk: json['stall_risk']?.toString() ?? 'Low',
      estimatedValueInr: (json['estimated_value_inr'] as num?)?.toDouble() ?? 0.0,
      assignedRepId: json['assigned_rep_id']?.toString(),
      assignedRepName: json['assigned_rep_name']?.toString(),
      productInterest: json['product_interest']?.toString(),
      ytdSamplesUsed: (json['ytd_samples_used'] as num?)?.toInt() ?? 0,
      enrichmentJson: _parseEnrichment(json['enrichment_json']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'full_name': fullName,
        'organization_name': organizationName,
        'organization_type': organizationType,
        'track_type': trackType,
        'specialty': specialty,
        'city_zone': cityZone,
        'lat': lat,
        'lng': lng,
        'priority': priority,
        'ml_score': mlScore,
        'ai_confidence': aiConfidence,
        'consent_verified': consentVerified,
        'phone': phone,
        'email': email,
        'sla_deadline_at': slaDeadlineAt,
        'sla_breached': slaBreached,
        'stage': stage,
        'stall_risk': stallRisk,
        'estimated_value_inr': estimatedValueInr,
        'assigned_rep_id': assignedRepId,
        'assigned_rep_name': assignedRepName,
        'product_interest': productInterest,
        'ytd_samples_used': ytdSamplesUsed,
        'enrichment_json': enrichmentJson,
      };
}

class ProductItem {
  final String id;
  final String skuCode;
  final String name;
  final String trackType;
  final String therapeuticCategory;
  final String approvedIndications;
  final String contraindications;
  final bool isControlledSedative;
  final int annualSampleCap;
  final double mrpInr;
  final double retailerMarginPct;
  final String composition;
  final bool rxRequired;
  final Map<String, dynamic> ageGroupSuitability;
  final double safetyScore;
  final String safetyVerdict;
  final String xaiSafetyRationale;

  const ProductItem({
    required this.id,
    required this.skuCode,
    required this.name,
    required this.trackType,
    required this.therapeuticCategory,
    required this.approvedIndications,
    required this.contraindications,
    required this.isControlledSedative,
    required this.annualSampleCap,
    required this.mrpInr,
    required this.retailerMarginPct,
    this.composition = '',
    this.rxRequired = true,
    this.ageGroupSuitability = const {},
    this.safetyScore = 85.0,
    this.safetyVerdict = 'Approved',
    this.xaiSafetyRationale = '',
  });

  factory ProductItem.fromJson(Map<String, dynamic> json) {
    final rawSuitability = json['age_group_suitability'];
    return ProductItem(
      id: json['id']?.toString() ?? '',
      skuCode: json['sku_code']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Approved SKU',
      trackType: json['track_type']?.toString() ?? 'Rx',
      therapeuticCategory: json['therapeutic_category']?.toString() ?? 'General',
      approvedIndications: json['approved_indications']?.toString() ?? '',
      contraindications: json['contraindications']?.toString() ?? '',
      isControlledSedative:
          json['is_controlled_sedative'] == true || json['is_controlled_sedative'] == 1,
      annualSampleCap: (json['ucpcp_annual_sample_cap'] as num?)?.toInt() ?? 12,
      mrpInr: (json['mrp_inr'] as num?)?.toDouble() ?? 150.0,
      retailerMarginPct: (json['retailer_margin_pct'] as num?)?.toDouble() ?? 20.0,
      composition: json['composition']?.toString() ?? '',
      rxRequired: json['rx_required'] == null
          ? (json['track_type']?.toString() ?? 'Rx') == 'Rx'
          : (json['rx_required'] == true || json['rx_required'] == 1),
      ageGroupSuitability: rawSuitability is Map
          ? Map<String, dynamic>.from(rawSuitability)
          : const {},
      safetyScore: (json['safety_score'] as num?)?.toDouble() ?? 85.0,
      safetyVerdict: json['safety_verdict']?.toString() ?? 'Approved',
      xaiSafetyRationale: json['xai_safety_rationale']?.toString() ?? '',
    );
  }
}

class StockoutAlert {
  final String id;
  final String pharmacyName;
  final String cityZone;
  final double lat;
  final double lng;
  final String skuCode;
  final String shortageLevel;

  const StockoutAlert({
    required this.id,
    required this.pharmacyName,
    required this.cityZone,
    required this.lat,
    required this.lng,
    required this.skuCode,
    required this.shortageLevel,
  });

  factory StockoutAlert.fromJson(Map<String, dynamic> json) {
    return StockoutAlert(
      id: json['id']?.toString() ?? '',
      pharmacyName: json['pharmacy_name']?.toString() ?? 'Pharmacy',
      cityZone: json['city_zone']?.toString() ?? 'Unassigned',
      lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
      lng: (json['lng'] as num?)?.toDouble() ?? 0.0,
      skuCode: json['sku_code']?.toString() ?? '',
      shortageLevel: json['shortage_level']?.toString() ?? 'High',
    );
  }
}

class PendingSyncAction {
  final int? localId;
  final String actionType; // voice_debrief, ocr_scan, sample_dispatch, adr_report
  final Map<String, dynamic> payload;
  final String createdAt;

  const PendingSyncAction({
    this.localId,
    required this.actionType,
    required this.payload,
    required this.createdAt,
  });
}

double haversineKm(double lat1, double lng1, double lat2, double lng2) {
  const double rKm = 6371.0;
  final double dLat = _toRad(lat2 - lat1);
  final double dLng = _toRad(lng2 - lng1);
  final double a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_toRad(lat1)) *
          math.cos(_toRad(lat2)) *
          math.sin(dLng / 2) *
          math.sin(dLng / 2);
  return 2 * rKm * math.atan2(math.sqrt(a), math.sqrt(math.max(0.0, 1.0 - a)));
}

double _toRad(double deg) => deg * (math.pi / 180.0);
