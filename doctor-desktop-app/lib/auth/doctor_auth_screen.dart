import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/pharmalead_theme.dart';
import '../theme/pharmalead_widgets.dart';
import 'doctor_auth_provider.dart';

class DoctorAuthScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenEndpointDialog;

  const DoctorAuthScreen({
    super.key,
    required this.onOpenEndpointDialog,
  });

  @override
  ConsumerState<DoctorAuthScreen> createState() => _DoctorAuthScreenState();
}

class _DoctorAuthScreenState extends ConsumerState<DoctorAuthScreen> {
  bool _submitting = false;
  String? _errorMsg;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _kmcCtrl = TextEditingController();
  final TextEditingController _specialtyCtrl = TextEditingController(text: 'Cardiology');
  final TextEditingController _hospitalCtrl = TextEditingController();
  final TextEditingController _orgCodeCtrl = TextEditingController();
  String _specialty = 'Cardiology';
  String _seniority = 'Consultant';

  static const _specialties = <String>[
    'Cardiology',
    'Oncology',
    'Endocrinology',
    'Neurology',
    'General Medicine',
    'Pediatrics',
    'Pulmonology',
    'Orthopedics',
    'Internal Medicine',
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _kmcCtrl.dispose();
    _specialtyCtrl.dispose();
    _hospitalCtrl.dispose();
    _orgCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(doctorAppProvider.notifier).continueWithGoogle();
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleCompleteOnboarding() async {
    final name = _nameCtrl.text.trim();
    final kmc = _kmcCtrl.text.trim();
    final typedSpec = _specialtyCtrl.text.trim();
    final specialty = typedSpec.isNotEmpty ? typedSpec : _specialty;
    final hospital = _hospitalCtrl.text.trim();
    if (name.isEmpty || kmc.isEmpty || specialty.isEmpty || hospital.isEmpty) {
      setState(() {
        _errorMsg =
            'Doctor Name, KMC Registration No., Specialty, and Hospital Name are required.';
      });
      return;
    }
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(doctorAppProvider.notifier).completeDoctorSignup(
          doctorName: name,
          kmcRegNo: kmc,
          specialty: specialty.replaceAll(' ', '_'),
          seniority: _seniority,
          hospitalName: hospital,
          orgId: _orgCodeCtrl.text.trim(),
        );
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleSwitchAccount() async {
    _nameCtrl.clear();
    _kmcCtrl.clear();
    _specialtyCtrl.text = 'Cardiology';
    _specialty = 'Cardiology';
    _hospitalCtrl.clear();
    _orgCodeCtrl.clear();
    setState(() => _errorMsg = null);
    await ref.read(doctorAppProvider.notifier).cancelPendingSignup();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(doctorAppProvider);
    final pendingEmail = state.pendingGoogleEmail;
    final isOnboarding = pendingEmail != null && pendingEmail.isNotEmpty;

    if (isOnboarding &&
        _nameCtrl.text.isEmpty &&
        state.pendingGoogleName != null &&
        state.pendingGoogleName!.trim().isNotEmpty) {
      _nameCtrl.text = state.pendingGoogleName!.trim();
    }

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: GlassCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    icon: Icons.local_hospital,
                    title: 'PharmaLead Clinical Workstation',
                    subtitle: 'Windows Desktop · Doctor & KOL Portal · Google Sign-In',
                    trailing: IconButton(
                      tooltip: 'Backend Endpoint (${state.apiBaseUrl})',
                      onPressed: widget.onOpenEndpointDialog,
                      icon: const Icon(Icons.tune, color: PharmaLeadColors.textSecondary),
                    ),
                  ),
                  const SizedBox(height: 22),
                  if (!isOnboarding) ...[
                    const Text(
                      'Sign in with Google',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Authenticate via Google to open your Doctor Clinical Workstation (Peer Cases, Drug Composition Safety, UCPMP Sample Quotas, ADR & MSL Desk).',
                      style: TextStyle(
                        fontSize: 12,
                        color: PharmaLeadColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton.icon(
                        onPressed: _submitting ? null : _handleGoogleSignIn,
                        icon: const Icon(Icons.g_mobiledata, size: 28),
                        label: Text(
                          _submitting ? 'Authenticating...' : 'Continue with Google',
                        ),
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'Complete Doctor Clinical Profile',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    GlassCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user, color: PharmaLeadColors.clinicalTeal, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              pendingEmail,
                              style: const TextStyle(
                                fontSize: 12,
                                color: PharmaLeadColors.clinicalTealBright,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: _submitting ? null : _handleSwitchAccount,
                            child: const Text('Switch', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Doctor Name',
                        hintText: 'e.g. Dr. Kavita Mehta',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _kmcCtrl,
                      decoration: const InputDecoration(
                        labelText: 'KMC Registration No.',
                        hintText: 'e.g. KMC-88412',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownMenu<String>(
                      controller: _specialtyCtrl,
                      expandedInsets: EdgeInsets.zero,
                      enableFilter: true,
                      enableSearch: true,
                      requestFocusOnTap: true,
                      initialSelection: _specialty,
                      label: const Text('Clinical Specialty'),
                      leadingIcon: const Icon(Icons.medical_information_outlined, size: 18),
                      dropdownMenuEntries: _specialties
                          .map((s) => DropdownMenuEntry<String>(value: s, label: s))
                          .toList(),
                      onSelected: (v) {
                        if (v != null) setState(() => _specialty = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _seniority,
                      decoration: const InputDecoration(
                        labelText: 'Seniority Level',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'Senior_KOL',
                          child: Text('Senior_KOL — Senior Specialist / KOL'),
                        ),
                        DropdownMenuItem(
                          value: 'Consultant',
                          child: Text('Consultant — Consultant Physician'),
                        ),
                        DropdownMenuItem(
                          value: 'Junior_Resident',
                          child: Text('Junior_Resident — Resident / Junior Doctor'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _seniority = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _hospitalCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Hospital Name',
                        hintText: 'e.g. JNNCE Heart Centre',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _orgCodeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Institution Org ID / Code (Optional)',
                        hintText: 'e.g. PL-XXXXXX',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: FilledButton.icon(
                        onPressed: _submitting ? null : _handleCompleteOnboarding,
                        icon: const Icon(Icons.medical_services),
                        label: Text(
                          _submitting
                              ? 'Activating Workstation...'
                              : 'Activate Doctor Workstation',
                        ),
                      ),
                    ),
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
                    'Endpoint: ${state.apiBaseUrl} · Passwordless Google Auth',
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
