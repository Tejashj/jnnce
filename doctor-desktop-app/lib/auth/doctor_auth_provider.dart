import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/doctor_models.dart';
import '../services/api_client.dart';
import '../services/firebase_client.dart';

class DoctorAppState {
  final bool isAuthenticated;
  final bool isOnline;
  final String apiBaseUrl;
  final String activeOrgId;
  final String activeOrgName;
  final String? orgCode;
  final String? email;
  final Map<String, dynamic>? doctorProfile;
  final String? pendingGoogleIdToken;
  final String? pendingGoogleEmail;
  final String? pendingGoogleUid;
  final String? pendingGoogleName;
  final List<ClinicalProductItem> products;
  final List<Map<String, dynamic>> clinicalCases;
  final Map<String, dynamic>? peerRecommendationResult;
  final Map<String, dynamic> doctorQuotas;
  final Map<String, dynamic> safetyEvents;
  final List<Map<String, dynamic>> doctorMslInquiries;
  final List<Map<String, dynamic>> encounters;
  final Map<String, dynamic>? draftEncounterSeed;
  final Map<String, dynamic>? safetyPrefill;
  final int? pendingTabIndex;
  final String? statusBanner;

  const DoctorAppState({
    this.isAuthenticated = false,
    this.isOnline = true,
    this.apiBaseUrl = '',
    this.activeOrgId = '',
    this.activeOrgName = '',
    this.orgCode,
    this.email,
    this.doctorProfile,
    this.pendingGoogleIdToken,
    this.pendingGoogleEmail,
    this.pendingGoogleUid,
    this.pendingGoogleName,
    this.products = const [],
    this.clinicalCases = const [],
    this.peerRecommendationResult,
    this.doctorQuotas = const {'quotas': [], 'requests': []},
    this.safetyEvents = const {'adrs': [], 'medical_inquiries': []},
    this.doctorMslInquiries = const [],
    this.encounters = const [],
    this.draftEncounterSeed,
    this.safetyPrefill,
    this.pendingTabIndex,
    this.statusBanner,
  });

  String get doctorId => doctorProfile?['doctor_id']?.toString() ?? '';
  String get doctorName => doctorProfile?['doctor_name']?.toString() ?? '';
  String get doctorSeniority => doctorProfile?['seniority']?.toString() ?? '';
  String get doctorHospital => doctorProfile?['hospital_name']?.toString() ?? '';
  String get doctorSpecialty => doctorProfile?['specialty']?.toString() ?? '';
  String get doctorKmcRegNo => doctorProfile?['kmc_reg_no']?.toString() ?? '';

  DoctorAppState copyWith({
    bool? isAuthenticated,
    bool? isOnline,
    String? apiBaseUrl,
    String? activeOrgId,
    String? activeOrgName,
    String? orgCode,
    String? email,
    Map<String, dynamic>? doctorProfile,
    bool clearDoctorProfile = false,
    String? pendingGoogleIdToken,
    String? pendingGoogleEmail,
    String? pendingGoogleUid,
    String? pendingGoogleName,
    bool clearPendingGoogle = false,
    List<ClinicalProductItem>? products,
    List<Map<String, dynamic>>? clinicalCases,
    Map<String, dynamic>? peerRecommendationResult,
    Map<String, dynamic>? doctorQuotas,
    Map<String, dynamic>? safetyEvents,
    List<Map<String, dynamic>>? doctorMslInquiries,
    List<Map<String, dynamic>>? encounters,
    Map<String, dynamic>? draftEncounterSeed,
    bool clearDraftEncounterSeed = false,
    Map<String, dynamic>? safetyPrefill,
    bool clearSafetyPrefill = false,
    int? pendingTabIndex,
    bool clearPendingTabIndex = false,
    String? statusBanner,
  }) {
    return DoctorAppState(
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      isOnline: isOnline ?? this.isOnline,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      activeOrgId: activeOrgId ?? this.activeOrgId,
      activeOrgName: activeOrgName ?? this.activeOrgName,
      orgCode: orgCode ?? this.orgCode,
      email: email ?? this.email,
      doctorProfile: clearDoctorProfile ? null : (doctorProfile ?? this.doctorProfile),
      pendingGoogleIdToken:
          clearPendingGoogle ? null : (pendingGoogleIdToken ?? this.pendingGoogleIdToken),
      pendingGoogleEmail:
          clearPendingGoogle ? null : (pendingGoogleEmail ?? this.pendingGoogleEmail),
      pendingGoogleUid:
          clearPendingGoogle ? null : (pendingGoogleUid ?? this.pendingGoogleUid),
      pendingGoogleName:
          clearPendingGoogle ? null : (pendingGoogleName ?? this.pendingGoogleName),
      products: products ?? this.products,
      clinicalCases: clinicalCases ?? this.clinicalCases,
      peerRecommendationResult: peerRecommendationResult ?? this.peerRecommendationResult,
      doctorQuotas: doctorQuotas ?? this.doctorQuotas,
      safetyEvents: safetyEvents ?? this.safetyEvents,
      doctorMslInquiries: doctorMslInquiries ?? this.doctorMslInquiries,
      encounters: encounters ?? this.encounters,
      draftEncounterSeed:
          clearDraftEncounterSeed ? null : (draftEncounterSeed ?? this.draftEncounterSeed),
      safetyPrefill: clearSafetyPrefill ? null : (safetyPrefill ?? this.safetyPrefill),
      pendingTabIndex:
          clearPendingTabIndex ? null : (pendingTabIndex ?? this.pendingTabIndex),
      statusBanner: statusBanner,
    );
  }
}

final apiClientProvider = Provider<DoctorApiClient>((ref) => DoctorApiClient());

