import 'package:dio/dio.dart';

import '../models/lead_model.dart';

class PharmaApiClient {
  final Dio _dio;

  PharmaApiClient({String? baseUrl})
      : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ??
                const String.fromEnvironment(
                  'API_BASE_URL',
                  defaultValue: 'http://10.0.2.2:8000',
                ),
            connectTimeout: const Duration(seconds: 6),
            receiveTimeout: const Duration(seconds: 12),
          ),
        );

  String get baseUrl => _dio.options.baseUrl;

  void setBaseUrl(String newBaseUrl) {
    final cleaned = newBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    if (cleaned.isNotEmpty) {
      _dio.options.baseUrl = cleaned;
    }
  }

  Future<List<LeadItem>> fetchLeads({String? trackType}) async {
    final resp = await _dio.get(
      '/api/leads',
      queryParameters: trackType != null ? {'track_type': trackType} : null,
    );
    final list = (resp.data['leads'] as List?) ?? [];
    return list
        .map((e) => LeadItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<ProductItem>> fetchProducts() async {
    final resp = await _dio.get('/api/products');
    final list = (resp.data['products'] as List?) ?? [];
    return list
        .map((e) => ProductItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<List<StockoutAlert>> fetchStockouts() async {
    final resp = await _dio.get('/api/stockouts');
    final list = (resp.data['stockouts'] as List?) ?? [];
    return list
        .map((e) => StockoutAlert.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> fetchLeadDetail(String leadId) async {
    final resp = await _dio.get('/api/leads/$leadId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> ingestOcrImage({
    required String filePath,
    String? textHint,
  }) async {
    final formData = FormData.fromMap({
      'file': await MultipartFile.fromFile(filePath),
      if (textHint != null && textHint.isNotEmpty) 'text_hint': textHint,
    });
    final resp = await _dio.post('/api/leads/ingest-ocr', data: formData);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> submitVoiceDebrief({
    required String leadId,
    String? repId,
    String? productId,
    required String transcript,
    required String language,
    double? gpsLat,
    double? gpsLng,
  }) async {
    final resp = await _dio.post(
      '/api/interactions/voice-debrief',
      data: {
        'lead_id': leadId,
        'rep_id': repId,
        'product_id': productId,
        'transcript': transcript,
        'language': language,
        'gps_lat': gpsLat,
        'gps_lng': gpsLng,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> dispatchSampleOrScheme({
    required String leadId,
    required String repId,
    required String productId,
    required String entryType,
    required int quantityPacks,
    int patientCourseEquiv = 1,
    String? acknowledgedSignatureUrl,
  }) async {
    final resp = await _dio.post(
      '/api/samples-schemes/dispatch',
      data: {
        'lead_id': leadId,
        'rep_id': repId,
        'product_id': productId,
        'entry_type': entryType,
        'quantity_packs': quantityPacks,
        'patient_course_equiv': patientCourseEquiv,
        'acknowledged_signature_url': acknowledgedSignatureUrl,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> fetchCopilotBriefing(
    String leadId, {
    String? productId,
    String leadName = 'Dr. Sharma',
    String specialty = 'Cardiology',
    String mode = 'opd_flashcard',
    String objection = 'Already prescribing competitor brand',
    String language = 'en',
  }) async {
    String resolvedProductId = productId ?? '';
    String resolvedLeadName = leadName;
    String resolvedSpecialty = specialty;

    if (resolvedProductId.isEmpty) {
      final detail = await fetchLeadDetail(leadId);
      final leadJson = (detail['lead'] as Map?) ?? {};
      resolvedLeadName = leadJson['full_name']?.toString() ?? leadName;
      resolvedSpecialty = leadJson['specialty']?.toString() ?? specialty;
      final track = leadJson['track_type']?.toString() ?? 'Rx';
      final products = await fetchProducts();
      final match = products.where((p) => p.trackType == track).toList();
      if (match.isNotEmpty) {
        resolvedProductId = match.first.id;
      } else if (products.isNotEmpty) {
        resolvedProductId = products.first.id;
      }
    }

    final resp = await _dio.post(
      '/api/copilot/briefing',
      data: {
        'product_id': resolvedProductId,
        'lead_name': resolvedLeadName,
        'specialty': resolvedSpecialty,
        'mode': mode,
        'objection': objection,
        'language': language,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }
}
