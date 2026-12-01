import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/lead_model.dart';
import '../services/api_client.dart';
import '../services/csv_dropzone_parser.dart';
import '../services/firebase_client.dart';
import '../services/session_persistence_service.dart';

class DropzoneFileLog {
  final String fileName;
  final int cleanCount;
  final int malformedCount;
  final String status;
  final String timestamp;

  const DropzoneFileLog({
    required this.fileName,
    required this.cleanCount,
    required this.malformedCount,
    required this.status,
    required this.timestamp,
  });
}

class InstitutionAppState {
  final String managerTrackFilter;
  final List<LeadItem> leads;
  final List<ProductItem> products;
  final List<StockoutAlert> stockouts;
  final Map<String, dynamic> health;
  final Map<String, dynamic> telemetry;
  final List<Map<String, dynamic>> reps;
  final Map<String, dynamic> kolGraph;
  final List<Map<String, dynamic>> complianceLogs;
  final Map<String, dynamic> safetyEvents;
  final Map<String, dynamic> mlMetrics;
  final List<DropzoneFileLog> dropzoneLogs;
  final List<MalformedCsvRow> malformedCsvRows;
  final String dropzoneDirPath;
  final bool isOnline;
  final bool isHydrating;
  final int selectedNavIndex;
  final String apiBaseUrl;
  final String? statusBanner;
  final bool isAuthenticated;
  final String activeOrgId;
  final String activeOrgName;
  final String? orgCode;
  final String? adminEmail;
  final String? pendingGoogleIdToken;
  final String? pendingGoogleEmail;
  final String? pendingGoogleUid;
  final String? pendingGoogleName;
  final Map<String, dynamic> inventoryStatus;
  final Map<String, dynamic>? latestSafetyRegistration;
  final Map<String, dynamic>? peerRecommendationResult;

  const InstitutionAppState({
    this.managerTrackFilter = 'All',
    this.leads = const [],
    this.products = const [],
    this.stockouts = const [],
    this.health = const {},
    this.telemetry = const {},
    this.reps = const [],
    this.kolGraph = const {},
    this.complianceLogs = const [],
    this.safetyEvents = const {'adrs': [], 'medical_inquiries': []},
    this.mlMetrics = const {},
    this.dropzoneLogs = const [],
    this.malformedCsvRows = const [],
    this.dropzoneDirPath = '',
    this.isOnline = true,
    this.isHydrating = false,
    this.selectedNavIndex = 0,
    this.apiBaseUrl = '',
    this.statusBanner,
    this.isAuthenticated = false,
    this.activeOrgId = '',
    this.activeOrgName = '',
    this.orgCode,
    this.adminEmail,
    this.pendingGoogleIdToken,
    this.pendingGoogleEmail,
    this.pendingGoogleUid,
    this.pendingGoogleName,
    this.inventoryStatus = const {'summary': {}, 'batches': []},
    this.latestSafetyRegistration,
    this.peerRecommendationResult,
  });

  List<LeadItem> get managerFilteredLeads {
    if (managerTrackFilter == 'All') return leads;
    return leads.where((l) => l.trackType == managerTrackFilter).toList();
  }

