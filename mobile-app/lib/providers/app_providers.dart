import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../models/lead_model.dart';
import '../services/api_client.dart';
import '../services/offline_db.dart';

class FieldAppState {
  final RepRoleProfile activeRole;
  final List<LeadItem> leads;
  final List<ProductItem> products;
  final List<StockoutAlert> stockouts;
  final int pendingSyncCount;
  final bool isOnline;
  final bool isSyncing;
  final double currentLat;
  final double currentLng;
  final String apiBaseUrl;
  final String? statusBanner;

  const FieldAppState({
    this.activeRole = RepRoleProfile.mrRx,
    this.leads = const [],
    this.products = const [],
    this.stockouts = const [],
    this.pendingSyncCount = 0,
    this.isOnline = true,
    this.isSyncing = false,
    this.currentLat = 12.9716,
    this.currentLng = 77.5946,
    this.apiBaseUrl = const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://10.0.2.2:8000',
    ),
    this.statusBanner,
  });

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
    return stockouts
        .where((s) => haversineKm(currentLat, currentLng, s.lat, s.lng) <= 2.0)
        .toList();
  }

  FieldAppState copyWith({
    RepRoleProfile? activeRole,
    List<LeadItem>? leads,
    List<ProductItem>? products,
    List<StockoutAlert>? stockouts,
    int? pendingSyncCount,
    bool? isOnline,
    bool? isSyncing,
    double? currentLat,
    double? currentLng,
    String? apiBaseUrl,
    String? statusBanner,
  }) {
    return FieldAppState(
      activeRole: activeRole ?? this.activeRole,
      leads: leads ?? this.leads,
      products: products ?? this.products,
      stockouts: stockouts ?? this.stockouts,
      pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
      isOnline: isOnline ?? this.isOnline,
      isSyncing: isSyncing ?? this.isSyncing,
      currentLat: currentLat ?? this.currentLat,
      currentLng: currentLng ?? this.currentLng,
      apiBaseUrl: apiBaseUrl ?? this.apiBaseUrl,
      statusBanner: statusBanner,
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

  FieldAppNotifier(this._api) : super(const FieldAppState()) {
    _listenConnectivity();
  }

  void _listenConnectivity() {
    Connectivity().onConnectivityChanged.listen((results) {
      final connected = !results.contains(ConnectivityResult.none);
      state = state.copyWith(isOnline: connected);
      if (connected && state.pendingSyncCount > 0) {
        syncPendingQueue();
      }
    });
  }

  Future<void> initialize() async {
    await refreshGpsCoordinates();
    await refreshData();
  }

  void switchRole(RepRoleProfile role) {
    state = state.copyWith(activeRole: role);
  }

  Future<void> setApiBaseUrl(String newBaseUrl) async {
    _api.setBaseUrl(newBaseUrl);
    state = state.copyWith(apiBaseUrl: _api.baseUrl);
    await refreshData();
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
    } catch (_) {
      // Keep Bengaluru default coordinates in emulator/sandbox
    }
  }

  Future<void> refreshData() async {
    try {
      final leads = await _api.fetchLeads();
      final products = await _api.fetchProducts();
      final stockouts = await _api.fetchStockouts();
      await _db.cacheLeads(leads);
      final pending = await _db.getPendingActions();
      state = state.copyWith(
        leads: leads,
        products: products,
        stockouts: stockouts,
        pendingSyncCount: pending.length,
        isOnline: true,
      );
    } catch (_) {
      final cached = await _db.getCachedLeads();
      final pending = await _db.getPendingActions();
      state = state.copyWith(
        leads: cached.isNotEmpty ? cached : _fallbackDemoLeads(),
        products: state.products.isNotEmpty ? state.products : _fallbackDemoProducts(),
        stockouts: state.stockouts.isNotEmpty ? state.stockouts : _fallbackDemoStockouts(),
        pendingSyncCount: pending.length,
        isOnline: false,
      );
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
        repId: state.activeRole.defaultRepId,
        productId: productId,
        transcript: transcript,
        language: language,
        gpsLat: state.currentLat,
        gpsLng: state.currentLng,
      );
      final adr = resp['adr_detected'] == true;
      return adr
          ? 'Debrief logged & Urgent ADR Ticket escalated to Medical Affairs!'
          : 'Voice debrief synced with GPS check-in.';
    } catch (_) {
      await _db.enqueueAction('voice_debrief', {
        'lead_id': leadId,
        'rep_id': state.activeRole.defaultRepId,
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
    required String filePath,
    String? textHint,
  }) async {
    try {
      final result = await _api.ingestOcrImage(filePath: filePath, textHint: textHint);
      await refreshData();
      return {'queued': false, ...result};
    } catch (_) {
      await _db.enqueueAction('ocr_scan', {
        'file_path': filePath,
        'text_hint': textHint,
      });
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return {
        'queued': true,
        'message': 'Offline: OCR scan queued in SQLite (${pending.length} pending).',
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
    try {
      await _api.dispatchSampleOrScheme(
        leadId: leadId,
        repId: state.activeRole.defaultRepId,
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
        'rep_id': state.activeRole.defaultRepId,
        'product_id': productId,
        'entry_type': entryType,
        'quantity_packs': quantityPacks,
        'patient_course_equiv': patientCourses,
      });
      await _db.incrementCachedSamplesUsed(leadId, productId, quantityPacks);
      final pending = await _db.getPendingActions();
      state = state.copyWith(pendingSyncCount: pending.length, isOnline: false);
      return 'Offline: Dispatch queued in SQLite (${pending.length} pending).';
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

  List<LeadItem> _fallbackDemoLeads() => [
        LeadItem(
          id: 'demo-rx-1',
          fullName: 'Dr. Arvind Kulkarni',
          organizationName: 'Manipal Hospital Bengaluru',
          organizationType: 'Hospital',
          trackType: 'Rx',
          specialty: 'Cardiology',
          cityZone: 'Bengaluru_Central',
          lat: 12.9718,
          lng: 77.5950,
          priority: 'Hot',
          mlScore: 88.4,
          aiConfidence: 0.92,
          consentVerified: true,
          phone: '9845123401',
          email: 'arvind.kulkarni@manipal.org',
          slaDeadlineAt: DateTime.now().add(const Duration(minutes: 75)).toUtc().toIso8601String(),
          ytdSamplesUsed: 4,
        ),
        LeadItem(
          id: 'demo-otc-1',
          fullName: 'MedPlus Indiranagar Flagship',
          organizationName: 'MedPlus Wellness Chain',
          organizationType: 'Pharmacy',
          trackType: 'OTC',
          specialty: 'OTC_Retail',
          cityZone: 'Bengaluru_East',
          lat: 12.9784,
          lng: 77.6408,
          priority: 'Hot',
          mlScore: 84.0,
          aiConfidence: 0.89,
          consentVerified: true,
          phone: '9900223301',
          email: 'orders@medplus-hub.in',
          slaDeadlineAt: DateTime.now().add(const Duration(minutes: 45)).toUtc().toIso8601String(),
        ),
      ];

  List<ProductItem> _fallbackDemoProducts() => const [
        ProductItem(
          id: 'prod-rx-1',
          skuCode: 'RX-CARD-10',
          name: 'CardioShield 10mg',
          trackType: 'Rx',
          therapeuticCategory: 'Cardiology',
          approvedIndications: 'Essential hypertension and chronic stable angina',
          contraindications: 'Severe hypotension, pregnancy',
          isControlledSedative: false,
          annualSampleCap: 12,
          mrpInr: 245.0,
          retailerMarginPct: 16.0,
        ),
        ProductItem(
          id: 'prod-rx-sed',
          skuCode: 'RX-NEUR-05',
          name: 'NeuroCalm 5mg (Controlled)',
          trackType: 'Rx',
          therapeuticCategory: 'Neurology',
          approvedIndications: 'Acute refractory seizure episodes',
          contraindications: 'Respiratory depression',
          isControlledSedative: true,
          annualSampleCap: 0,
          mrpInr: 195.0,
          retailerMarginPct: 14.0,
        ),
        ProductItem(
          id: 'prod-otc-1',
          skuCode: 'OTC-PAIN-50',
          name: 'QuickFlex Pain Gel 50g',
          trackType: 'OTC',
          therapeuticCategory: 'OTC_Retail',
          approvedIndications: 'Topical relief for muscular sprains',
          contraindications: 'Do not apply on broken skin',
          isControlledSedative: false,
          annualSampleCap: 0,
          mrpInr: 135.0,
          retailerMarginPct: 24.0,
        ),
      ];

  List<StockoutAlert> _fallbackDemoStockouts() => const [
        StockoutAlert(
          id: 'stk-1',
          pharmacyName: 'Apollo Pharmacy MG Road',
          cityZone: 'Bengaluru_Central',
          lat: 12.9742,
          lng: 77.6010,
          skuCode: 'RX-CARD-10',
          shortageLevel: 'Critical',
        ),
      ];
}
