import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/lead_model.dart';
import '../services/api_client.dart';
import '../services/firebase_client.dart';
import '../services/offline_db.dart';

class RepAppState {
  final RepRoleProfile activeRole;
  final List<LeadItem> leads;
  final List<ProductItem> products;
  final List<StockoutAlert> stockouts;
  final Map<String, dynamic> health;
  final int pendingSyncCount;
  final bool isOnline;
  final bool isSyncing;
  final double currentLat;
  final double currentLng;
  final String apiBaseUrl;
  final bool isAuthenticated;
  final String activeOrgId;
  final String activeOrgName;
  final String? orgCode;
  final Map<String, dynamic>? repProfile;
  final String? pendingGoogleIdToken;
  final String? pendingGoogleEmail;
  final String? pendingGoogleUid;
  final String? pendingGoogleName;
  final String? statusBanner;

  const RepAppState({
    this.activeRole = RepRoleProfile.mrRx,
    this.leads = const [],
    this.products = const [],
    this.stockouts = const [],
    this.health = const {},
    this.pendingSyncCount = 0,
    this.isOnline = true,
    this.isSyncing = false,
    this.currentLat = 0.0,
    this.currentLng = 0.0,
    this.apiBaseUrl = '',
    this.isAuthenticated = false,
    this.activeOrgId = '',
    this.activeOrgName = '',
    this.orgCode,
    this.repProfile,
    this.pendingGoogleIdToken,
    this.pendingGoogleEmail,
    this.pendingGoogleUid,
    this.pendingGoogleName,
    this.statusBanner,
  });

  String get repId => repProfile?['id']?.toString() ?? '';
  String get repName => repProfile?['name']?.toString() ?? '';
  String get repTerritory => repProfile?['territory_zone']?.toString() ?? '';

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

  RepAppState copyWith({
    RepRoleProfile? activeRole,
    List<LeadItem>? leads,
    List<ProductItem>? products,
    List<StockoutAlert>? stockouts,
    Map<String, dynamic>? health,
    int? pendingSyncCount,
    bool? isOnline,
    bool? isSyncing,
    double? currentLat,
    double? currentLng,
    String? apiBaseUrl,
    bool? isAuthenticated,
    String? activeOrgId,
    String? activeOrgName,
    String? orgCode,
    Map<String, dynamic>? repProfile,
    bool clearRepProfile = false,
    String? pendingGoogleIdToken,
    String? pendingGoogleEmail,
    String? pendingGoogleUid,
    String? pendingGoogleName,
    bool clearPendingGoogle = false,
    String? statusBanner,
  }) {
    return RepAppState(
      activeRole: activeRole ?? this.activeRole,
      leads: leads ?? this.leads,
      products: products ?? this.products,
      stockouts: stockouts ?? this.stockouts,
      health: health ?? this.health,
      pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
      isOnline: isOnline ?? this.isOnline,
      isSyncing: isSyncing ?? this.isSyncing,
      currentLat: currentLat ?? this.currentLat,
      currentLng: currentLng ?? this.currentLng,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      activeOrgId: activeOrgId ?? this.activeOrgId,
      activeOrgName: activeOrgName ?? this.activeOrgName,
      orgCode: orgCode ?? this.orgCode,
      repProfile: clearRepProfile ? null : (repProfile ?? this.repProfile),
      pendingGoogleIdToken:
          clearPendingGoogle ? null : (pendingGoogleIdToken ?? this.pendingGoogleIdToken),
      pendingGoogleEmail:
          clearPendingGoogle ? null : (pendingGoogleEmail ?? this.pendingGoogleEmail),
      pendingGoogleUid:
          clearPendingGoogle ? null : (pendingGoogleUid ?? this.pendingGoogleUid),
      pendingGoogleName:
          clearPendingGoogle ? null : (pendingGoogleName ?? this.pendingGoogleName),
      statusBanner: statusBanner,
    );
  }
}

final apiClientProvider = Provider<SalesApiClient>((ref) => SalesApiClient());

final repAppProvider = StateNotifierProvider<RepAppNotifier, RepAppState>((ref) {
  return RepAppNotifier(ref.watch(apiClientProvider));
});

class RepAppNotifier extends StateNotifier<RepAppState> {
  final SalesApiClient _api;
  final MobileOfflineDb _db = MobileOfflineDb.instance;
  GoogleSignInResult? _lastGoogleResult;