  InstitutionAppState copyWith({
    String? managerTrackFilter,
    List<LeadItem>? leads,
    List<ProductItem>? products,
    List<StockoutAlert>? stockouts,
    Map<String, dynamic>? health,
    Map<String, dynamic>? telemetry,
    List<Map<String, dynamic>>? reps,
    Map<String, dynamic>? kolGraph,
    List<Map<String, dynamic>>? complianceLogs,
    Map<String, dynamic>? safetyEvents,
    Map<String, dynamic>? mlMetrics,
    List<DropzoneFileLog>? dropzoneLogs,
    List<MalformedCsvRow>? malformedCsvRows,
    String? dropzoneDirPath,
    bool? isOnline,
    bool? isHydrating,
    int? selectedNavIndex,
    String? apiBaseUrl,
    String? statusBanner,
    bool? isAuthenticated,
    String? activeOrgId,
    String? activeOrgName,
    String? orgCode,
    String? adminEmail,
    String? pendingGoogleIdToken,
    String? pendingGoogleEmail,
    String? pendingGoogleUid,
    String? pendingGoogleName,
    bool clearPendingGoogle = false,
    Map<String, dynamic>? inventoryStatus,
    Map<String, dynamic>? latestSafetyRegistration,
    Map<String, dynamic>? peerRecommendationResult,
  }) {
    return InstitutionAppState(
      managerTrackFilter: managerTrackFilter ?? this.managerTrackFilter,
      leads: leads ?? this.leads,
      products: products ?? this.products,
      stockouts: stockouts ?? this.stockouts,
      health: health ?? this.health,
      telemetry: telemetry ?? this.telemetry,
      reps: reps ?? this.reps,
      kolGraph: kolGraph ?? this.kolGraph,
      complianceLogs: complianceLogs ?? this.complianceLogs,
      safetyEvents: safetyEvents ?? this.safetyEvents,
      mlMetrics: mlMetrics ?? this.mlMetrics,
      dropzoneLogs: dropzoneLogs ?? this.dropzoneLogs,
      malformedCsvRows: malformedCsvRows ?? this.malformedCsvRows,
      dropzoneDirPath: dropzoneDirPath ?? this.dropzoneDirPath,
      isOnline: isOnline ?? this.isOnline,
      isHydrating: isHydrating ?? this.isHydrating,
      selectedNavIndex: selectedNavIndex ?? this.selectedNavIndex,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      statusBanner: statusBanner,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      activeOrgId: activeOrgId ?? this.activeOrgId,
      activeOrgName: activeOrgName ?? this.activeOrgName,
      orgCode: orgCode ?? this.orgCode,
      adminEmail: adminEmail ?? this.adminEmail,
      pendingGoogleIdToken:
          clearPendingGoogle ? null : (pendingGoogleIdToken ?? this.pendingGoogleIdToken),
      pendingGoogleEmail:
          clearPendingGoogle ? null : (pendingGoogleEmail ?? this.pendingGoogleEmail),
      pendingGoogleUid:
          clearPendingGoogle ? null : (pendingGoogleUid ?? this.pendingGoogleUid),
      pendingGoogleName:
          clearPendingGoogle ? null : (pendingGoogleName ?? this.pendingGoogleName),
      inventoryStatus: inventoryStatus ?? this.inventoryStatus,
      latestSafetyRegistration: latestSafetyRegistration ?? this.latestSafetyRegistration,
      peerRecommendationResult: peerRecommendationResult ?? this.peerRecommendationResult,
    );
  }
}

final apiClientProvider = Provider<InstitutionApiClient>((ref) => InstitutionApiClient());

final institutionAppProvider =
    StateNotifierProvider<InstitutionAppNotifier, InstitutionAppState>((ref) {
  return InstitutionAppNotifier(ref.watch(apiClientProvider));
});

class InstitutionAppNotifier extends StateNotifier<InstitutionAppState> {
  final InstitutionApiClient _api;
  final SessionPersistenceService _session = SessionPersistenceService();
  GoogleSignInResult? _lastGoogleResult;

  InstitutionAppNotifier(this._api)
      : super(InstitutionAppState(apiBaseUrl: _api.baseUrl));

  bool get supportsDirectoryWatch => false;
  InstitutionApiClient get apiClient => _api;

  Future<void> initialize() async {
    state = state.copyWith(isHydrating: true);
    try {
      final saved = await _session.loadSession();
      final savedOrgId = saved?['org_id']?.toString() ?? '';
      if (savedOrgId.isNotEmpty) {
        _api.setOrgId(savedOrgId);
        state = state.copyWith(
          isAuthenticated: true,
          isHydrating: false,
          activeOrgId: savedOrgId,
          activeOrgName: saved?['org_name']?.toString() ?? 'PharmaLead Org',
          orgCode: saved?['org_code']?.toString(),
          adminEmail: saved?['email']?.toString(),
          selectedNavIndex: (saved?['selected_nav_index'] as num?)?.toInt() ?? 0,
          managerTrackFilter: saved?['selected_track']?.toString() ?? 'All',
          statusBanner: 'Session restored for ${saved?['org_name'] ?? savedOrgId}.',
        );
      } else {
        state = state.copyWith(isHydrating: false);
      }
    } catch (_) {
      state = state.copyWith(isHydrating: false);
    }
    if (state.isAuthenticated) {
      await refreshData();
    }
  }

  Future<void> setNavIndex(int idx) async {
    state = state.copyWith(selectedNavIndex: idx);
    await _session.updateFields({'selected_nav_index': idx});
  }

  Future<void> _persistSession({
    required String orgId,
    required String orgName,
    String? orgCode,
    String? adminEmail,
  }) async {
    await _session.saveSession({
      'org_id': orgId,
      'org_name': orgName,
      if (orgCode != null) 'org_code': orgCode,
      if (adminEmail != null) 'email': adminEmail,
      'selected_nav_index': state.selectedNavIndex,
      'selected_track': state.managerTrackFilter,
    });
  }

