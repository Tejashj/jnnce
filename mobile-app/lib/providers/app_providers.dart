import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/lead_model.dart';
import '../services/api_client.dart';
import '../services/csv_dropzone_parser.dart';
import '../services/dropzone_watcher_stub.dart'
    if (dart.library.io) '../services/dropzone_watcher_io.dart';
import '../services/firebase_client.dart';
import '../services/offline_db.dart';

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

class FieldAppState {
  final RepRoleProfile activeRole;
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
  final int pendingSyncCount;
  final bool isOnline;
  final bool isSyncing;
  final double currentLat;
  final double currentLng;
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
  final List<Map<String, dynamic>> clinicalCases;
  final Map<String, dynamic>? latestSafetyRegistration;
  final Map<String, dynamic>? peerRecommendationResult;
  final bool isDoctorMode;
  final Map<String, dynamic>? doctorProfile;
  final Map<String, dynamic> doctorQuotas;
  final List<Map<String, dynamic>> doctorMslInquiries;
  final bool isRepMode;
  final Map<String, dynamic>? repProfile;

  const FieldAppState({
    this.activeRole = RepRoleProfile.mrRx,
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
    this.pendingSyncCount = 0,
    this.isOnline = true,
    this.isSyncing = false,
    this.currentLat = 0.0,
    this.currentLng = 0.0,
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
    this.clinicalCases = const [],
    this.latestSafetyRegistration,
    this.peerRecommendationResult,
    this.isDoctorMode = false,
    this.doctorProfile,
    this.doctorQuotas = const {'quotas': [], 'requests': []},
    this.doctorMslInquiries = const [],
    this.isRepMode = false,
    this.repProfile,
  });

  String get doctorId => doctorProfile?['doctor_id']?.toString() ?? '';
  String get doctorName => doctorProfile?['doctor_name']?.toString() ?? '';
  String get doctorSeniority => doctorProfile?['seniority']?.toString() ?? '';
  String get doctorHospital => doctorProfile?['hospital_name']?.toString() ?? '';
  String get doctorSpecialty => doctorProfile?['specialty']?.toString() ?? '';
  String get doctorKmcRegNo => doctorProfile?['kmc_reg_no']?.toString() ?? '';

  String get repId => repProfile?['id']?.toString() ?? '';
  String get repName => repProfile?['name']?.toString() ?? '';
  String get repTerritory => repProfile?['territory_zone']?.toString() ?? '';

  bool get isDesktopDoctorPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get isWebManagerPlatform => kIsWeb;
  bool get isMobileRepPlatform =>
      !kIsWeb && defaultTargetPlatform != TargetPlatform.windows;

  String? get activeRepId {
    if (repId.isNotEmpty) return repId;
    if (reps.isEmpty) return null;
    final targetRole = activeRole.roleType;
    final match = reps.where((r) => r['role_type']?.toString() == targetRole);
    if (match.isNotEmpty) {
      return match.first['id']?.toString();
    }
    return reps.first['id']?.toString();
  }

  List<LeadItem> get roleLeads {
    final targetTrack = activeRole.trackType;
    final filtered = leads.where((l) => l.trackType == targetTrack).toList();
    const order = {'Hot': 0, 'Warm': 1, 'Cold': 2};
    filtered.sort((a, b) {
      final pa = order[a.priority] ?? 3;
      final pb = order[b.priority] ?? 3;
      if (pa != pb) return pa.compareTo(pb);
      return b.mlScore.compareTo(a.mlScore);
    });
    return filtered;
  }

  List<LeadItem> get managerFilteredLeads {
    if (managerTrackFilter == 'All') return leads;
    return leads.where((l) => l.trackType == managerTrackFilter).toList();
  }

  List<StockoutAlert> get nearbyStockouts2km {
    if (currentLat == 0.0 && currentLng == 0.0) return const [];
    return stockouts
        .where(
          (s) =>
              (s.lat != 0.0 || s.lng != 0.0) &&
              haversineKm(currentLat, currentLng, s.lat, s.lng) <= 2.0,
        )
        .toList();
  }

