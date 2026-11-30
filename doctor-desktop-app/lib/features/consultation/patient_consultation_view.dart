import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/doctor_auth_provider.dart';
import '../../models/doctor_models.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class _RxLineItem {
  final ClinicalProductItem? product;
  final String name;
  final String? skuCode;
  final String dose;
  final String frequency;
  final int durationDays;
  final String instructions;
  bool attachStarterPack = false;
  int starterPackCount = 1;

  _RxLineItem({
    this.product,
    required this.name,
    this.skuCode,
    required this.dose,
    required this.frequency,
    required this.durationDays,
    required this.instructions,
  });
}

class PatientConsultationView extends ConsumerStatefulWidget {
  const PatientConsultationView({super.key});

  @override
  ConsumerState<PatientConsultationView> createState() => _PatientConsultationViewState();
}

class _PatientConsultationViewState extends ConsumerState<PatientConsultationView> {
  final TextEditingController _patientRefCtrl = TextEditingController();
  final TextEditingController _ageCtrl = TextEditingController(text: '45');
  final TextEditingController _bpCtrl = TextEditingController(text: '128/82');
  final TextEditingController _pulseCtrl = TextEditingController(text: '76');
  final TextEditingController _tempCtrl = TextEditingController(text: '98.4 F');
  final TextEditingController _complaintCtrl = TextEditingController();
  final TextEditingController _diagnosisCtrl = TextEditingController();
  final TextEditingController _ongoingMedsCtrl = TextEditingController();
  final TextEditingController _ongoingPickerCtrl = TextEditingController();
  final TextEditingController _notesCtrl = TextEditingController();
  final TextEditingController _medPickerCtrl = TextEditingController();
  final TextEditingController _weightKgCtrl = TextEditingController(text: '60');
  final TextEditingController _mgPerKgCtrl = TextEditingController(text: '10');

  bool _isPregnant = false;
  String _ageGroup = 'adult_18_64';
  String _selectedDose = '1 tablet';
  String? _customCalculatedDose;
  int _calcDosesPerDay = 2;
  double _renalFactor = 1.0;
  String _selectedFreq = '1-0-0 (Once Morning)';
  int _selectedDurationDays = 14;
  String _selectedInstructions = 'After Food';
  final Set<String> _selectedComorbidities = {};
  final List<String> _ongoingMedChips = [];
  final List<_RxLineItem> _prescribedItems = [];

  String? _selectedProductId;
  String? _followUpSourceId;
  int? _lastSeedNonce;

  Map<String, dynamic>? _ddiResult;
  bool _checkingDdi = false;
  bool _showSecondOpinion = false;
  bool _loadingSecondOpinion = false;
  bool _savingEncounter = false;
  bool _sharingCase = false;
  String? _feedbackBanner;
  bool _feedbackIsError = false;

  static const _comorbidityOptions = [
    'Hypertension',
    'Type 2 Diabetes',
    'Renal Impairment',
    'Hepatic Impairment',
    'Asthma / COPD',
  ];

  static const _commonDiagnoses = [
    'Dyslipidemia',
    'Resistant Hypertension',
    'Type 2 Diabetes Mellitus',
    'Post-PCI Care',
    'Acute Upper Respiratory Infection',
  ];

  static const _baselineOngoingAgents = [
    'Metformin',
    'Amlodipine',
    'Aspirin',
    'Pantoprazole',
  ];

  static const _doseOptions = [
    '1 tablet',
    '1/2 tablet',
    '2 tablets',
    '1 capsule',
    '5 ml',
    '10 ml',
    '1 injection',
  ];

  static const _frequencyOptions = [
    '1-0-0 (Once Morning)',
    '0-0-1 (Once Night)',
    '1-0-1 (Twice Daily)',
    '1-1-1 (Thrice Daily)',
    'SOS (As Needed)',
  ];

  static const _durationOptions = [3, 5, 7, 14, 30, 90];

  static const _instructionOptions = [
    'After Food',
    'Before Food',
    'With Water at Bedtime',
    'Empty Stomach',
  ];

  static const _ageLabels = <String, String>{
    'pediatric_0_12': 'Child (0-12 yrs)',
    'adolescent_13_17': 'Teen (13-17 yrs)',
    'adult_18_64': 'Adult (18-64 yrs)',
    'geriatric_65_plus': 'Senior (65+ yrs)',
  };

  @override
  void dispose() {
    _patientRefCtrl.dispose();
    _ageCtrl.dispose();
    _bpCtrl.dispose();
    _pulseCtrl.dispose();
    _tempCtrl.dispose();
    _complaintCtrl.dispose();
    _diagnosisCtrl.dispose();
    _ongoingMedsCtrl.dispose();
    _ongoingPickerCtrl.dispose();
    _notesCtrl.dispose();
    _medPickerCtrl.dispose();
    _weightKgCtrl.dispose();
    _mgPerKgCtrl.dispose();
    super.dispose();
  }

  void _stepAge(int delta) {
    final current = int.tryParse(_ageCtrl.text.trim()) ?? 45;
    final nextAge = (current + delta).clamp(0, 120);
    _ageCtrl.text = nextAge.toString();
    _syncAgeGroupFromText(_ageCtrl.text);
  }

