import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

import '../models/lead_model.dart';

String resolveDefaultApiBaseUrl() {
  const configured = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  if (configured.isNotEmpty) return configured;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8000';
  }
  return 'http://localhost:8000';
}

class PharmaApiClient {
  final Dio _dio;
  String _orgId;

  PharmaApiClient({String? baseUrl, String orgId = ''})
      : _orgId = orgId,
        _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? resolveDefaultApiBaseUrl(),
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

  void setOrgId(String newOrgId) {
    _orgId = newOrgId.trim();
  }

  void clearOrgId() {
    _orgId = '';
  }

  Future<Map<String, dynamic>> orgSignup({
    required String name,
    required String licenseNo,
    required String firebaseIdToken,
    String? adminEmail,
    String city = 'Bengaluru',
  }) async {
    final resp = await _dio.post(
      '/api/auth/org-signup',
      data: {
        'name': name,
        'license_no': licenseNo,
        'firebase_id_token': firebaseIdToken,
        if (adminEmail != null && adminEmail.isNotEmpty) 'admin_email': adminEmail,
        'city': city,
      },
    );
    final data = Map<String, dynamic>.from(resp.data as Map);
    if (data['org_id'] != null) {
      setOrgId(data['org_id'].toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> orgLogin({
    required String firebaseIdToken,
  }) async {
    final resp = await _dio.post(
      '/api/auth/org-login',
      data: {
        'firebase_id_token': firebaseIdToken,
      },
    );
    final data = Map<String, dynamic>.from(resp.data as Map);
    if (data['org_id'] != null) {
      setOrgId(data['org_id'].toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> doctorLogin({
    required String firebaseIdToken,
  }) async {
    final resp = await _dio.post(
      '/api/auth/doctor-login',
      data: {'firebase_id_token': firebaseIdToken},
    );
    final data = Map<String, dynamic>.from(resp.data as Map);
    if (data['org_id'] != null) {
      setOrgId(data['org_id'].toString());
    }
    return data;
  }

  Future<Map<String, dynamic>> doctorRegister({
    required String firebaseIdToken,
    required String doctorName,
    required String kmcRegNo,
    required String specialty,
    required String seniority,
    required String hospitalName,
    String? orgId,
  }) async {
    final resp = await _dio.post(
      '/api/auth/doctor-register',
      data: {
        'firebase_id_token': firebaseIdToken,
        'doctor_name': doctorName,
        'kmc_reg_no': kmcRegNo,
        'specialty': specialty,
        'seniority': seniority,
        'hospital_name': hospitalName,
        if (orgId != null && orgId.trim().isNotEmpty) 'org_id': orgId.trim(),
      },
    );
    final data = Map<String, dynamic>.from(resp.data as Map);
    if (data['org_id'] != null) {
      setOrgId(data['org_id'].toString());
    }
    return data;
  }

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

  Future<Map<String, dynamic>> fetchTelemetry({String? trackType}) async {
    final resp = await _dio.get(
      '/api/telemetry/kpis',
      queryParameters:
          trackType != null && trackType != 'All' ? {'track_type': trackType} : null,
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<LeadItem>> fetchLeads({String? trackType}) async {
    final resp = await _dio.get(
      '/api/leads',
      queryParameters:
          trackType != null && trackType != 'All' ? {'track_type': trackType} : null,
    );
    final list = (resp.data['leads'] as List?) ?? [];
    return list
        .map((e) => LeadItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> fetchLeadDetail(String leadId) async {
    final resp = await _dio.get('/api/leads/$leadId');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> updateLeadStage(String leadId, String stage) async {
    final resp = await _dio.patch('/api/leads/$leadId/stage', data: {'stage': stage});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> overrideLeadRep(
    String leadId,
    String newRepId,
    String reason,
  ) async {
    final resp = await _dio.post(
      '/api/leads/$leadId/override-rep',
      data: {'new_rep_id': newRepId, 'change_reason': reason},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> rejectLead(String leadId, String reason) async {
    final resp = await _dio.post(
      '/api/leads/$leadId/reject',
      data: {'rejection_reason': reason},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<Map<String, dynamic>>> fetchReps() async {
    final resp = await _dio.get('/api/reps');
    final list = (resp.data['reps'] as List?) ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> createRep(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/reps', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> toggleRepAvailability(
    String repId,
    bool isAvailable,
  ) async {
    final resp = await _dio.post(
      '/api/reps/$repId/toggle-availability',
      data: {'is_available': isAvailable},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<ProductItem>> fetchProducts() async {
    final resp = await _dio.get('/api/products');
    final list = (resp.data['products'] as List?) ?? [];
    return list
        .map((e) => ProductItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> fetchKolNetwork() async {
    final resp = await _dio.get('/api/graph/kol-network');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<StockoutAlert>> fetchStockouts() async {
    final resp = await _dio.get('/api/stockouts');
    final list = (resp.data['stockouts'] as List?) ?? [];
    return list
        .map((e) => StockoutAlert.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<Map<String, dynamic>> reportStockout(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/stockouts/report', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> runRedTeamTest(
    String draftText,
    String trackType, [
    String productCode = '',
  ]) async {
    final resp = await _dio.post(
      '/api/compliance/red-team-test',
      data: {
        'draft_text': draftText,
        'track_type': trackType,
        if (productCode.isNotEmpty) 'product_code': productCode,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<Map<String, dynamic>>> fetchComplianceLogs() async {
    final resp = await _dio.get('/api/compliance/logs');
    final list = (resp.data['logs'] as List?) ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> reviewComplianceLog(
    String logId,
    String decision,
  ) async {
    final resp = await _dio.post(
      '/api/compliance/$logId/review',
      data: {'approval_status': decision},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  /// Calls the live FastAPI safety endpoint (`GET /api/safety/events`).
  Future<Map<String, dynamic>> fetchPharmacovigilance() async {
    final resp = await _dio.get('/api/safety/events');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> fetchMlMetrics() async {
    final resp = await _dio.get('/api/ml/metrics');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> submitMlFeedback(String leadId, bool isPositive) async {
    final resp = await _dio.post(
      '/api/ml/feedback',
      data: {'lead_id': leadId, 'is_positive': isPositive},
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> askBiCopilot(String question) async {
    final resp = await _dio.post('/api/bi/ask', data: {'question': question});
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> ingestBatchLeads(
    List<Map<String, dynamic>> leads,
  ) async {
    final resp = await _dio.post('/api/leads/ingest-batch', data: {'leads': leads});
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
    String leadName = 'HCP',
    String specialty = 'General_Medicine',
    String mode = 'opd_flashcard',
    String objection = '',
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

  Future<Map<String, dynamic>> registerProduct(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/products/register', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> addInventoryBatch(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/inventory/batches', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> fetchInventoryStatus({String? productCode}) async {
    final resp = await _dio.get(
      '/api/inventory/status',
      queryParameters: productCode != null ? {'product_code': productCode} : null,
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> createClinicalCase(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/clinical/cases', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<Map<String, dynamic>>> fetchClinicalCases() async {
    final resp = await _dio.get('/api/clinical/cases');
    final list = (resp.data['cases'] as List?) ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<Map<String, dynamic>> recommendForJunior({
    required String juniorHospital,
    required String specialty,
    required String patientAgeGroup,
    required String caseDescription,
    int topK = 5,
  }) async {
    final resp = await _dio.post(
      '/api/clinical/recommend-for-junior',
      data: {
        'junior_hospital': juniorHospital,
        'specialty': specialty,
        'patient_age_group': patientAgeGroup,
        'case_description': caseDescription,
        'top_k': topK,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> fetchDoctorSampleQuotas({
    String? doctorId,
    String? orgId,
  }) async {
    final resp = await _dio.get(
      '/api/doctor/sample-quotas',
      queryParameters: {
        if (doctorId != null && doctorId.isNotEmpty) 'doctor_id': doctorId,
        if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> requestDoctorSample({
    required String doctorId,
    required String productId,
    required int quantityPacks,
    required int patientCourseEquiv,
    String? clinicalIndication,
  }) async {
    final resp = await _dio.post(
      '/api/doctor/sample-request',
      data: {
        'doctor_id': doctorId,
        'product_id': productId,
        'quantity_packs': quantityPacks,
        'patient_course_equiv': patientCourseEquiv,
        if (clinicalIndication != null && clinicalIndication.trim().isNotEmpty)
          'clinical_indication': clinicalIndication.trim(),
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> submitDoctorAdr({
    String? doctorId,
    String? productId,
    String? productName,
    required String reportedSymptoms,
    required String severity,
    String? patientAgeGroup,
    String? caseNotes,
  }) async {
    final resp = await _dio.post(
      '/api/safety/adr',
      data: {
        if (doctorId != null && doctorId.isNotEmpty) 'doctor_id': doctorId,
        if (productId != null && productId.isNotEmpty) 'product_id': productId,
        if (productName != null && productName.isNotEmpty) 'product_name': productName,
        'reported_symptoms': reportedSymptoms,
        'severity': severity,
        if (patientAgeGroup != null && patientAgeGroup.isNotEmpty)
          'patient_age_group': patientAgeGroup,
        if (caseNotes != null && caseNotes.trim().isNotEmpty) 'case_notes': caseNotes.trim(),
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> submitDoctorMslInquiry({
    String? doctorId,
    String? doctorName,
    String? productCode,
    required String doctorQuestion,
    String? anonymizedCaseNotes,
    String? attachmentFilename,
  }) async {
    final resp = await _dio.post(
      '/api/doctor/msl-inquiry',
      data: {
        if (doctorId != null && doctorId.isNotEmpty) 'doctor_id': doctorId,
        if (doctorName != null && doctorName.isNotEmpty) 'doctor_name': doctorName,
        if (productCode != null && productCode.isNotEmpty) 'product_code': productCode,
        'doctor_question': doctorQuestion,
        if (anonymizedCaseNotes != null && anonymizedCaseNotes.trim().isNotEmpty)
          'anonymized_case_notes': anonymizedCaseNotes.trim(),
        if (attachmentFilename != null && attachmentFilename.isNotEmpty)
          'attachment_filename': attachmentFilename,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<Map<String, dynamic>>> fetchDoctorMslInquiries({
    String? doctorId,
    String? orgId,
  }) async {
    final resp = await _dio.get(
      '/api/doctor/msl-inquiries',
      queryParameters: {
        if (doctorId != null && doctorId.isNotEmpty) 'doctor_id': doctorId,
        if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
      },
    );
    final list = (resp.data['inquiries'] as List?) ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }
}