  FieldAppState copyWith({
    RepRoleProfile? activeRole,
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
    int? pendingSyncCount,
    bool? isOnline,
    bool? isSyncing,
    double? currentLat,
    double? currentLng,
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
    List<Map<String, dynamic>>? clinicalCases,
    Map<String, dynamic>? latestSafetyRegistration,
    Map<String, dynamic>? peerRecommendationResult,
    bool? isDoctorMode,
    Map<String, dynamic>? doctorProfile,
    bool clearDoctorProfile = false,
    Map<String, dynamic>? doctorQuotas,
    List<Map<String, dynamic>>? doctorMslInquiries,
    bool? isRepMode,
    Map<String, dynamic>? repProfile,
    bool clearRepProfile = false,
  }) {
    return FieldAppState(
      activeRole: activeRole ?? this.activeRole,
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
      pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
      isOnline: isOnline ?? this.isOnline,
      isSyncing: isSyncing ?? this.isSyncing,
      currentLat: currentLat ?? this.currentLat,
      currentLng: currentLng ?? this.currentLng,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      statusBanner: statusBanner,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      activeOrgId: activeOrgId ?? this.activeOrgId,
      activeOrgName: activeOrgName ?? this.activeOrgName,
      orgCode: orgCode ?? this.orgCode,
      adminEmail: adminEmail ?? this.adminEmail,
      pendingGoogleIdToken: clearPendingGoogle
          ? null
          : (pendingGoogleIdToken ?? this.pendingGoogleIdToken),
      pendingGoogleEmail: clearPendingGoogle
          ? null
          : (pendingGoogleEmail ?? this.pendingGoogleEmail),
      pendingGoogleUid:
          clearPendingGoogle ? null : (pendingGoogleUid ?? this.pendingGoogleUid),
      pendingGoogleName:
          clearPendingGoogle ? null : (pendingGoogleName ?? this.pendingGoogleName),
      inventoryStatus: inventoryStatus ?? this.inventoryStatus,
      clinicalCases: clinicalCases ?? this.clinicalCases,
      latestSafetyRegistration: latestSafetyRegistration ?? this.latestSafetyRegistration,
      peerRecommendationResult: peerRecommendationResult ?? this.peerRecommendationResult,
      isDoctorMode: isDoctorMode ?? this.isDoctorMode,
      doctorProfile: clearDoctorProfile ? null : (doctorProfile ?? this.doctorProfile),
      doctorQuotas: doctorQuotas ?? this.doctorQuotas,
      doctorMslInquiries: doctorMslInquiries ?? this.doctorMslInquiries,
      isRepMode: isRepMode ?? this.isRepMode,
      repProfile: clearRepProfile ? null : (repProfile ?? this.repProfile),
    );
  }
}

final apiClientProvider = Provider<PharmaApiClient>((ref) => PharmaApiClient());

final fieldAppProvider =
    StateNotifierProvider<FieldAppNotifier, FieldAppState>((ref) {
  return FieldAppNotifier(ref.watch(apiClientProvider));
});

class FieldAppNotifier extends StateNotifier<FieldAppState> {
  final PharmaApiClient _api;
  final OfflineDb _db = OfflineDb.instance;
  final PlatformDropzoneWatcher _dropzoneWatcher = PlatformDropzoneWatcher();

  FieldAppNotifier(this._api)
      : super(
          FieldAppState(
            apiBaseUrl: _api.baseUrl,
            dropzoneDirPath: PlatformDropzoneWatcher().defaultDropzonePath,
          ),
        ) {
    _listenConnectivity();
  }

  bool get supportsDirectoryWatch => _dropzoneWatcher.supportsDirectoryWatch;

  @override
  void dispose() {
    _dropzoneWatcher.dispose();
    super.dispose();
  }

