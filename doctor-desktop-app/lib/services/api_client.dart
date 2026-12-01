import 'package:dio/dio.dart';

import '../models/doctor_models.dart';

const String defaultCloudBackendUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://YOUR-RENDER-BACKEND.onrender.com',
);

String resolveDefaultDesktopApiBaseUrl() {
  const configured = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  if (configured.isNotEmpty) return configured;
  return 'http://127.0.0.1:8000';
}

Future<String> resolveSmartDesktopEndpoint() async {
  try {
    final probe = Dio(BaseOptions(
      baseUrl: 'http://127.0.0.1:8000',
      connectTimeout: const Duration(seconds: 2),
      receiveTimeout: const Duration(seconds: 2),
    ));
    final resp = await probe.get('/health');
    if (resp.statusCode != null && resp.statusCode! >= 200 && resp.statusCode! < 300) {
      return 'http://127.0.0.1:8000';
    }
  } catch (_) {}
  return defaultCloudBackendUrl;
}

String formatDesktopConnectionError(Object error, String endpointUrl) {
  final raw = error.toString();
  if (raw.contains('SocketException') ||
      raw.contains('connectionError') ||
      raw.contains('Connection refused') ||
      raw.contains('Failed host lookup')) {
    return 'Cannot reach backend at $endpointUrl. Start Docker (`docker compose up -d`) or update the backend URL in settings.';
  }
  return raw.replaceFirst('Exception: ', '');
}

class DoctorApiClient {
  final Dio _dio;
  String _orgId;

  DoctorApiClient({String? baseUrl, String orgId = ''})
      : _orgId = orgId,
        _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? resolveDefaultDesktopApiBaseUrl(),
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
        'name': doctorName,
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

  Future<Map<String, dynamic>> fetchHealth() async {
    final resp = await _dio.get('/health');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<ClinicalProductItem>> fetchProducts() async {
    final resp = await _dio.get('/api/products');
    final list = (resp.data['products'] as List?) ?? [];
    return list
        .map((e) => ClinicalProductItem.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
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
      '/api/doctor/sample-quota',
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

  Future<Map<String, dynamic>> fetchSafetyEvents() async {
    final resp = await _dio.get('/api/safety/events');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> checkDrugInteractions({
    required List<dynamic> medicines,
    String ageGroup = 'adult_18_64',
    bool isPregnant = false,
    List<String> comorbidities = const [],
  }) async {
    final resp = await _dio.post(
      '/api/clinical/interaction-check',
      data: {
        'medicines': medicines,
        'age_group': ageGroup,
        'is_pregnant': isPregnant,
        'comorbidities': comorbidities,
      },
    );
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> saveDoctorEncounter(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/doctor/encounters', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<List<Map<String, dynamic>>> fetchDoctorEncounters({
    String? doctorId,
    String? patientRef,
    String? diagnosis,
    String? orgId,
  }) async {
    final resp = await _dio.get(
      '/api/doctor/encounters',
      queryParameters: {
        if (doctorId != null && doctorId.isNotEmpty) 'doctor_id': doctorId,
        if (patientRef != null && patientRef.isNotEmpty) 'patient_ref': patientRef,
        if (diagnosis != null && diagnosis.isNotEmpty) 'diagnosis': diagnosis,
        if (orgId != null && orgId.isNotEmpty) 'org_id': orgId,
      },
    );
    final list = (resp.data['encounters'] as List?) ?? [];
    return list.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }
}
