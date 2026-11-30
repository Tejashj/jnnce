import 'package:dio/dio.dart';

import '../models/lead_model.dart';

String resolveDefaultWebApiBaseUrl() {
  const configured = String.fromEnvironment('API_BASE_URL', defaultValue: '');
  if (configured.isNotEmpty) return configured;
  return 'http://localhost:8000';
}

class InstitutionApiClient {
  final Dio _dio;
  String _orgId;

  InstitutionApiClient({String? baseUrl, String orgId = ''})
      : _orgId = orgId,
        _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? resolveDefaultWebApiBaseUrl(),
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
      data: {'firebase_id_token': firebaseIdToken},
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
    return list.map((e) => LeadItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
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
    return list.map((e) => ProductItem.fromJson(Map<String, dynamic>.from(e as Map))).toList();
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

  Future<Map<String, dynamic>> fetchPharmacovigilance() async {
    final resp = await _dio.get('/api/safety/events');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> fetchMlMetrics() async {
    final resp = await _dio.get('/api/ml/metrics');
    return Map<String, dynamic>.from(resp.data as Map);
  }

  Future<Map<String, dynamic>> retrainEnsemble() async {
    final resp = await _dio.post('/api/ml/retrain', data: {});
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

  Future<Map<String, dynamic>> ingestLead(Map<String, dynamic> payload) async {
    final resp = await _dio.post('/api/leads/ingest', data: payload);
    return Map<String, dynamic>.from(resp.data as Map);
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
}