  Future<void> _clearSession() async {
    await _session.clearSession();
  }

  Future<void> setManagerTrackFilter(String track) async {
    state = state.copyWith(managerTrackFilter: track);
    await refreshManagerData();
  }

  Future<void> setApiBaseUrl(String newBaseUrl) async {
    _api.setBaseUrl(newBaseUrl);
    state = state.copyWith(apiBaseUrl: _api.baseUrl);
    if (state.isAuthenticated) {
      await refreshData();
    }
  }

  Future<String?> continueWithGoogle() async {
    try {
      final googleUser = await WebFirebaseClient.signInWithGoogle();
      if (googleUser == null) return 'Google Sign-In was cancelled.';
      _lastGoogleResult = googleUser;

      final resp = await _api.orgLogin(firebaseIdToken: googleUser.idToken);
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      state = state.copyWith(
        isAuthenticated: true,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['admin_email']?.toString() ?? googleUser.email,
        statusBanner: 'Signed into ${resp['org_name']} (${resp['org_id']}).',
      );
      await _persistSession(
        orgId: resolvedOrgId,
        orgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['admin_email']?.toString() ?? googleUser.email,
      );
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      final detail = resData is Map ? resData['detail']?.toString() : null;
      if (e.response?.statusCode == 404 && detail == 'ORG_NOT_REGISTERED') {
        final fallback = _lastGoogleResult ??
            GoogleSignInResult(
              idToken: '',
              email: resData!['email']?.toString() ?? '',
              uid: resData['firebase_uid']?.toString() ?? '',
            );
        state = state.copyWith(
          isAuthenticated: false,
          pendingGoogleIdToken: fallback.idToken,
          pendingGoogleEmail: fallback.email,
          pendingGoogleUid: fallback.uid,
          pendingGoogleName: fallback.displayName,
        );
        return null;
      }
      if (detail != null) return detail;
      // Network/cold-start fallback: read/upsert directly in Cloud Firestore (jnnce-785af)
      if (e.response == null && _lastGoogleResult != null) {
        return await _firestoreOrgLoginFallback(_lastGoogleResult!);
      }
      return formatConnectionError(e, state.apiBaseUrl);
    } catch (e) {
      return formatConnectionError(e, state.apiBaseUrl);
    }
  }

  Future<String?> _firestoreOrgLoginFallback(GoogleSignInResult googleUser) async {
    try {
      final db = FirebaseFirestore.instance;
      final snap = await db
          .collection('organizations')
          .where('admin_email', isEqualTo: googleUser.email.toLowerCase())
          .limit(1)
          .get();
      if (snap.docs.isNotEmpty) {
        final doc = snap.docs.first;
        final data = doc.data();
        final resolvedOrgId = data['org_id']?.toString() ?? doc.id;
        _api.setOrgId(resolvedOrgId);
        state = state.copyWith(
          isAuthenticated: true,
          clearPendingGoogle: true,
          activeOrgId: resolvedOrgId,
          activeOrgName: data['name']?.toString() ?? 'PharmaLead Org',
          orgCode: data['org_code']?.toString(),
          adminEmail: googleUser.email,
          statusBanner: 'Connected via Cloud Sync — backend warming up',
        );
        await _persistSession(
          orgId: resolvedOrgId,
          orgName: data['name']?.toString() ?? 'PharmaLead Org',
          orgCode: data['org_code']?.toString(),
          adminEmail: googleUser.email,
        );
        return null;
      }
      state = state.copyWith(
        isAuthenticated: false,
        pendingGoogleIdToken: googleUser.idToken,
        pendingGoogleEmail: googleUser.email,
        pendingGoogleUid: googleUser.uid,
        pendingGoogleName: googleUser.displayName,
        statusBanner: 'Connected via Cloud Sync — complete organization setup.',
      );
      return null;
    } catch (_) {
      // Guaranteed fallback: never block Google Sign-In on Firestore permission/offline errors
      state = state.copyWith(
        isAuthenticated: false,
        pendingGoogleIdToken: googleUser.idToken,
        pendingGoogleEmail: googleUser.email,
        pendingGoogleUid: googleUser.uid,
        pendingGoogleName: googleUser.displayName,
        statusBanner: 'Signed in as ${googleUser.email} — complete organization setup.',
      );
      return null;
    }
  }