  void _syncAgeGroupFromText(String val) {
    final age = int.tryParse(val.trim());
    if (age == null) return;
    final next = age <= 12
        ? 'pediatric_0_12'
        : (age <= 17 ? 'adolescent_13_17' : (age >= 65 ? 'geriatric_65_plus' : 'adult_18_64'));
    if (next != _ageGroup) {
      setState(() => _ageGroup = next);
      _runLiveDdiCheck();
    } else {
      setState(() {});
    }
  }

  void _consumeDraftSeedIfAny(DoctorAppState state) {
    final seed = state.draftEncounterSeed;
    if (seed == null) return;
    final nonce = seed['_seedNonce'] as int?;
    if (nonce != null && nonce == _lastSeedNonce) return;
    _lastSeedNonce = nonce;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final vitals = (seed['vitals_json'] as Map?) ?? {};
      final comorbs = ((seed['comorbidities_json'] as List?) ?? []).map((e) => e.toString());
      final ongoing = ((seed['ongoing_medications_json'] as List?) ?? []).map((e) => e.toString());
      final rxRaw = (seed['prescribed_items_json'] as List?) ?? [];

      setState(() {
        _followUpSourceId = seed['encounter_id']?.toString();
        _patientRefCtrl.text = seed['patient_ref']?.toString() ?? '';
        _ageCtrl.text = (seed['patient_age'] ?? 40).toString();
        _ageGroup = seed['age_group']?.toString() ?? 'adult_18_64';
        _isPregnant = seed['is_pregnant'] == true || seed['is_pregnant'] == 1;
        _selectedComorbidities
          ..clear()
          ..addAll(comorbs);
        _bpCtrl.text = vitals['bp']?.toString() ?? '128/82';
        _pulseCtrl.text = vitals['pulse']?.toString() ?? '76';
        _tempCtrl.text = vitals['temp']?.toString() ?? '98.4 F';
        _complaintCtrl.text = seed['chief_complaint']?.toString() ?? '';
        _diagnosisCtrl.text = seed['diagnosis']?.toString() ?? '';
        _ongoingMedsCtrl.text = ongoing.join(', ');
        _ongoingMedChips
          ..clear()
          ..addAll(ongoing.where((e) => e.trim().isNotEmpty));
        _notesCtrl.text = seed['clinical_notes']?.toString() ?? '';
        _prescribedItems.clear();
        for (final raw in rxRaw) {
          final m = Map<String, dynamic>.from(raw as Map);
          final prod = state.products
              .where((p) =>
                  p.id == m['product_id']?.toString() ||
                  p.skuCode == m['sku_code']?.toString())
              .firstOrNull;
          _prescribedItems.add(
            _RxLineItem(
              product: prod,
              name: m['name']?.toString() ?? prod?.name ?? 'Medicine',
              skuCode: m['sku_code']?.toString() ?? prod?.skuCode,
              dose: m['dose']?.toString() ?? '1 tablet',
              frequency: m['frequency']?.toString() ?? 'Once daily',
              durationDays: (m['duration_days'] as num?)?.toInt() ?? 7,
              instructions: m['instructions']?.toString() ?? 'After food',
            ),
          );
        }
        _feedbackBanner = 'Loaded previous prescription for follow-up review.';
        _feedbackIsError = false;
      });
      ref.read(doctorAppProvider.notifier).clearDraftEncounterSeed();
      _runLiveDdiCheck();
    });
  }

  List<String> _parsedOngoingMeds() {
    final typed = _ongoingMedsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    return <String>{..._ongoingMedChips, ...typed}.toList();
  }

  void _addOngoingMed(String med) {
    final clean = med.trim();
    if (clean.isEmpty) return;
    setState(() {
      if (!_ongoingMedChips.any((e) => e.toLowerCase() == clean.toLowerCase())) {
        _ongoingMedChips.add(clean);
      }
      _ongoingPickerCtrl.clear();
    });
    _runLiveDdiCheck();
  }

  Future<void> _runLiveDdiCheck() async {
    final combined = <dynamic>[
      ..._parsedOngoingMeds(),
      ..._prescribedItems.map((item) => item.product?.id ?? item.skuCode ?? item.name),
    ];
    if (combined.isEmpty) {
      if (mounted) setState(() => _ddiResult = null);
      return;
    }
    setState(() => _checkingDdi = true);
    try {
      final res = await ref.read(doctorAppProvider.notifier).checkInteractions(
            medicines: combined,
            ageGroup: _ageGroup,
            isPregnant: _isPregnant,
            comorbidities: _selectedComorbidities.toList(),
          );
      if (mounted) setState(() => _ddiResult = res);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _checkingDdi = false);
    }
  }

  void _addMedicineToPad(ClinicalProductItem product) {
    setState(() {
      _prescribedItems.add(
        _RxLineItem(
          product: product,
          name: product.name,
          skuCode: product.skuCode,
          dose: _selectedDose,
          frequency: _selectedFreq,
          durationDays: _selectedDurationDays.clamp(1, 365),
          instructions: _selectedInstructions,
        ),
      );
      _feedbackBanner = null;
    });
    _runLiveDdiCheck();
  }

  int _remainingQuotaForProduct(DoctorAppState state, ClinicalProductItem? product) {
    if (product == null) return 0;
    final list = (state.doctorQuotas['quotas'] as List?) ?? [];
    for (final raw in list) {
      final q = raw as Map;
      if (q['product_id']?.toString() == product.id || q['sku_code']?.toString() == product.skuCode) {
        return (q['remaining_packs'] as num?)?.toInt() ?? 12;
      }
    }
    return product.annualSampleCap;
  }

  (String, Color) _safetyClearanceFor(ClinicalProductItem? p) {
    if (p == null) return ('Checked', PharmaLeadColors.infoSky);
    final cohort = _isPregnant ? 'pregnancy' : _ageGroup;
    final entry = p.ageGroupSuitability[cohort];
    final status = entry is Map ? (entry['status']?.toString() ?? 'Safe') : 'Safe';
    if (p.safetyVerdict == 'Blocked_Unsafe' || status == 'Contraindicated') {
      return ('Avoid: $status', PharmaLeadColors.hotCritical);
    }
    if (status == 'Caution' || status == 'Restricted' || p.safetyVerdict == 'Restricted') {
      return ('Caution ($cohort)', PharmaLeadColors.warmWarning);
    }
    return ('Safe ($cohort)', PharmaLeadColors.compliantGreen);
  }

  Future<void> _fetchSecondOpinion(DoctorAppState state) async {
    final diag = _diagnosisCtrl.text.trim();
    final comp = _complaintCtrl.text.trim();
    final caseDesc = [diag, comp, ..._selectedComorbidities].where((s) => s.isNotEmpty).join(' · ');
    if (caseDesc.isEmpty) {
      setState(() {
        _feedbackBanner = 'Enter a primary diagnosis or symptoms before asking for a second opinion.';
        _feedbackIsError = true;
      });
      return;
    }
    setState(() {
      _showSecondOpinion = true;
      _loadingSecondOpinion = true;
      _feedbackBanner = null;
    });
    try {
      await ref.read(doctorAppProvider.notifier).recommendForJuniorCase(
            juniorHospital: state.doctorHospital.isNotEmpty ? state.doctorHospital : 'Clinic',
            specialty: state.doctorSpecialty.isNotEmpty ? state.doctorSpecialty : 'General_Medicine',
            patientAgeGroup: _isPregnant ? 'pregnancy' : _ageGroup,
            caseDescription: caseDesc,
          );
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedbackBanner = 'Second opinion lookup error: $e';
          _feedbackIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _loadingSecondOpinion = false);
    }
  }

  void _applyRecommendedProduct(DoctorAppState state, Map<String, dynamic> rec) {
    final sku = rec['prescribed_product_code']?.toString() ?? '';
    final prod = state.products.where((p) => p.skuCode == sku).firstOrNull;
    if (prod != null) {
      _addMedicineToPad(prod);
      setState(() {
        _feedbackBanner = 'Added ${prod.name} (${prod.skuCode}) from Second Opinion to prescription.';
        _feedbackIsError = false;
      });
    } else {
      setState(() {
        _prescribedItems.add(
          _RxLineItem(
            name: rec['product_name']?.toString() ?? sku,
            skuCode: sku,
            dose: '1 tablet',
            frequency: 'Once daily',
            durationDays: 14,
            instructions: 'After food',
          ),
        );
      });
      _runLiveDdiCheck();
    }
  }

  Future<void> _savePrescription(DoctorAppState state) async {
    if (_patientRefCtrl.text.trim().isEmpty || _diagnosisCtrl.text.trim().isEmpty) {
      setState(() {
        _feedbackBanner = 'Patient Ref ID and Primary Diagnosis are required before signing.';
        _feedbackIsError = true;
      });
      return;
    }
    if (_prescribedItems.isEmpty) {
      setState(() {
        _feedbackBanner = 'Add at least one medicine to the prescription pad before saving.';
        _feedbackIsError = true;
      });
      return;
    }
    setState(() {
      _savingEncounter = true;
      _feedbackBanner = null;
    });
    try {
      final res = await ref.read(doctorAppProvider.notifier).saveEncounter({
        if (_followUpSourceId != null) 'encounter_id': _followUpSourceId,
        'doctor_id': state.doctorId.isNotEmpty ? state.doctorId : 'doc_local',
        'patient_ref': _patientRefCtrl.text.trim(),
        'patient_age': int.tryParse(_ageCtrl.text.trim()) ?? 40,
        'age_group': _ageGroup,
        'is_pregnant': _isPregnant,
        'comorbidities': _selectedComorbidities.toList(),
        'vitals': {
          'bp': _bpCtrl.text.trim(),
          'pulse': _pulseCtrl.text.trim(),
          'temp': _tempCtrl.text.trim(),
        },
        'chief_complaint': _complaintCtrl.text.trim(),
        'diagnosis': _diagnosisCtrl.text.trim(),
        'ongoing_medications': _parsedOngoingMeds(),
        'prescribed_items': _prescribedItems
            .map(
              (item) => {
                if (item.product != null) 'product_id': item.product!.id,
                if (item.skuCode != null) 'sku_code': item.skuCode,
                'name': item.name,
                if (item.product != null) 'composition': item.product!.composition,
                'dose': item.dose,
                'frequency': item.frequency,
                'duration_days': item.durationDays,
                'instructions': item.instructions,
                'trial_pack_packs': item.attachStarterPack ? item.starterPackCount : 0,
                'trial_pack_courses': 1,
              },
            )
            .toList(),
        'clinical_notes': _notesCtrl.text.trim(),
        'status': _followUpSourceId != null ? 'Follow_Up_Logged' : 'Signed',
      });
      final packs = (res['trial_packs_dispensed'] as List?) ?? [];
      final encMap = Map<String, dynamic>.from((res['encounter'] as Map?) ?? {});
      if (mounted) {
        setState(() {
          _followUpSourceId = encMap['encounter_id']?.toString();
          _feedbackIsError = false;
          _feedbackBanner = packs.isNotEmpty
              ? 'Signed & saved prescription (${encMap['encounter_id']}) and logged starter pack quota.'
              : 'Signed & saved prescription (${encMap['encounter_id']}) cleanly.';
        });
        await _showSignedRxSummaryDialog(state, encMap, packs);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedbackIsError = true;
          _feedbackBanner = 'Could not save prescription: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _savingEncounter = false);
    }
  }

  Future<void> _showSignedRxSummaryDialog(
    DoctorAppState state,
    Map<String, dynamic> encounter,
    List<dynamic> packs,
  ) async {
    final encId = encounter['encounter_id']?.toString() ?? 'SIGNED-RX';
    final rxLines = _prescribedItems
        .asMap()
        .entries
        .map(
          (e) =>
              '${e.key + 1}. ${e.value.name} (${e.value.skuCode ?? 'Formulary'}) — ${e.value.dose} | ${e.value.frequency} | ${e.value.durationDays} days | ${e.value.instructions}'
              '${e.value.attachStarterPack ? ' [Starter Pack: ${e.value.starterPackCount}]' : ''}',
        )
        .join('\n');

    final formattedText = [
      'PHARMALEAD MD · SIGNED E-PRESCRIPTION ($encId)',
      'Doctor: ${state.doctorName} · ${state.doctorHospital}',
      'Patient Ref: ${_patientRefCtrl.text.trim()} · Age: ${_ageCtrl.text.trim()} yrs ($_ageGroup)${_isPregnant ? ' · Pregnant' : ''}',
      'Vitals: BP ${_bpCtrl.text.trim()} | Pulse ${_pulseCtrl.text.trim()} | Temp ${_tempCtrl.text.trim()}',
      'Diagnosis: ${_diagnosisCtrl.text.trim()}',
      if (_selectedComorbidities.isNotEmpty)
        'Comorbidities: ${_selectedComorbidities.join(', ')}',
      '',
      'Rx:',
      rxLines,
      if (_notesCtrl.text.trim().isNotEmpty) '\nClinical Notes: ${_notesCtrl.text.trim()}',
    ].join('\n');

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: PharmaLeadColors.surfaceModal,
        title: Row(
          children: [
            const Icon(Icons.verified, color: PharmaLeadColors.compliantGreen),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Signed E-Prescription ($encId)',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Patient: ${_patientRefCtrl.text.trim()} (${_ageCtrl.text.trim()}y) · Diagnosis: ${_diagnosisCtrl.text.trim()}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  'Vitals: BP ${_bpCtrl.text.trim()} · Pulse ${_pulseCtrl.text.trim()} · Temp ${_tempCtrl.text.trim()}',
                  style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: PharmaLeadColors.inputFill,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: PharmaLeadColors.hairlineBorder),
                  ),
                  child: SelectableText(
                    formattedText,
                    style: PharmaLeadTheme.numericStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (packs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  StatusBadge(
                    label: '${packs.length} starter pack line(s) logged cleanly to quota',
                    color: PharmaLeadColors.clinicalTealBright,
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: formattedText));
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Copied formatted Rx to clipboard.')),
                );
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy Formatted Rx'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _shareSolvedCase(DoctorAppState state) async {
    if (_prescribedItems.isEmpty || _diagnosisCtrl.text.trim().isEmpty) {
      setState(() {
        _feedbackBanner = 'Enter diagnosis and add a prescribed medicine before sharing this solved case.';
        _feedbackIsError = true;
      });
      return;
    }
    final first = _prescribedItems.first;
    final sku = first.skuCode ?? '';
    if (sku.isEmpty) {
      setState(() {
        _feedbackBanner = 'Select a catalog medicine to share this case cleanly.';
        _feedbackIsError = true;
      });
      return;
    }
    setState(() {
      _sharingCase = true;
      _feedbackBanner = null;
    });
    try {
      await ref.read(doctorAppProvider.notifier).logClinicalCase({
        'doctor_id': state.doctorId.isNotEmpty ? state.doctorId : null,
        'doctor_name': state.doctorName,
        'doctor_seniority':
            state.doctorSeniority.isNotEmpty ? state.doctorSeniority : 'Consultant',
        'hospital_name': state.doctorHospital.isNotEmpty ? state.doctorHospital : 'Clinic',
        'specialty': state.doctorSpecialty.isNotEmpty ? state.doctorSpecialty : 'General_Medicine',
        'case_summary':
            'Diagnosis: ${_diagnosisCtrl.text.trim()}. ${_complaintCtrl.text.trim()} ${_notesCtrl.text.trim()}'.trim(),
        'peculiar_flags': _selectedComorbidities.toList(),
        'prescribed_product_code': sku,
        'patient_age_group': _isPregnant ? 'pregnancy' : _ageGroup,
        'outcome_notes': 'Signed consultation protocol (${first.dose}, ${first.frequency}).',
      });
      if (mounted) {
        setState(() {
          _feedbackIsError = false;
          _feedbackBanner = 'Solved case shared anonymously to help junior doctors.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedbackIsError = true;
          _feedbackBanner = 'Share case blocked: $e';
        });
      }
    } finally {
      if (mounted) setState(() => _sharingCase = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(doctorAppProvider);
    _consumeDraftSeedIfAny(state);

    final products = state.products;
    final selectedProduct = products.any((p) => p.id == _selectedProductId)
        ? products.firstWhere((p) => p.id == _selectedProductId)
        : (products.isNotEmpty ? products.first : null);

    final ddiAlerts = ((_ddiResult?['alerts'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final hasCritical = _ddiResult?['has_critical_conflict'] == true;

    final secondOpinion = state.peerRecommendationResult;
    final recs = ((secondOpinion?['recommendations'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return RefreshIndicator(
      onRefresh: () => ref.read(doctorAppProvider.notifier).refreshData(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          GlassCard(
            padding: const EdgeInsets.all(14),
            borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
            child: const SectionHeader(
              icon: Icons.medical_information_outlined,
              title: 'Treat Patient & Write Safe E-Prescription',
              subtitle:
                  'How this works: Enter patient age, health conditions, and current medicines on the left, build your prescription on the right for automatic interaction & starter-pack checks, or ask AI Second Opinion.',
              accentColor: PharmaLeadColors.clinicalTealBright,
            ),
          ),
          const SizedBox(height: 16),

          if (_feedbackBanner != null) ...[
            GlassCard(
              padding: const EdgeInsets.all(12),
              borderColor: _feedbackIsError
                  ? PharmaLeadColors.hotCritical
                  : PharmaLeadColors.compliantGreen,
              child: Text(
                _feedbackBanner!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: _feedbackIsError
                      ? PharmaLeadColors.hotCritical
                      : PharmaLeadColors.compliantGreen,
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],

          LayoutBuilder(
            builder: (context, constraints) {
              final leftPane = _buildAssessmentPane(state);
              final rightPane = _buildPrescriptionPane(
                state: state,
                products: products,
                selectedProduct: selectedProduct,
                ddiAlerts: ddiAlerts,
                hasCritical: hasCritical,
              );

              if (constraints.maxWidth >= 980) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 5, child: leftPane),
                    const SizedBox(width: 16),
                    Expanded(flex: 6, child: rightPane),
                  ],
                );
              }
              return Column(
                children: [
                  leftPane,
                  const SizedBox(height: 16),
                  rightPane,
                ],
              );
            },
          ),

          const SizedBox(height: 16),

          // Contextual Action Bar
          GlassCard(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: _loadingSecondOpinion ? null : () => _fetchSecondOpinion(state),
                  icon: const Icon(Icons.psychology_outlined, size: 18),
                  label: Text(
                    _loadingSecondOpinion
                        ? 'Finding Matching Cases...'
                        : 'Second Opinion (AI Case Match)',
                  ),
                ),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _sharingCase ? null : () => _shareSolvedCase(state),
                      icon: const Icon(Icons.school_outlined, size: 18),
                      label: Text(
                        _sharingCase
                            ? 'Sharing Case...'
                            : 'Share Solved Case to Help Junior Doctors',
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _savingEncounter ? null : () => _savePrescription(state),
                      icon: const Icon(Icons.verified_outlined, size: 18),
                      label: Text(
                        _savingEncounter ? 'Checking & Signing...' : 'Sign & Save Prescription',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_showSecondOpinion && secondOpinion != null) ...[
            const SizedBox(height: 16),
            GlassCard(
              borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    icon: Icons.auto_awesome_outlined,
                    title: 'Second Opinion Matches (${recs.length})',
                    subtitle: 'Anonymized cases treated by senior specialists with verified safety clearance.',
                    accentColor: PharmaLeadColors.infoSky,
                    trailing: StatusBadge(
                      label: 'Search: ${secondOpinion['retrieval_mode'] ?? 'hybrid_neural_rrf'}',
                      color: PharmaLeadColors.infoSky,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (recs.isEmpty)
                    const Text(
                      'No matching prior specialist cases in this workspace yet.',
                      style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
                    )
                  else
                    ...recs.map((r) {
                      final rerank = (r['rerank_confidence'] as num?)?.toDouble();
                      return GlassCard(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${r['product_name']} (${r['prescribed_product_code']})',
                                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                  ),
                                ),
                                if (rerank != null) ...[
                                  StatusBadge(
                                    label: 'Confidence ${(rerank * 100).toStringAsFixed(0)}%',
                                    color: PharmaLeadColors.infoSky,
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                StatusBadge(
                                  label: '${r['case_similarity_pct']}% Match',
                                  color: PharmaLeadColors.compliantGreen,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${r['senior_kol_name']} · ${r['hospital_link']}',
                              style: const TextStyle(fontSize: 11, color: PharmaLeadColors.infoSky),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              r['clinical_rationale']?.toString() ?? '',
                              style: const TextStyle(
                                fontSize: 12,
                                color: PharmaLeadColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Align(
                              alignment: Alignment.centerRight,
                              child: FilledButton.tonalIcon(
                                onPressed: () => _applyRecommendedProduct(state, r),
                                icon: const Icon(Icons.add_circle_outline, size: 16),
                                label: const Text('Apply to Prescription'),
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAssessmentPane(DoctorAppState state) {
    final ongoingCandidates = <String>{
      ...state.products.map((p) => p.name),
      ..._baselineOngoingAgents,
    }.toList();

    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            icon: Icons.person_search_outlined,
            title: '1. Patient Assessment & Diagnosis',
            subtitle: 'Use an anonymized reference ID — never enter patient names.',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _patientRefCtrl,
            decoration: const InputDecoration(
              labelText: 'Anonymized Patient Ref ID',
              hintText: 'e.g. PT-2026-014',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    IconButton.outlined(
                      tooltip: 'Decrease Age',
                      onPressed: () => _stepAge(-1),
                      icon: const Icon(Icons.remove, size: 16),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: _ageCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: _syncAgeGroupFromText,
                        decoration: const InputDecoration(
                          labelText: 'Age (yrs)',
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    IconButton.outlined(
                      tooltip: 'Increase Age',
                      onPressed: () => _stepAge(1),
                      icon: const Icon(Icons.add, size: 16),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 4,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _ageLabels.containsKey(_ageGroup) ? _ageGroup : 'adult_18_64',
                  decoration: const InputDecoration(labelText: 'Age Group', isDense: true),
                  items: _ageLabels.entries
                      .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _ageGroup = v);
                      _runLiveDdiCheck();
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Patient is pregnant', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              'Enables stricter pregnancy safety warnings automatically',
              style: TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
            ),
            value: _isPregnant,
            onChanged: (v) {
              setState(() => _isPregnant = v);
              _runLiveDdiCheck();
            },
          ),
          const SizedBox(height: 8),
          const Text(
            'Existing Health Conditions (1-Click Comorbidity Toggle)',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: PharmaLeadColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _comorbidityOptions.map((c) {
              final selected = _selectedComorbidities.contains(c);
              return FilterChip(
                label: Text(c, style: const TextStyle(fontSize: 11)),
                selected: selected,
                onSelected: (val) {
                  setState(() {
                    if (val) {
                      _selectedComorbidities.add(c);
                    } else {
                      _selectedComorbidities.remove(c);
                    }
                  });
                  _runLiveDdiCheck();
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _bpCtrl,
                  decoration: const InputDecoration(labelText: 'Blood Pressure', isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _pulseCtrl,
                  decoration: const InputDecoration(labelText: 'Pulse', isDense: true),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _tempCtrl,
                  decoration: const InputDecoration(labelText: 'Temperature', isDense: true),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _complaintCtrl,
            decoration: const InputDecoration(
              labelText: 'Main Symptoms / Reason for Visit',
              hintText: 'e.g. Chest discomfort on exertion for 2 weeks',
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _diagnosisCtrl,
            decoration: const InputDecoration(
              labelText: 'Primary Diagnosis *',
              hintText: 'Select a common diagnosis chip or type details',
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _commonDiagnoses
                .map(
                  (dx) => ActionChip(
                    label: Text('+ $dx', style: const TextStyle(fontSize: 11)),
                    onPressed: () {
                      final cur = _diagnosisCtrl.text.trim();
                      setState(() {
                        if (cur.isEmpty) {
                          _diagnosisCtrl.text = dx;
                        } else if (!cur.contains(dx)) {
                          _diagnosisCtrl.text = '$cur; $dx';
                        }
                      });
                    },
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 12),
          const Text(
            'Ongoing Home Medications',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: PharmaLeadColors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: DropdownMenu<String>(
                  controller: _ongoingPickerCtrl,
                  expandedInsets: EdgeInsets.zero,
                  enableFilter: true,
                  enableSearch: true,
                  requestFocusOnTap: true,
                  label: const Text('Pick or Search Home Medicine'),
                  dropdownMenuEntries: ongoingCandidates
                      .map((m) => DropdownMenuEntry<String>(value: m, label: m))
                      .toList(),
                  onSelected: (val) {
                    if (val != null) _addOngoingMed(val);
                  },
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _addOngoingMed(_ongoingPickerCtrl.text),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _baselineOngoingAgents
                .map(
                  (agent) => ActionChip(
                    label: Text('+ $agent', style: const TextStyle(fontSize: 11)),
                    onPressed: () => _addOngoingMed(agent),
                  ),
                )
                .toList(),
          ),
          if (_ongoingMedChips.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _ongoingMedChips
                  .map(
                    (med) => InputChip(
                      label: Text(med, style: const TextStyle(fontSize: 11)),
                      onDeleted: () {
                        setState(() => _ongoingMedChips.remove(med));
                        _runLiveDdiCheck();
                      },
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Follow-up Advice / Clinical Notes (Optional)',
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPrescriptionPane({
    required DoctorAppState state,
    required List<ClinicalProductItem> products,
    required ClinicalProductItem? selectedProduct,
    required List<Map<String, dynamic>> ddiAlerts,
    required bool hasCritical,
  }) {
    String scheduleLabel(ClinicalProductItem p) {
      if (p.isControlledSedative) return 'Schedule H1';
      return p.rxRequired ? 'Rx Schedule H' : 'OTC';
    }

    return GlassCard(
      borderColor: hasCritical
          ? PharmaLeadColors.hotCritical.withValues(alpha: 0.7)
          : PharmaLeadColors.hairlineBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            icon: Icons.receipt_long_outlined,
            title: '2. Smart E-Prescription Pad',
            subtitle: 'Search medicines below to check age safety, drug interactions, and starter packs.',
            accentColor: PharmaLeadColors.signalOrange,
          ),
          const SizedBox(height: 14),

          if (ddiAlerts.isNotEmpty || _checkingDdi) ...[
            GlassCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              borderColor: hasCritical
                  ? PharmaLeadColors.hotCritical
                  : PharmaLeadColors.warmWarning,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        hasCritical ? Icons.dangerous_outlined : Icons.warning_amber_rounded,
                        size: 18,
                        color: hasCritical
                            ? PharmaLeadColors.hotCritical
                            : PharmaLeadColors.warmWarning,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _checkingDdi
                              ? 'Checking drug interactions & organ safety...'
                              : (_ddiResult?['safety_summary']?.toString() ??
                                  'Medicine Interaction Warnings'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: hasCritical
                                ? PharmaLeadColors.hotCritical
                                : PharmaLeadColors.warmWarning,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...ddiAlerts.map((al) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '• [${al['severity']}] ${al['title']}: ${al['plain_english_advice']}',
                          style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textPrimary),
                        ),
                      )),
                ],
              ),
            ),
          ],

          if (products.isEmpty)
            const Text(
              'No medicines loaded yet. Ask your institution pharmacy admin to add approved medicines.',
              style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
            )
          else ...[
            DropdownMenu<String>(
              controller: _medPickerCtrl,
              expandedInsets: EdgeInsets.zero,
              enableFilter: true,
              enableSearch: true,
              requestFocusOnTap: true,
              initialSelection: selectedProduct?.id,
              leadingIcon: const Icon(Icons.search, size: 18),
              label: const Text('Search Hospital Medicine (Name, SKU, Composition, Schedule)'),
              dropdownMenuEntries: products
                  .map(
                    (p) => DropdownMenuEntry<String>(
                      value: p.id,
                      label: '${p.name} (${p.skuCode}) — ${p.composition}',
                      trailingIcon: StatusBadge(
                        label: scheduleLabel(p),
                        color: p.isControlledSedative
                            ? PharmaLeadColors.warmWarning
                            : (p.rxRequired
                                ? PharmaLeadColors.clinicalTealBright
                                : PharmaLeadColors.infoSky),
                      ),
                    ),
                  )
                  .toList(),
              onSelected: (v) => setState(() => _selectedProductId = v),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final doseItems = <String>[
                        ..._doseOptions,
                        if (_customCalculatedDose != null &&
                            !_doseOptions.contains(_customCalculatedDose))
                          _customCalculatedDose!,
                      ];
                      final activeDose =
                          doseItems.contains(_selectedDose) ? _selectedDose : doseItems.first;
                      return DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: activeDose,
                        decoration: const InputDecoration(labelText: 'Dose', isDense: true),
                        items: doseItems
                            .map((d) => DropdownMenuItem(value: d, child: Text(d)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setState(() => _selectedDose = v);
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedFreq,
                    decoration: const InputDecoration(labelText: 'Frequency', isDense: true),
                    items: _frequencyOptions
                        .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedFreq = v);
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GlassCard(
              padding: EdgeInsets.zero,
              borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.4),
              child: Theme(
                data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  leading: const Icon(
                    Icons.calculate_outlined,
                    size: 18,
                    color: PharmaLeadColors.infoSky,
                  ),
                  title: const Text(
                    'Dose Calculator (mg/kg & Renal eGFR)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    _selectedComorbidities.contains('Renal Impairment')
                        ? 'Renal adjustment factor active (${(_renalFactor * 100).round()}%)'
                        : 'Compute weight-based pediatric & renal-adjusted dose in 1 click',
                    style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
                  ),
                  children: [
                    Builder(
                      builder: (context) {
                        final wt = double.tryParse(_weightKgCtrl.text.trim()) ?? 60.0;
                        final mgKg = double.tryParse(_mgPerKgCtrl.text.trim()) ?? 10.0;
                        final perDoseMg = (wt * mgKg * _renalFactor);
                        final dailyMg = perDoseMg * _calcDosesPerDay;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _weightKgCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Weight (kg)',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _mgPerKgCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    onChanged: (_) => setState(() {}),
                                    decoration: const InputDecoration(
                                      labelText: 'Target mg/kg',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: DropdownButtonFormField<int>(
                                    isExpanded: true,
                                    initialValue: _calcDosesPerDay,
                                    decoration: const InputDecoration(
                                      labelText: 'Doses/Day',
                                      isDense: true,
                                    ),
                                    items: const [
                                      DropdownMenuItem(value: 1, child: Text('1x / day')),
                                      DropdownMenuItem(value: 2, child: Text('2x / day')),
                                      DropdownMenuItem(value: 3, child: Text('3x / day')),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) setState(() => _calcDosesPerDay = v);
                                    },
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<double>(
                                    isExpanded: true,
                                    initialValue: _renalFactor,
                                    decoration: const InputDecoration(
                                      labelText: 'Renal eGFR Factor',
                                      isDense: true,
                                    ),
                                    items: const [
                                      DropdownMenuItem(
                                          value: 1.0, child: Text('Normal eGFR >60 (100%)')),
                                      DropdownMenuItem(
                                          value: 0.75, child: Text('Mild CKD 45-60 (75%)')),
                                      DropdownMenuItem(
                                          value: 0.5, child: Text('Moderate CKD 30-45 (50%)')),
                                      DropdownMenuItem(
                                          value: 0.25, child: Text('Severe CKD <30 (25%)')),
                                    ],
                                    onChanged: (v) {
                                      if (v != null) setState(() => _renalFactor = v);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 10),
                                FilledButton.tonalIcon(
                                  onPressed: () {
                                    final calcLabel = '${perDoseMg.toStringAsFixed(0)} mg';
                                    setState(() {
                                      _customCalculatedDose = calcLabel;
                                      _selectedDose = calcLabel;
                                      if (_calcDosesPerDay == 1) {
                                        _selectedFreq = '1-0-0 (Once Morning)';
                                      } else if (_calcDosesPerDay == 2) {
                                        _selectedFreq = '1-0-1 (Twice Daily)';
                                      } else {
                                        _selectedFreq = '1-1-1 (Thrice Daily)';
                                      }
                                    });
                                  },
                                  icon: const Icon(Icons.bolt, size: 16),
                                  label: Text(
                                    'Use ${perDoseMg.toStringAsFixed(0)} mg (${dailyMg.toStringAsFixed(0)} mg/d)',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                SizedBox(
                  width: 150,
                  child: DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _selectedDurationDays,
                    decoration: const InputDecoration(labelText: 'Duration', isDense: true),
                    items: _durationOptions
                        .map((d) => DropdownMenuItem(value: d, child: Text('$d days')))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedDurationDays = v);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedInstructions,
                    decoration: const InputDecoration(labelText: 'Instructions', isDense: true),
                    items: _instructionOptions
                        .map((inst) => DropdownMenuItem(value: inst, child: Text(inst)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setState(() => _selectedInstructions = v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: selectedProduct == null
                      ? null
                      : () => _addMedicineToPad(selectedProduct),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add to Rx'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _durationOptions
                  .map(
                    (days) => ChoiceChip(
                      label: Text('$days days', style: const TextStyle(fontSize: 11)),
                      selected: _selectedDurationDays == days,
                      onSelected: (_) => setState(() => _selectedDurationDays = days),
                    ),
                  )
                  .toList(),
            ),
          ],

          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 10),
          Text(
            'PRESCRIPTION LINES (${_prescribedItems.length})',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: PharmaLeadColors.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          if (_prescribedItems.isEmpty)
            const Text(
              'No medicines added to this prescription yet. Select one above or click "Second Opinion" below.',
              style: TextStyle(fontSize: 12, color: PharmaLeadColors.coldMuted),
            )
          else
            ..._prescribedItems.asMap().entries.map((entry) {
              final idx = entry.key;
              final item = entry.value;
              final (safetyLabel, safetyColor) = _safetyClearanceFor(item.product);
              final remaining = _remainingQuotaForProduct(state, item.product);
              final starterEligible = item.product != null &&
                  item.product!.rxRequired &&
                  !item.product!.isControlledSedative &&
                  item.product!.safetyVerdict != 'Blocked_Unsafe' &&
                  remaining > 0;

              return GlassCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                borderColor: safetyColor.withValues(alpha: 0.45),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.skuCode != null ? '${item.name} (${item.skuCode})' : item.name,
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                          ),
                        ),
                        StatusBadge(label: safetyLabel, color: safetyColor),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Remove from Rx',
                          onPressed: () {
                            setState(() => _prescribedItems.removeAt(idx));
                            _runLiveDdiCheck();
                          },
                          icon: const Icon(Icons.delete_outline, size: 18),
                        ),
                      ],
                    ),
                    Text(
                      '${item.dose} · ${item.frequency} · ${item.durationDays} days · ${item.instructions}',
                      style: PharmaLeadTheme.numericStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: PharmaLeadColors.textSecondary,
                      ),
                    ),
                    if (item.product != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Checkbox(
                            value: item.attachStarterPack,
                            onChanged: starterEligible
                                ? (v) => setState(() => item.attachStarterPack = v ?? false)
                                : null,
                          ),
                          Expanded(
                            child: Text(
                              starterEligible
                                  ? 'Attach Free Starter Pack ($remaining of 12 left this year)'
                                  : 'Free starter pack unavailable (controlled, OTC, or 0 left)',
                              style: TextStyle(
                                fontSize: 11,
                                color: starterEligible
                                    ? PharmaLeadColors.clinicalTealBright
                                    : PharmaLeadColors.coldMuted,
                              ),
                            ),
                          ),
                          if (item.attachStarterPack && starterEligible)
                            DropdownButton<int>(
                              value: item.starterPackCount.clamp(1, remaining.clamp(1, 3)),
                              items: List.generate(remaining.clamp(1, 3), (i) => i + 1)
                                  .map((n) => DropdownMenuItem(value: n, child: Text('$n pack')))
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) setState(() => item.starterPackCount = v);
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }
}
