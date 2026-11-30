import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';

class AuthScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenEndpointDialog;

  const AuthScreen({
    super.key,
    required this.onOpenEndpointDialog,
  });

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _submitting = false;
  String? _errorMsg;

  final TextEditingController _orgNameCtrl = TextEditingController();
  final TextEditingController _licenseCtrl = TextEditingController();

  final TextEditingController _docNameCtrl = TextEditingController();
  final TextEditingController _kmcCtrl = TextEditingController();
  final TextEditingController _specialtyCtrl = TextEditingController();
  final TextEditingController _hospitalCtrl = TextEditingController();
  final TextEditingController _docOrgCodeCtrl = TextEditingController();
  String _docSeniority = 'Consultant';

  final TextEditingController _repNameCtrl = TextEditingController();
  final TextEditingController _repPhoneCtrl = TextEditingController();
  final TextEditingController _repSpecialtyCtrl = TextEditingController();
  final TextEditingController _repTerritoryCtrl = TextEditingController();
  final TextEditingController _repOrgCodeCtrl = TextEditingController();
  String _repTrack = 'MR_Rx';

  bool get _isDoctorDesktop => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
  bool get _isMobileRep => !kIsWeb && !_isDoctorDesktop;

  @override
  void dispose() {
    _orgNameCtrl.dispose();
    _licenseCtrl.dispose();
    _docNameCtrl.dispose();
    _kmcCtrl.dispose();
    _specialtyCtrl.dispose();
    _hospitalCtrl.dispose();
    _docOrgCodeCtrl.dispose();
    _repNameCtrl.dispose();
    _repPhoneCtrl.dispose();
    _repSpecialtyCtrl.dispose();
    _repTerritoryCtrl.dispose();
    _repOrgCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(fieldAppProvider.notifier).continueWithGoogle(
          asDoctor: _isDoctorDesktop,
          asRep: _isMobileRep,
        );
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleCompleteOrgOnboarding() async {
    final orgName = _orgNameCtrl.text.trim();
    final licenseNo = _licenseCtrl.text.trim();
    if (orgName.isEmpty || licenseNo.isEmpty) {
      setState(() {
        _errorMsg = 'Organization name and Drug License number are required.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(fieldAppProvider.notifier).completeGoogleOrgSignup(
          name: orgName,
          licenseNo: licenseNo,
        );
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleCompleteDoctorOnboarding() async {
    final docName = _docNameCtrl.text.trim();
    final kmcNo = _kmcCtrl.text.trim();
    final specialty = _specialtyCtrl.text.trim();
    final hospital = _hospitalCtrl.text.trim();
    if (docName.isEmpty || kmcNo.isEmpty || specialty.isEmpty || hospital.isEmpty) {
      setState(() {
        _errorMsg =
            'Doctor Name, KMC Registration No., Specialty, and Hospital/Clinic Name are required.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(fieldAppProvider.notifier).completeGoogleDoctorSignup(
          doctorName: docName,
          kmcRegNo: kmcNo,
          specialty: specialty,
          seniority: _docSeniority,
          hospitalName: hospital,
          orgId: _docOrgCodeCtrl.text.trim(),
        );
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleCompleteRepOnboarding() async {
    final fullName = _repNameCtrl.text.trim();
    final specialty = _repSpecialtyCtrl.text.trim();
    final territory = _repTerritoryCtrl.text.trim();
    if (fullName.isEmpty || territory.isEmpty) {
      setState(() {
        _errorMsg = 'Full Name and Territory Zone are required for Field Rep onboarding.';
      });
      return;
    }

    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(fieldAppProvider.notifier).completeGoogleRepSignup(
          name: fullName,
          phone: _repPhoneCtrl.text.trim(),
          track: _repTrack,
          specialty: specialty.isNotEmpty
              ? specialty
              : (_repTrack == 'Trade_OTC' ? 'OTC_Retail' : 'General_Medicine'),
          territory: territory,
          orgId: _repOrgCodeCtrl.text.trim(),
        );
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleSwitchAccount() async {
    _orgNameCtrl.clear();
    _licenseCtrl.clear();
    _docNameCtrl.clear();
    _kmcCtrl.clear();
    _specialtyCtrl.clear();
    _hospitalCtrl.clear();
    _docOrgCodeCtrl.clear();
    _repNameCtrl.clear();
    _repPhoneCtrl.clear();
    _repSpecialtyCtrl.clear();
    _repTerritoryCtrl.clear();
    _repOrgCodeCtrl.clear();
    setState(() => _errorMsg = null);
    await ref.read(fieldAppProvider.notifier).cancelPendingGoogleSignup();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final pendingEmail = state.pendingGoogleEmail;
    final isOnboarding = pendingEmail != null && pendingEmail.isNotEmpty;
    final showDoctorForm = state.isDoctorMode || (_isDoctorDesktop && !state.isRepMode);
    final showRepForm = state.isRepMode || (_isMobileRep && !state.isDoctorMode);

    if (isOnboarding &&
        showDoctorForm &&
        _docNameCtrl.text.isEmpty &&
        state.pendingGoogleName != null &&
        state.pendingGoogleName!.trim().isNotEmpty) {
      _docNameCtrl.text = state.pendingGoogleName!.trim();
    }
    if (isOnboarding &&
        showRepForm &&
        _repNameCtrl.text.isEmpty &&
        state.pendingGoogleName != null &&
        state.pendingGoogleName!.trim().isNotEmpty) {
      _repNameCtrl.text = state.pendingGoogleName!.trim();
    }

    final platformSubtitle = _isDoctorDesktop
        ? 'Windows Doctor Clinical Workstation · Google Sign-In'
        : (kIsWeb
            ? 'Web Institution Command Center · Google Sign-In'
            : 'Field Sales Rep Companion · Google Sign-In');

    final introText = _isDoctorDesktop
        ? 'Sign in with your Google account to enter your Hospital Clinical Workstation (Peer Cases, Drug Safety, UCPMP Quotas & ADR/MSL Desk).'
        : (kIsWeb
            ? 'Authenticate with your Google account to enter your Institution Command Center or register a new pharma organization.'
            : 'Sign in with Google to open your Field Sales Rep Companion (Territory, Capture Hub, and UCPMP Quotas).');

    return Scaffold(
      backgroundColor: const Color(0xFF06090F),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF1F2A3C)),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF14B8A6).withValues(alpha: 0.10),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.health_and_safety, color: Color(0xFF14B8A6), size: 32),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'PharmaLead AI SaaS',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              platformSubtitle,
                              style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Configure FastAPI URL (${state.apiBaseUrl})',
                        onPressed: widget.onOpenEndpointDialog,
                        icon: const Icon(Icons.tune, color: Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (!isOnboarding) ...[
                    const Text(
                      'Sign in with Google',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      introText,
                      style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8), height: 1.45),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF14B8A6),
                          foregroundColor: const Color(0xFF041014),
                          textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                        ),
                        onPressed: _submitting ? null : _handleGoogleSignIn,
                        icon: const Icon(Icons.g_mobiledata, size: 28),
                        label: Text(
                          _submitting
                              ? 'Signing in with Google...'
                              : 'Continue with Google',
                        ),
                      ),
                    ),
                  ] else ...[
                    Text(
                      showDoctorForm
                          ? 'Complete Doctor Clinical Profile'
                          : (showRepForm
                              ? 'Complete Field Sales Rep Profile'
                              : 'Complete Institution Profile'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141C2B),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF14B8A6).withValues(alpha: 0.45)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user, color: Color(0xFF14B8A6), size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (state.pendingGoogleName != null &&
                                    state.pendingGoogleName!.trim().isNotEmpty)
                                  Text(
                                    state.pendingGoogleName!,
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                                  ),
                                Text(
                                  pendingEmail,
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF5EEAD4)),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: _submitting ? null : _handleSwitchAccount,
                            child: const Text('Switch', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (showDoctorForm) ...[
                      TextField(
                        controller: _docNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Doctor Full Name',
                          hintText: 'e.g. Dr. Kavita Mehta',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _kmcCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Medical Council / KMC Registration No.',
                          hintText: 'e.g. KMC-88412',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _specialtyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Clinical Specialty',
                          hintText: 'e.g. Cardiology, Pediatrics, Internal Medicine',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _docSeniority,
                        decoration: const InputDecoration(
                          labelText: 'Clinical Seniority',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'Senior_KOL', child: Text('Senior_KOL (Mentor)')),
                          DropdownMenuItem(value: 'Consultant', child: Text('Consultant')),
                          DropdownMenuItem(
                            value: 'Junior_Resident',
                            child: Text('Junior_Resident (Guidance)'),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _docSeniority = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _hospitalCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Hospital / Institution Name',
                          hintText: 'e.g. JNNCE Medical Centre',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _docOrgCodeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Institutional Org ID / Code (Optional)',
                          hintText: 'e.g. PL-XXXXXX (links shared hospital formulary)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton.icon(
                          onPressed: _submitting ? null : _handleCompleteDoctorOnboarding,
                          icon: const Icon(Icons.medical_services),
                          label: Text(
                            _submitting
                                ? 'Activating Workstation...'
                                : 'Activate Doctor Workstation',
                          ),
                        ),
                      ),
                    ] else if (showRepForm) ...[
                      TextField(
                        controller: _repNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          hintText: 'e.g. Rohan Deshmukh',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _repPhoneCtrl,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Phone Number',
                          hintText: 'e.g. +91 98450 11223',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _repTrack,
                        decoration: const InputDecoration(
                          labelText: 'Field Track',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'MR_Rx', child: Text('MR_Rx (Clinical Prescriber)')),
                          DropdownMenuItem(value: 'Trade_OTC', child: Text('Trade_OTC (Retail Trade)')),
                        ],
                        onChanged: (v) {
                          if (v != null) setState(() => _repTrack = v);
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _repSpecialtyCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Specialty Focus',
                          hintText: 'e.g. Cardiology, Pediatrics, OTC_Retail',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _repTerritoryCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Assigned Territory',
                          hintText: 'e.g. Bengaluru_South, Shivamogga',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _repOrgCodeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Institution Org ID / Code (Optional)',
                          hintText: 'e.g. PL-XXXXXX (joins company workspace)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton.icon(
                          onPressed: _submitting ? null : _handleCompleteRepOnboarding,
                          icon: const Icon(Icons.badge_outlined),
                          label: Text(
                            _submitting
                                ? 'Activating Companion...'
                                : 'Activate Field Rep Companion',
                          ),
                        ),
                      ),
                    ] else ...[
                      TextField(
                        controller: _orgNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Organization Name',
                          hintText: 'e.g. MedCore Lifesciences Pvt Ltd',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _licenseCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Drug License Number',
                          hintText: 'e.g. DL-KA-2026-0001',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: FilledButton.icon(
                          onPressed: _submitting ? null : _handleCompleteOrgOnboarding,
                          icon: const Icon(Icons.business_center),
                          label: Text(
                            _submitting
                                ? 'Creating Workspace...'
                                : 'Create Organization Workspace',
                          ),
                        ),
                      ),
                    ],
                  ],
                  if (_errorMsg != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2B121B),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFB7185)),
                      ),
                      child: Text(
                        _errorMsg!,
                        style: const TextStyle(color: Color(0xFFFECDD3), fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    'Endpoint: ${state.apiBaseUrl} · Passwordless Google / Firebase Auth',
                    style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