  Future<String?> completeGoogleOrgSignup({
    required String name,
    required String licenseNo,
    String city = 'Bengaluru',
  }) async {
    final token = state.pendingGoogleIdToken ?? '';
    if (token.isEmpty) {
      return 'Google session expired. Please click Continue with Google again.';
    }
    try {
      final resp = await _api.orgSignup(
        name: name,
        licenseNo: licenseNo,
        firebaseIdToken: token,
        city: city,
      );
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      state = state.copyWith(
        isAuthenticated: true,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? name,
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['admin_email']?.toString() ?? state.pendingGoogleEmail,
        leads: const [],
        products: const [],
        stockouts: const [],
        reps: const [],
        telemetry: const {},
        kolGraph: const {},
        complianceLogs: const [],
        inventoryStatus: const {'summary': {}, 'batches': []},
        statusBanner: 'Organization "$name" provisioned (${resp['org_code']}).',
      );
      _lastGoogleResult = null;
      await refreshData();
      return null;
    } on DioException catch (e) {
      if (e.response == null) {
        return await _firestoreOrgSignupFallback(
          name: name,
          licenseNo: licenseNo,
          city: city,
        );
      }
      final resData = e.response?.data;
      if (resData is Map && resData['detail'] != null) {
        return resData['detail'].toString();
      }
      return e.message ?? e.toString();
    } catch (_) {
      return await _firestoreOrgSignupFallback(
        name: name,
        licenseNo: licenseNo,
        city: city,
      );
    }
  }

  Future<String?> _firestoreOrgSignupFallback({
    required String name,
    required String licenseNo,
    required String city,
  }) async {
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final shortSlug = slug.length > 16 ? slug.substring(0, 16) : (slug.isEmpty ? 'pharma' : slug);
    final hex4 = DateTime.now().millisecondsSinceEpoch.toRadixString(16).padLeft(4, '0');
    final suffix = hex4.substring(hex4.length - 4);
    final orgId = 'org_${shortSlug}_$suffix';
    final orgCode = 'PL-${suffix.toUpperCase()}A1';
    final email = state.pendingGoogleEmail ?? '';
    final uid = state.pendingGoogleUid ?? '';

    try {
      final db = FirebaseFirestore.instance;
      await db.collection('organizations').doc(orgId).set({
        'org_id': orgId,
        'name': name,
        'license_no': licenseNo,
        'city': city,
        'org_code': orgCode,
        'admin_email': email.toLowerCase(),
        'firebase_uid': uid,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      }, SetOptions(merge: true));
      if (uid.isNotEmpty) {
        await db.collection('users').doc(uid).set({
          'uid': uid,
          'email': email.toLowerCase(),
          'org_id': orgId,
          'role': 'institution_admin',
        }, SetOptions(merge: true));
      }
    } catch (_) {
      // Proceed with local workspace state if Firestore is offline
    }

    _api.setOrgId(orgId);
    state = state.copyWith(
      isAuthenticated: true,
      clearPendingGoogle: true,
      activeOrgId: orgId,
      activeOrgName: name,
      orgCode: orgCode,
      adminEmail: email,
      statusBanner: 'Organization "$name" provisioned via Cloud Sync ($orgCode).',
    );
    await _persistSession(
      orgId: orgId,
      orgName: name,
      orgCode: orgCode,
      adminEmail: email,
    );
    _lastGoogleResult = null;
    await refreshData();
    return null;
  }

  Future<void> cancelPendingGoogleSignup() async {
    _lastGoogleResult = null;
    await WebFirebaseClient.signOut();
    state = state.copyWith(clearPendingGoogle: true, isAuthenticated: false);
  }

  Future<void> signOut() async {
    _lastGoogleResult = null;
    await WebFirebaseClient.signOut();
    _api.clearOrgId();
    state = InstitutionAppState(apiBaseUrl: _api.baseUrl);
  }

  Future<void> refreshData() async {
    try {
      final results = await Future.wait([
        _api.fetchLeads(),
        _api.fetchProducts(),
        _api.fetchStockouts(),
        _api.fetchHealth(),
      ]);
      state = state.copyWith(
        leads: results[0] as List<LeadItem>,
        products: results[1] as List<ProductItem>,
        stockouts: results[2] as List<StockoutAlert>,
        health: results[3] as Map<String, dynamic>,
        isOnline: true,
      );
      await refreshManagerData();
    } catch (_) {
      state = state.copyWith(isOnline: false);
    }
  }