final doctorAppProvider = StateNotifierProvider<DoctorAppNotifier, DoctorAppState>((ref) {
  return DoctorAppNotifier(ref.watch(apiClientProvider));
});

class DoctorAppNotifier extends StateNotifier<DoctorAppState> {
  final DoctorApiClient _api;
  GoogleSignInResult? _lastGoogleResult;

  DoctorAppNotifier(this._api) : super(DoctorAppState(apiBaseUrl: _api.baseUrl));

  Future<void> initialize() async {
    if (state.isAuthenticated) {
      await refreshData();
    }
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
      final googleUser = await DesktopFirebaseClient.signInWithGoogle();
      if (googleUser == null) return 'Google Sign-In was cancelled.';
      _lastGoogleResult = googleUser;

      final resp = await _api.doctorLogin(firebaseIdToken: googleUser.idToken);
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      final doctor = Map<String, dynamic>.from((resp['doctor'] as Map?) ?? {});
      state = state.copyWith(
        isAuthenticated: true,
        doctorProfile: doctor,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
        email: resp['email']?.toString() ?? googleUser.email,
        statusBanner: 'Signed in as ${doctor['doctor_name'] ?? googleUser.email}.',
      );
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      final detail = resData is Map ? resData['detail']?.toString() : null;
      if (e.response?.statusCode == 404 && detail == 'DOCTOR_NOT_REGISTERED') {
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
      return e.message ?? e.toString();
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> completeDoctorSignup({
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
        doctorProfile: doctor,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? hospitalName,
        orgCode: resp['org_code']?.toString(),
        email: resp['email']?.toString() ?? state.pendingGoogleEmail,
        statusBanner: 'Doctor workstation activated.',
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

  Future<void> cancelPendingSignup() async {
    _lastGoogleResult = null;
    await DesktopFirebaseClient.signOut();
    state = state.copyWith(clearPendingGoogle: true, isAuthenticated: false);
  }

  Future<void> signOut() async {
    _lastGoogleResult = null;
    await DesktopFirebaseClient.signOut();
    _api.clearOrgId();
    state = DoctorAppState(apiBaseUrl: _api.baseUrl);
  }

  Future<void> refreshData() async {
    try {
      final results = await Future.wait([
        _api.fetchProducts(),
        _api.fetchClinicalCases(),
        _api.fetchSafetyEvents(),
        if (state.doctorId.isNotEmpty)
          _api.fetchDoctorSampleQuotas(
            doctorId: state.doctorId,
            orgId: state.activeOrgId,
          )
        else
          Future.value({'quotas': [], 'requests': []}),
        _api.fetchDoctorMslInquiries(
          doctorId: state.doctorId.isNotEmpty ? state.doctorId : null,
          orgId: state.activeOrgId.isNotEmpty ? state.activeOrgId : null,
        ),
        _api.fetchDoctorEncounters(
          orgId: state.activeOrgId.isNotEmpty ? state.activeOrgId : null,
        ),
      ]);
      state = state.copyWith(
        products: results[0] as List<ClinicalProductItem>,
        clinicalCases: results[1] as List<Map<String, dynamic>>,
        safetyEvents: results[2] as Map<String, dynamic>,
        doctorQuotas: results[3] as Map<String, dynamic>,
        doctorMslInquiries: results[4] as List<Map<String, dynamic>>,
        encounters: results[5] as List<Map<String, dynamic>>,
        isOnline: true,
      );
    } catch (_) {
      state = state.copyWith(isOnline: false);
    }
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
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> requestEvaluationSample({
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
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> submitAdrReport({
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
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> submitMslQuestion({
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
    await refreshData();
    return res;
  }

  Future<Map<String, dynamic>> checkInteractions({
    required List<dynamic> medicines,
    required String ageGroup,
    bool isPregnant = false,
    List<String> comorbidities = const [],
  }) async {
    return _api.checkDrugInteractions(
      medicines: medicines,
      ageGroup: ageGroup,
      isPregnant: isPregnant,
      comorbidities: comorbidities,
    );
  }

  Future<Map<String, dynamic>> saveEncounter(Map<String, dynamic> payload) async {
    final res = await _api.saveDoctorEncounter(payload);
    await refreshData();
    return res;
  }

  void openEncounterFollowUp(Map<String, dynamic> encounter) {
    state = state.copyWith(
      draftEncounterSeed: {
        ...encounter,
        '_seedNonce': DateTime.now().microsecondsSinceEpoch,
      },
      pendingTabIndex: 0,
    );
  }

  void openSideEffectReport({
    String? productId,
    String? productName,
    String? ageGroup,
    String? otherMedicines,
  }) {
    state = state.copyWith(
      safetyPrefill: {
        'mode': 'adr',
        if (productId != null) 'product_id': productId,
        if (productName != null) 'product_name': productName,
        if (ageGroup != null) 'age_group': ageGroup,
        if (otherMedicines != null) 'adr_notes': otherMedicines,
        '_seedNonce': DateTime.now().microsecondsSinceEpoch,
      },
      pendingTabIndex: 3,
    );
  }

  void openMedicalQuestion({
    String? productCode,
    String? question,
    String? caseSummary,
  }) {
    state = state.copyWith(
      safetyPrefill: {
        'mode': 'msl',
        if (productCode != null) 'product_code': productCode,
        if (question != null) 'question': question,
        if (caseSummary != null) 'case_notes': caseSummary,
        '_seedNonce': DateTime.now().microsecondsSinceEpoch,
      },
      pendingTabIndex: 3,
    );
  }

  void clearPendingTab() {
    state = state.copyWith(clearPendingTabIndex: true);
  }

  void clearDraftEncounterSeed() {
    state = state.copyWith(clearDraftEncounterSeed: true);
  }

  void clearSafetyPrefill() {
    state = state.copyWith(clearSafetyPrefill: true);
  }
}