  void _listenConnectivity() {
    try {
      Connectivity().onConnectivityChanged.listen((results) {
        final connected = !results.contains(ConnectivityResult.none);
        state = state.copyWith(isOnline: connected);
        if (connected && state.pendingSyncCount > 0) {
          syncPendingQueue();
        }
      });
    } catch (_) {
      // Safe fallback if connectivity plugin unavailable
    }
  }

  Future<void> initialize() async {
    await refreshGpsCoordinates();
    await refreshData();
    if (_dropzoneWatcher.supportsDirectoryWatch) {
      await _dropzoneWatcher.startWatching(
        state.dropzoneDirPath,
        (fileName, content) => processCsvContent(fileName, content),
      );
    }
  }

  void switchRole(RepRoleProfile role) {
    state = state.copyWith(activeRole: role);
  }

  Future<void> setManagerTrackFilter(String track) async {
    state = state.copyWith(managerTrackFilter: track);
    await refreshManagerData();
  }

  Future<void> setApiBaseUrl(String newBaseUrl) async {
    _api.setBaseUrl(newBaseUrl);
    state = state.copyWith(apiBaseUrl: _api.baseUrl);
    await refreshData();
  }

  Future<void> refreshGpsCoordinates() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return; // Guard hardware GPS plugin on Web & Desktop
    }
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
      );
      state = state.copyWith(currentLat: pos.latitude, currentLng: pos.longitude);
    } catch (_) {
      // Keep Bengaluru default coordinates
    }
  }

  Future<void> refreshData() async {
    try {
      final results = await Future.wait([
        _api.fetchLeads(),
        _api.fetchProducts(),
        _api.fetchStockouts(),
        _api.fetchHealth(),
      ]);
      final leads = results[0] as List<LeadItem>;
      final products = results[1] as List<ProductItem>;
      final stockouts = results[2] as List<StockoutAlert>;
      final health = results[3] as Map<String, dynamic>;

      await _db.cacheLeads(leads);
      final pending = await _db.getPendingActions();
      state = state.copyWith(
        leads: leads,
        products: products,
        stockouts: stockouts,
        health: health,
        pendingSyncCount: pending.length,
        isOnline: true,
      );
      await refreshManagerData();
    } catch (_) {
      final cached = await _db.getCachedLeads();
      final pending = await _db.getPendingActions();
      state = state.copyWith(
        leads: cached,
        products: state.products,
        stockouts: state.stockouts,
        pendingSyncCount: pending.length,
        isOnline: false,
      );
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
        _api.fetchClinicalCases(),
      ]);
      Map<String, dynamic> quotas = state.doctorQuotas;
      List<Map<String, dynamic>> mslInquiries = state.doctorMslInquiries;
      if (state.isDoctorMode && state.doctorId.isNotEmpty) {
        quotas = await _api.fetchDoctorSampleQuotas(
          doctorId: state.doctorId,
          orgId: state.activeOrgId,
        );
        mslInquiries = await _api.fetchDoctorMslInquiries(
          doctorId: state.doctorId,
          orgId: state.activeOrgId,
        );
      }
      state = state.copyWith(
        telemetry: results[0] as Map<String, dynamic>,
        reps: results[1] as List<Map<String, dynamic>>,
        kolGraph: results[2] as Map<String, dynamic>,
        complianceLogs: results[3] as List<Map<String, dynamic>>,
        safetyEvents: results[4] as Map<String, dynamic>,
        mlMetrics: results[5] as Map<String, dynamic>,
        inventoryStatus: results[6] as Map<String, dynamic>,
        clinicalCases: results[7] as List<Map<String, dynamic>>,
        doctorQuotas: quotas,
        doctorMslInquiries: mslInquiries,
      );
    } catch (_) {
      // Offline / backend not running
    }
  }

  Future<String?> continueWithGoogle({bool? asDoctor, bool? asRep}) async {
    final useDoctorFlow = asDoctor ?? state.isDesktopDoctorPlatform;
    final useRepFlow = !useDoctorFlow && (asRep ?? state.isMobileRepPlatform);
    try {
      final googleUser = await FirebaseClient.signInWithGoogle();
      if (googleUser == null) {
        return 'Google Sign-In was cancelled.';
      }
      _lastGoogleResult = googleUser;
      if (useDoctorFlow) {
        final resp = await _api.doctorLogin(firebaseIdToken: googleUser.idToken);
        final resolvedOrgId = resp['org_id']?.toString() ?? '';
        _api.setOrgId(resolvedOrgId);
        final doctor = Map<String, dynamic>.from((resp['doctor'] as Map?) ?? {});
        state = state.copyWith(
          isAuthenticated: true,
          isDoctorMode: true,
          isRepMode: false,
          clearRepProfile: true,
          doctorProfile: doctor,
          clearPendingGoogle: true,
          activeOrgId: resolvedOrgId,
          activeOrgName: resp['org_name']?.toString() ?? '',
          orgCode: resp['org_code']?.toString(),
          adminEmail: resp['email']?.toString() ?? googleUser.email,
          statusBanner:
              'Signed in as ${doctor['doctor_name'] ?? googleUser.email} (${doctor['seniority'] ?? 'Clinician'}).',
        );
        await refreshData();
        return null;
      }

      if (useRepFlow) {
        final resp = await _api.repLogin(firebaseIdToken: googleUser.idToken);
        final resolvedOrgId = resp['org_id']?.toString() ?? '';
        _api.setOrgId(resolvedOrgId);
        final rep = Map<String, dynamic>.from((resp['rep'] as Map?) ?? {});
        final role = rep['role_type']?.toString() == 'Trade_OTC'
            ? RepRoleProfile.tradeOtc
            : RepRoleProfile.mrRx;
        state = state.copyWith(
          isAuthenticated: true,
          isDoctorMode: false,
          clearDoctorProfile: true,
          isRepMode: true,
          repProfile: rep,
          activeRole: role,
          clearPendingGoogle: true,
          activeOrgId: resolvedOrgId,
          activeOrgName: resp['org_name']?.toString() ?? '',
          orgCode: resp['org_code']?.toString(),
          adminEmail: resp['email']?.toString() ?? googleUser.email,
          statusBanner:
              'Signed in as ${rep['name'] ?? googleUser.email} (${rep['role_type'] ?? 'MR_Rx'}).',
        );
        await refreshData();
        return null;
      }

      final resp = await _api.orgLogin(firebaseIdToken: googleUser.idToken);
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      state = state.copyWith(
        isAuthenticated: true,
        isDoctorMode: false,
        clearDoctorProfile: true,
        isRepMode: false,
        clearRepProfile: true,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['admin_email']?.toString() ?? googleUser.email,
        statusBanner: 'Signed into ${resp['org_name']} (${resp['org_id']}).',
      );
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      final detail = resData is Map ? resData['detail']?.toString() : null;
      if (e.response?.statusCode == 404 &&
          (detail == 'ORG_NOT_REGISTERED' ||
              detail == 'DOCTOR_NOT_REGISTERED' ||
              detail == 'REP_NOT_REGISTERED')) {
        final googleUser = await _tryRecoverDesktopOrLastGoogleUser(
          resData!['email']?.toString() ?? '',
          resData['firebase_uid']?.toString() ?? '',
        );
        state = state.copyWith(
          isAuthenticated: false,
          isDoctorMode: detail == 'DOCTOR_NOT_REGISTERED',
          isRepMode: detail == 'REP_NOT_REGISTERED',
          pendingGoogleIdToken: googleUser.idToken,
          pendingGoogleEmail: googleUser.email,
          pendingGoogleUid: googleUser.uid,
          pendingGoogleName: googleUser.displayName,
        );
        return null;
      }
      if (detail != null) {
        return detail;
      }
      return e.message ?? e.toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<GoogleSignInResult> _tryRecoverDesktopOrLastGoogleUser(
    String email,
    String uid,
  ) async {
    // Preserve token via helper getter if needed; fallback handled below
    return _lastGoogleResult ??
        GoogleSignInResult(idToken: '', email: email, uid: uid);
  }

  GoogleSignInResult? _lastGoogleResult;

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
        clinicalCases: const [],
        inventoryStatus: const {'summary': {}, 'batches': []},
        statusBanner: 'Organization "$name" provisioned (${resp['org_code']}).',
      );
      _lastGoogleResult = null;
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      if (resData is Map && resData['detail'] != null) {
        return resData['detail'].toString();
      }
      return e.message ?? e.toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> completeGoogleDoctorSignup({
    required String doctorName,
    required String kmcRegNo,
    required String specialty,
    required String seniority,
    required String hospitalName,
    String? orgId,
  }) async {
    final token = state.pendingGoogleIdToken ?? '';
    if (token.isEmpty) {
      return 'Google session expired. Please click Continue with Google again.';
    }
    try {
      final resp = await _api.doctorRegister(
        firebaseIdToken: token,
        doctorName: doctorName,
        kmcRegNo: kmcRegNo,
        specialty: specialty,
        seniority: seniority,
        hospitalName: hospitalName,
        orgId: orgId,
      );
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      final doctor = Map<String, dynamic>.from((resp['doctor'] as Map?) ?? {});
      state = state.copyWith(
        isAuthenticated: true,
        isDoctorMode: true,
        doctorProfile: doctor,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? hospitalName,
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['email']?.toString() ?? state.pendingGoogleEmail,
        leads: const [],
        products: const [],
        stockouts: const [],
        reps: const [],
        telemetry: const {},
        kolGraph: const {},
        complianceLogs: const [],
        clinicalCases: const [],
        inventoryStatus: const {'summary': {}, 'batches': []},
        doctorQuotas: const {'quotas': [], 'requests': []},
        statusBanner: 'Doctor workspace ready for ${doctor['doctor_name'] ?? doctorName}.',
      );
      _lastGoogleResult = null;
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      if (resData is Map && resData['detail'] != null) {
        return resData['detail'].toString();
      }
      return e.message ?? e.toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> completeGoogleRepSignup({
    required String name,
    String? phone,
    required String track,
    required String specialty,
    required String territory,
    String? orgId,
  }) async {
    final token = state.pendingGoogleIdToken ?? '';
    if (token.isEmpty) {
      return 'Google session expired. Please click Continue with Google again.';
    }
    try {
      final resp = await _api.repRegister(
        firebaseIdToken: token,
        name: name,
        phone: phone,
        track: track,
        specialty: specialty,
        territory: territory,
        orgId: orgId,
      );
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      final rep = Map<String, dynamic>.from((resp['rep'] as Map?) ?? {});
      final role = rep['role_type']?.toString() == 'Trade_OTC'
          ? RepRoleProfile.tradeOtc
          : RepRoleProfile.mrRx;
      state = state.copyWith(
        isAuthenticated: true,
        isDoctorMode: false,
        clearDoctorProfile: true,
        isRepMode: true,
        repProfile: rep,
        activeRole: role,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['email']?.toString() ?? state.pendingGoogleEmail,
        statusBanner: 'Field Rep companion active for ${rep['name'] ?? name}.',
      );
      _lastGoogleResult = null;
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      if (resData is Map && resData['detail'] != null) {
        return resData['detail'].toString();
      }
      return e.message ?? e.toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> cancelPendingGoogleSignup() async {
    _lastGoogleResult = null;
    await FirebaseClient.signOut();
    state = state.copyWith(
      clearPendingGoogle: true,
      isAuthenticated: false,
      isDoctorMode: false,
      clearDoctorProfile: true,
      isRepMode: false,
      clearRepProfile: true,
    );
  }

  Future<void> logoutOrganization() async {
    _lastGoogleResult = null;
    await FirebaseClient.signOut();
    _api.clearOrgId();
    await _db.clearCachedLeads();
    state = FieldAppState(
      apiBaseUrl: _api.baseUrl,
      dropzoneDirPath: state.dropzoneDirPath,
      currentLat: state.currentLat,
      currentLng: state.currentLng,
      isOnline: state.isOnline,
    );
  }

  Future<void> signOut() => logoutOrganization();

  Future<Map<String, dynamic>> createSalesRep(Map<String, dynamic> payload) async {
    final res = await _api.createRep(payload);
    await refreshManagerData();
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

  Future<Map<String, dynamic>> logClinicalCase(Map<String, dynamic> payload) async {
    final res = await _api.createClinicalCase(payload);
    await refreshManagerData();
    return res;
  }

  Future<Map<String, dynamic>> requestDoctorEvaluationSample({
    required String productId,
    required int quantityPacks,
    required int patientCourseEquiv,
    String? clinicalIndication,
  }) async {
    final res = await _api.requestDoctorSample(
      doctorId: state.doctorId,
      productId: productId,
      quantityPacks: quantityPacks,
      patientCourseEquiv: patientCourseEquiv,
      clinicalIndication: clinicalIndication,
    );
    await refreshManagerData();
    return res;
  }

  Future<Map<String, dynamic>> submitDoctorAdrReport({
    String? productId,
    String? productName,
    required String reportedSymptoms,
    required String severity,
    String? patientAgeGroup,
    String? caseNotes,
  }) async {
    final res = await _api.submitDoctorAdr(
      doctorId: state.doctorId,
      productId: productId,
      productName: productName,
      reportedSymptoms: reportedSymptoms,
      severity: severity,
      patientAgeGroup: patientAgeGroup,
      caseNotes: caseNotes,
    );
    await refreshManagerData();
    return res;
  }

  Future<Map<String, dynamic>> submitDoctorMslQuestion({
    String? productCode,
    required String doctorQuestion,
    String? anonymizedCaseNotes,
    String? attachmentFilename,
  }) async {
    final res = await _api.submitDoctorMslInquiry(
      doctorId: state.doctorId,
      doctorName: state.doctorName,
      productCode: productCode,
      doctorQuestion: doctorQuestion,
      anonymizedCaseNotes: anonymizedCaseNotes,
      attachmentFilename: attachmentFilename,
    );
    await refreshManagerData();
    return res;
  }

  Future<CsvParseResult> processCsvContent(String fileName, String csvText) async {
    final parsed = parseAndValidateCsv(csvText, fileName);
    String status = 'Parsed';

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
      malformedCsvRows: [...parsed.malformedRows, ...state.malformedCsvRows]
          .take(50)
          .toList(),
      statusBanner:
          'Dropzone processed $fileName: ${parsed.cleanRows.length} clean, ${parsed.malformedRows.length} malformed.',
    );
    return parsed;
  }

  Future<String> submitOrQueueVoiceDebrief({
    required String leadId,
    String? productId,
    required String transcript,
    required String language,
  }) async {
    final repId = state.activeRepId;
    try {
      final resp = await _api.submitVoiceDebrief(
        leadId: leadId,
        repId: repId,
        productId: productId,
        transcript: transcript,
        language: language,
        gpsLat: state.currentLat,
        gpsLng: state.currentLng,
      );
      await refreshManagerData();
      final adr = resp['adr_detected'] == true;
      return adr
          ? 'Debrief logged & Urgent ADR Ticket escalated to Medical Affairs!'
          : 'Voice debrief synced with GPS check-in.';
    } catch (_) {
      await _db.enqueueAction('voice_debrief', {
        'lead_id': leadId,
        'rep_id': repId,
        'product_id': productId,
        'transcript': transcript,
        'language': language,
        'gps_lat': state.currentLat,
        'gps_lng': state.currentLng,
      });
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return 'Offline: Debrief saved to queue (${pending.length} pending).';
    }
  }

  Future<Map<String, dynamic>> submitOrQueueOcrScan({
    String? filePath,
    List<int>? bytes,
    String? filename,
    String? textHint,
  }) async {
    try {
      final Map<String, dynamic> result;
      if (bytes != null && filename != null) {
        result = await _api.ingestOcrBytes(
          bytes: bytes,
          filename: filename,
          textHint: textHint,
        );
      } else if (filePath != null) {
        result = await _api.ingestOcrImage(filePath: filePath, textHint: textHint);
      } else {
        throw ArgumentError('Either bytes or filePath must be provided.');
      }
      await refreshData();
      return {'queued': false, ...result};
    } catch (_) {
      await _db.enqueueAction('ocr_scan', {
        'file_path': filePath ?? filename ?? 'ocr_upload.jpg',
        'text_hint': textHint,
      });
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return {
        'queued': true,
        'message': 'Offline: OCR scan queued (${pending.length} pending).',
      };
    }
  }

  Future<String> dispatchOrQueueSample({
    required String leadId,
    required String productId,
    required String entryType,
    required int quantityPacks,
    int patientCourses = 1,
  }) async {
    final repId = state.activeRepId;
    if (repId == null || repId.isEmpty) {
      return 'No sales rep registered for this organization. Add a rep under Workforce first.';
    }
    try {
      await _api.dispatchSampleOrScheme(
        leadId: leadId,
        repId: repId,
        productId: productId,
        entryType: entryType,
        quantityPacks: quantityPacks,
        patientCourseEquiv: patientCourses,
      );
      await _db.incrementCachedSamplesUsed(leadId, productId, quantityPacks);
      return 'Statutory dispatch logged & UCPMP quota updated.';
    } catch (_) {
      await _db.enqueueAction('sample_dispatch', {
        'lead_id': leadId,
        'rep_id': repId,
        'product_id': productId,
        'entry_type': entryType,
        'quantity_packs': quantityPacks,
        'patient_course_equiv': patientCourses,
      });
      await _db.incrementCachedSamplesUsed(leadId, productId, quantityPacks);
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return 'Offline: Dispatch queued (${pending.length} pending).';
    }
  }

  Future<int> syncPendingQueue() async {
    if (state.isSyncing) return 0;
    state = state.copyWith(isSyncing: true);
    int synced = 0;

    final pending = await _db.getPendingActions();
    for (final item in pending) {
      try {
        if (item.actionType == 'voice_debrief' || item.actionType == 'adr_report') {
          await _api.submitVoiceDebrief(
            leadId: item.payload['lead_id'] as String,
            repId: item.payload['rep_id'] as String?,
            productId: item.payload['product_id'] as String?,
            transcript: item.payload['transcript'] as String,
            language: (item.payload['language'] as String?) ?? 'en',
            gpsLat: (item.payload['gps_lat'] as num?)?.toDouble(),
            gpsLng: (item.payload['gps_lng'] as num?)?.toDouble(),
          );
        } else if (item.actionType == 'ocr_scan') {
          await _api.ingestOcrImage(
            filePath: item.payload['file_path'] as String,
            textHint: item.payload['text_hint'] as String?,
          );
        } else if (item.actionType == 'sample_dispatch') {
          await _api.dispatchSampleOrScheme(
            leadId: item.payload['lead_id'] as String,
            repId: item.payload['rep_id'] as String,
            productId: item.payload['product_id'] as String,
            entryType: item.payload['entry_type'] as String,
            quantityPacks: item.payload['quantity_packs'] as int,
            patientCourseEquiv: (item.payload['patient_course_equiv'] as int?) ?? 1,
          );
        }
        if (item.localId != null) {
          await _db.removePendingAction(item.localId!);
          synced += 1;
        }
      } catch (_) {
        break;
      }
    }

    final remaining = await _db.getPendingActions();
    state = state.copyWith(
      isSyncing: false,
      pendingSyncCount: remaining.length,
      statusBanner: synced > 0 ? 'Auto-synced $synced offline item(s).' : null,
    );
    return synced;
  }

  Future<List<PendingSyncAction>> getPendingQueueItems() => _db.getPendingActions();
}