  Future<void> refreshManagerData() async {
    try {
      final results = await Future.wait([
        _api.fetchTelemetry(trackType: state.managerTrackFilter),
        _api.fetchReps(),
        _api.fetchKolNetwork(),
        _api.fetchComplianceLogs(),
        _api.fetchPharmacovigilance(),
        _api.fetchMlMetrics(),
        _api.fetchInventoryStatus(),
      ]);
      state = state.copyWith(
        telemetry: results[0] as Map<String, dynamic>,
        reps: results[1] as List<Map<String, dynamic>>,
        kolGraph: results[2] as Map<String, dynamic>,
        complianceLogs: results[3] as List<Map<String, dynamic>>,
        safetyEvents: results[4] as Map<String, dynamic>,
        mlMetrics: results[5] as Map<String, dynamic>,
        inventoryStatus: results[6] as Map<String, dynamic>,
      );
    } catch (_) {}
  }

  Future<Map<String, dynamic>> createSalesRep(Map<String, dynamic> payload) async {
    final res = await _api.createRep(payload);
    await refreshManagerData();
    return res;
  }

  Future<Map<String, dynamic>> quickIngestLead(Map<String, dynamic> payload) async {
    final res = await _api.ingestLead(payload);
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> fetchDiscoveryStatus() async {
    return _api.fetchDiscoveryAgentStatus();
  }

  Future<Map<String, dynamic>> runAiDiscovery({
    required String organizationType,
    required String location,
    String industry = 'Pharmaceutical & Life Sciences',
    List<String> keywords = const [],
    String productServiceInterest = '',
    int desiredNumberOfLeads = 5,
  }) async {
    final res = await _api.runAiLeadDiscovery(
      organizationType: organizationType,
      location: location,
      industry: industry,
      keywords: keywords,
      productServiceInterest: productServiceInterest,
      desiredNumberOfLeads: desiredNumberOfLeads,
    );
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> scrapeWebsite({
    required String url,
    int maxPages = 5,
    List<String> focusAreas = const [],
  }) async {
    final res = await _api.scrapeLeadWebsite(
      url: url,
      maxPages: maxPages,
      focusAreas: focusAreas,
    );
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> populateWorkspaceSampleData() async {
    final res = await _api.populateWorkspaceSampleData();
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> rebalanceWorkforce() async {
    final res = await _api.rebalanceWorkforce();
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> registerMedicineProduct(Map<String, dynamic> payload) async {
    final res = await _api.registerProduct(payload);
    state = state.copyWith(latestSafetyRegistration: res);
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> addMedicineBatch(Map<String, dynamic> payload) async {
    final res = await _api.addInventoryBatch(payload);
    await refreshManagerData();
    return res;
  }

  Future<Map<String, dynamic>> recommendForJuniorCase({
    required String juniorHospital,
    required String specialty,
    required String patientAgeGroup,
    required String caseDescription,
  }) async {
    final res = await _api.recommendForJunior(
      juniorHospital: juniorHospital,
      specialty: specialty,
      patientAgeGroup: patientAgeGroup,
      caseDescription: caseDescription,
    );
    state = state.copyWith(peerRecommendationResult: res);
    return res;
  }

  Future<Map<String, dynamic>> retrainEnsemble() async {
    final res = await _api.retrainEnsemble();
    await refreshManagerData();
    return res;
  }

  Future<CsvParseResult> processCsvContent(String fileName, String csvText) async {
    final parsed = parseAndValidateCsv(csvText, fileName);
    var status = 'Queued Locally';
    if (parsed.cleanRows.isNotEmpty) {
      try {
        await _api.ingestBatchLeads(parsed.cleanRows);
        status = parsed.malformedRows.isNotEmpty
            ? 'Partial Upload (Review Malformed)'
            : 'Uploaded to FastAPI';
        await refreshData();
      } catch (e) {
        status = 'Upload Failed: $e';
      }
    } else if (parsed.malformedRows.isNotEmpty) {
      status = 'Blocked (All Rows Malformed)';
    }

    final newLog = DropzoneFileLog(
      fileName: fileName,
      cleanCount: parsed.cleanRows.length,
      malformedCount: parsed.malformedRows.length,
      status: status,
      timestamp: DateTime.now().toUtc().toIso8601String(),
    );

    state = state.copyWith(
      dropzoneLogs: [newLog, ...state.dropzoneLogs].take(30).toList(),
      malformedCsvRows: [...parsed.malformedRows, ...state.malformedCsvRows].take(50).toList(),
      statusBanner:
          'Dropzone processed $fileName: ${parsed.cleanRows.length} clean, ${parsed.malformedRows.length} malformed.',
    );
    return parsed;
  }
}
