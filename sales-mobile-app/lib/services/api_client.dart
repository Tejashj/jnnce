import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

import '../models/lead_model.dart';

const String defaultCloudBackendUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://YOUR-RENDER-BACKEND.onrender.com',
);

String resolveDefaultMobileApiBaseUrl() {
  const configured = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  if (configured.isNotEmpty) return configured;
  if (defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8000';
  }
  return 'http://127.0.0.1:8000';
}

Future<String> resolveSmartMobileEndpoint() async {
  final candidates = defaultTargetPlatform == TargetPlatform.android
      ? ['http://10.0.2.2:8000', 'http://127.0.0.1:8000']
      : ['http://127.0.0.1:8000'];
  for (final url in candidates) {
    try {
      final probe = Dio(BaseOptions(
        baseUrl: url,
        connectTimeout: const Duration(milliseconds: 1500),
        receiveTimeout: const Duration(milliseconds: 1500),
      ));
      final resp = await probe.get('/health');
      if (resp.statusCode != null && resp.statusCode! >= 200 && resp.statusCode! < 300) {
        return url;
      }
    } catch (_) {}
  }
  return defaultCloudBackendUrl;
}

String formatMobileConnectionError(Object error, String endpointUrl) {
  final raw = error.toString();
  if (raw.contains('SocketException') ||
      raw.contains('connectionError') ||
      raw.contains('Connection refused') ||
      raw.contains('Failed host lookup')) {
    return 'Cannot reach backend at $endpointUrl. Ensure Docker is running; for physical Android phones run `adb reverse tcp:8000 tcp:8000` and use `http://127.0.0.1:8000`.';
  }
  return raw.replaceFirst('Exception: ', '');
}

class SalesApiClient {
  final Dio _dio;
  String _orgId;

  SalesApiClient({String? baseUrl, String orgId = ''})
      : _orgId = orgId,
        _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? resolveDefaultMobileApiBaseUrl(),
            connectTimeout: const Duration(seconds: 6),
            receiveTimeout: const Duration(seconds: 15),
          ),
        ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_orgId.isNotEmpty) {
            options.headers['X-Org-ID'] = _orgId;
          } else {
            options.headers.remove('X-Org-ID');
          }
          handler.next(options);
        },
      ),
    );
  }

  String get baseUrl => _dio.options.baseUrl;
  String get orgId => _orgId;

  void setBaseUrl(String newBaseUrl) {
    final cleaned = newBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    if (cleaned.isNotEmpty) {
      _dio.options.baseUrl = cleaned;
    }
  }

  void setOrgId(String newOrgId) => _orgId = newOrgId.trim();
  void clearOrgId() => _orgId = '';

  Future<Map<String, dynamic>> repLogin({
    required String firebaseIdToken,
  }) async {
    final resp = await _dio.post(
      '/api/auth/rep-login',
      data: {'firebase_id_token': firebaseIdToken},
    );
    final data = Map<String, dynamic>.from(resp.data as Map);
    if (data['org_id'] != null) {
      setOrgId(data['org_id'].toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> repRegister({
    required String firebaseIdToken,
    required String name,
    String? phone,
    required String track,
    required String specialty,
    required String territory,
    String? orgId,
  }) async {
    final resp = await _dio.post(
      '/api/auth/rep-register',
      data: {
        'firebase_id_token': firebaseIdToken,
        'name': name,
        if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
        'track': track,
        'specialty': specialty,
        'territory': territory,
        if (orgId != null && orgId.trim().isNotEmpty) 'org_id': orgId.trim(),
      },
    );
    final data = Map<String, dynamic>.from(resp.data as Map);
    if (data['org_id'] != null) {
      setOrgId(data['org_id'].toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> fetchHealth() async {
    final resp = await _dio.get('/health');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<LeadItem>> fetchLeads({String? trackType}) async {
    final resp = await _dio.get(
      '/api/leads',
      queryParameters:
          trackType != null && trackType != 'All' ? {'track_type': trackType} : null,
    );
    final list = (resp.data['leads'] as List?) ?? [];
    return list.map((e) => LeadItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<Map<String, dynamic>> fetchLeadDetail(String leadId) async {
    final resp = await _dio.get('/api/leads/$leadId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> ingestLead(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/leads/ingest', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> updateLeadStage(String leadId, String stage) async {
    final resp = await _dio.patch('/api/leads/$leadId/stage', data: {'stage': stage});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<ProductItem>> fetchProducts() async {
    final resp = await _dio.get('/api/products');
    final list = (resp.data['products'] as List?) ?? [];
    return list.map((e) => ProductItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
  }

  Future<List<StockoutAlert>> fetchStockouts() async {
    final resp = await _dio.get('/api/stockouts');
    final list = (resp.data['stockouts'] as List?) ?? [];
    return list
        .map((e) => StockoutAlert.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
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

  Future<Map<String, dynamic>> ingestOcrBytes({
    required List<int> bytes,
    required String filename,
    String? textHint,
  }) async {
    final formData = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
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
    String leadName = 'Doctor',
    String specialty = 'General_Medicine',
    String mode = 'opd_flashcard',
    String objection = 'Need dosing and safety summary',
    String language = 'en',
  }) async {
    var resolvedProductId = productId ?? '';
    var resolvedLeadName = leadName;
    var resolvedSpecialty = specialty;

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
