import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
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
  final Map<String, dynamic> inventoryStatus;
  final List<Map<String, dynamic>> clinicalCases;
  final Map<String, dynamic>? latestSafetyRegistration;
  final Map<String, dynamic>? peerRecommendationResult;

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
    this.currentLat = 12.9716,
    this.currentLng = 77.5946,
    this.apiBaseUrl = '',
    this.statusBanner,
    this.isAuthenticated = false,
    this.activeOrgId = 'org_default_pharma',
    this.activeOrgName = 'Apex Pharma India',
    this.orgCode = 'PL-APEX01',
    this.adminEmail = 'admin@apexpharma.in',
    this.inventoryStatus = const {'summary': {}, 'batches': []},
    this.clinicalCases = const [],
    this.latestSafetyRegistration,
    this.peerRecommendationResult,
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

  List<LeadItem> get managerFilteredLeads {
    if (managerTrackFilter == 'All') return leads;
    return leads.where((l) => l.trackType == managerTrackFilter).toList();
  }

  List<StockoutAlert> get nearbyStockouts2km {
    return stockouts
        .where((s) => haversineKm(currentLat, currentLng, s.lat, s.lng) <= 2.0)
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
    Map<String, dynamic>? inventoryStatus,
    List<Map<String, dynamic>>? clinicalCases,
    Map<String, dynamic>? latestSafetyRegistration,
    Map<String, dynamic>? peerRecommendationResult,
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
      inventoryStatus: inventoryStatus ?? this.inventoryStatus,
      clinicalCases: clinicalCases ?? this.clinicalCases,
      latestSafetyRegistration: latestSafetyRegistration ?? this.latestSafetyRegistration,
      peerRecommendationResult: peerRecommendationResult ?? this.peerRecommendationResult,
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
        leads: cached.isNotEmpty ? cached : _fallbackDemoLeads(),
        products: state.products.isNotEmpty ? state.products : _fallbackDemoProducts(),
        stockouts: state.stockouts.isNotEmpty ? state.stockouts : _fallbackDemoStockouts(),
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
      state = state.copyWith(
        telemetry: results[0] as Map<String, dynamic>,
        reps: results[1] as List<Map<String, dynamic>>,
        kolGraph: results[2] as Map<String, dynamic>,
        complianceLogs: results[3] as List<Map<String, dynamic>>,
        safetyEvents: results[4] as Map<String, dynamic>,
        mlMetrics: results[5] as Map<String, dynamic>,
        inventoryStatus: results[6] as Map<String, dynamic>,
        clinicalCases: results[7] as List<Map<String, dynamic>>,
      );
    } catch (_) {
      // Offline / backend not running
    }
  }

  Future<String?> signupOrganization({
    required String name,
    required String licenseNo,
    required String adminEmail,
    required String password,
    String city = 'Bengaluru',
  }) async {
    try {
      final idToken = await FirebaseClient.tryGetIdToken(
        email: adminEmail,
        password: password,
        createAccount: true,
      );
      final resp = await _api.orgSignup(
        name: name,
        licenseNo: licenseNo,
        adminEmail: adminEmail,
        password: password,
        firebaseIdToken: idToken,
        city: city,
      );
      state = state.copyWith(
        isAuthenticated: true,
        activeOrgId: resp['org_id']?.toString() ?? 'org_default_pharma',
        activeOrgName: resp['org_name']?.toString() ?? name,
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['admin_email']?.toString() ?? adminEmail,
        statusBanner: 'Organization "$name" provisioned (${resp['org_code']}).',
      );
      await refreshData();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<String?> loginOrganization({
    String? adminEmail,
    String? orgCode,
    String? orgId,
    String? password,
  }) async {
    try {
      String? idToken;
      if (adminEmail != null && adminEmail.isNotEmpty && password != null && password.isNotEmpty) {
        idToken = await FirebaseClient.tryGetIdToken(
          email: adminEmail,
          password: password,
          createAccount: false,
        );
      }
      final resp = await _api.orgLogin(
        adminEmail: adminEmail,
        orgCode: orgCode,
        orgId: orgId,
        password: password,
        firebaseIdToken: idToken,
      );
      state = state.copyWith(
        isAuthenticated: true,
        activeOrgId: resp['org_id']?.toString() ?? 'org_default_pharma',
        activeOrgName: resp['org_name']?.toString() ?? 'Pharma Organization',
        orgCode: resp['org_code']?.toString(),
        adminEmail: resp['admin_email']?.toString() ?? adminEmail,
        statusBanner: 'Signed into ${resp['org_name']} (${resp['org_id']}).',
      );
      await refreshData();
      return null;
    } catch (e) {
      return e.toString();
    }
  }

  Future<void> enterDefaultDemoOrg() async {
    _api.setOrgId('org_default_pharma');
    state = state.copyWith(
      isAuthenticated: true,
      activeOrgId: 'org_default_pharma',
      activeOrgName: 'Apex Pharma India',
      orgCode: 'PL-APEX01',
      adminEmail: 'admin@apexpharma.in',
    );
    await refreshData();
  }

  Future<void> logoutOrganization() async {
    await FirebaseClient.signOut();
    _api.setOrgId('org_default_pharma');
    state = state.copyWith(
      isAuthenticated: false,
      latestSafetyRegistration: null,
      peerRecommendationResult: null,
    );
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

  Future<void> seedBundledSampleCsvs() async {
    const sampleFiles = [
      'bengaluru_cardiology_conference.csv',
      'indiranagar_pharmacy_stockouts.csv',
      'secondary_sales_erp_export.csv',
    ];
    for (final fileName in sampleFiles) {
      final text = await rootBundle.loadString('assets/sample_dropzone/$fileName');
      if (_dropzoneWatcher.supportsDirectoryWatch) {
        await _dropzoneWatcher.copySampleToDropzone(
          state.dropzoneDirPath,
          fileName,
          text,
        );
      } else {
        await processCsvContent(fileName, text);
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
        repId: state.activeRole.defaultRepId,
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
        'rep_id': state.activeRole.defaultRepId,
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
          slaDeadlineAt:
              DateTime.now().add(const Duration(minutes: 75)).toUtc().toIso8601String(),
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
          slaDeadlineAt:
              DateTime.now().add(const Duration(minutes: 45)).toUtc().toIso8601String(),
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
