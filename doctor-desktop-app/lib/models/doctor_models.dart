class ClinicalProductItem {
  final String id;
  final String skuCode;
  final String name;
  final String trackType;
  final String therapeuticCategory;
  final String approvedIndications;
  final String contraindications;
  final bool isControlledSedative;
  final int annualSampleCap;
  final String composition;
  final bool rxRequired;
  final Map<String, dynamic> ageGroupSuitability;
  final double safetyScore;
  final String safetyVerdict;
  final String xaiSafetyRationale;

  const ClinicalProductItem({
    required this.id,
    required this.skuCode,
    required this.name,
    required this.trackType,
    required this.therapeuticCategory,
    required this.approvedIndications,
    required this.contraindications,
    required this.isControlledSedative,
    required this.annualSampleCap,
    this.composition = '',
    this.rxRequired = true,
    this.ageGroupSuitability = const {},
    this.safetyScore = 85.0,
    this.safetyVerdict = 'Approved',
    this.xaiSafetyRationale = '',
  });

  factory ClinicalProductItem.fromJson(Map<String, dynamic> json) {
    final rawSuitability = json['age_group_suitability'];
    return ClinicalProductItem(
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