  RepAppNotifier(this._api) : super(RepAppState(apiBaseUrl: _api.baseUrl)) {
    _listenConnectivity();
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
    } catch (_) {}
  }

  Future<void> initialize() async {
    await refreshGpsCoordinates();
    if (state.isAuthenticated) {
      await refreshData();
    }
  }

  void switchRole(RepRoleProfile role) {
    state = state.copyWith(activeRole: role);
  }

  Future<void> setApiBaseUrl(String newBaseUrl) async {
    _api.setBaseUrl(newBaseUrl);
    state = state.copyWith(apiBaseUrl: _api.baseUrl);
    if (state.isAuthenticated) {
      await refreshData();
    }
  }

  Future<void> refreshGpsCoordinates() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium),
      );
      state = state.copyWith(currentLat: pos.latitude, currentLng: pos.longitude);
    } catch (_) {}
  }

  Future<String?> continueWithGoogle() async {
    try {
      final googleUser = await MobileFirebaseClient.signInWithGoogle();
      if (googleUser == null) return 'Google Sign-In was cancelled.';
      _lastGoogleResult = googleUser;

      final resp = await _api.repLogin(firebaseIdToken: googleUser.idToken);
      final resolvedOrgId = resp['org_id']?.toString() ?? '';
      _api.setOrgId(resolvedOrgId);
      final rep = Map<String, dynamic>.from((resp['rep'] as Map?) ?? {});
      final role = rep['role_type']?.toString() == 'Trade_OTC'
          ? RepRoleProfile.tradeOtc
          : RepRoleProfile.mrRx;
      state = state.copyWith(
        isAuthenticated: true,
        repProfile: rep,
        activeRole: role,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
        statusBanner: 'Signed in as ${rep['name'] ?? googleUser.email}.',
      );
      await refreshData();
      return null;
    } on DioException catch (e) {
      final resData = e.response?.data;
      final detail = resData is Map ? resData['detail']?.toString() : null;
      if (e.response?.statusCode == 404 && detail == 'REP_NOT_REGISTERED') {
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

  Future<String?> completeRepSignup({
    required String name,
    String? phone,
    required String track,
    required String specialty,
    required String territory,
    String? orgId,
  }) async {
    final token = state.pendingGoogleIdToken ?? '';
    if (token.isEmpty) {
      return 'Google session expired. Please tap Continue with Google again.';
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
        repProfile: rep,
        activeRole: role,
        clearPendingGoogle: true,
        activeOrgId: resolvedOrgId,
        activeOrgName: resp['org_name']?.toString() ?? '',
        orgCode: resp['org_code']?.toString(),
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

  Future<void> cancelPendingSignup() async {
    _lastGoogleResult = null;
    await MobileFirebaseClient.signOut();
    state = state.copyWith(clearPendingGoogle: true, isAuthenticated: false);
  }

  Future<void> signOut() async {
    _lastGoogleResult = null;
    await MobileFirebaseClient.signOut();
    _api.clearOrgId();
    try {
      await _db.clearCachedLeads();
    } catch (_) {}
    state = RepAppState(
      apiBaseUrl: _api.baseUrl,
      currentLat: state.currentLat,
      currentLng: state.currentLng,
      isOnline: state.isOnline,
    );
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
    } catch (_) {
      try {
        final cached = await _db.getCachedLeads();
        final pending = await _db.getPendingActions();
        state = state.copyWith(
          leads: cached,
          pendingSyncCount: pending.length,
          isOnline: false,
        );
      } catch (_) {
        state = state.copyWith(isOnline: false);
      }
    }
  }

  Future<String> submitOrQueueVoiceDebrief({
    required String leadId,
    String? productId,
    required String transcript,
    required String language,
  }) async {
    try {
      final resp = await _api.submitVoiceDebrief(
        leadId: leadId,
        repId: state.repId.isNotEmpty ? state.repId : null,
        productId: productId,
        transcript: transcript,
        language: language,
        gpsLat: state.currentLat,
        gpsLng: state.currentLng,
      );
      await refreshData();
      final adr = resp['adr_detected'] == true;
      final intents = ((resp['detected_intents'] as List?) ?? [])
          .map((e) => e.toString())
          .toList();
      final intentTag = intents.isNotEmpty ? ' · Intents: ${intents.join(', ')}' : '';
      return adr
          ? 'Debrief logged & Urgent ADR Ticket escalated to Medical Affairs!$intentTag'
          : 'Voice debrief synced with GPS check-in.$intentTag';
    } catch (_) {
      await _db.enqueueAction('voice_debrief', {
        'lead_id': leadId,
        'rep_id': state.repId,
        'product_id': productId,
        'transcript': transcript,
        'language': language,
        'gps_lat': state.currentLat,
        'gps_lng': state.currentLng,
      });
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return 'Offline: Debrief saved to SQLite queue (${pending.length} pending).';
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
    final activeRep = state.repId;
    if (activeRep.isEmpty) {
      return 'Sign in as a registered Sales Rep first.';
    }
    try {
      await _api.dispatchSampleOrScheme(
        leadId: leadId,
        repId: activeRep,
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
        'rep_id': activeRep,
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

  Future<String> submitOrQueueLead(Map<String, dynamic> payload) async {
    try {
      await _api.ingestLead(payload);
      await refreshData();
      return 'Lead "${payload['full_name']}" created & routed!';
    } catch (_) {
      await _db.enqueueAction('lead_ingest', payload);
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return 'Offline: Lead "${payload['full_name']}" saved to SQLite queue (${pending.length} pending).';
    }
  }

  Future<void> updateLeadStageOrQueue(String leadId, String stage) async {
    try {
      await _api.updateLeadStage(leadId, stage);
      await refreshData();
    } catch (_) {
      await _db.enqueueAction('stage_update', {'lead_id': leadId, 'stage': stage});
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
    }
  }

  Future<int> syncPendingQueue() async {
    if (state.isSyncing) return 0;
    state = state.copyWith(isSyncing: true);
    var synced = 0;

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
        } else if (item.actionType == 'lead_ingest') {
          await _api.ingestLead(item.payload);
        } else if (item.actionType == 'stage_update') {
          await _api.updateLeadStage(
            item.payload['lead_id'] as String,
            item.payload['stage'] as String,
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

  Future<List<PendingSyncAction>> getPendingQueueItems() async {
    try {
      return await _db.getPendingActions();
    } catch (_) {
      return const [];
    }
  }
}
