import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'rep_auth_provider.dart';

class RepAuthScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenEndpointDialog;

  const RepAuthScreen({
    super.key,
    required this.onOpenEndpointDialog,
  });

  @override
  ConsumerState<RepAuthScreen> createState() => _RepAuthScreenState();
}

class _RepAuthScreenState extends ConsumerState<RepAuthScreen> {
  bool _submitting = false;
  String? _errorMsg;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _specialtyCtrl = TextEditingController();
  final TextEditingController _territoryCtrl = TextEditingController();
  final TextEditingController _orgCodeCtrl = TextEditingController();
  String _track = 'MR_Rx';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _specialtyCtrl.dispose();
    _territoryCtrl.dispose();
    _orgCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(repAppProvider.notifier).continueWithGoogle();
    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  Future<void> _handleCompleteOnboarding() async {
    final fullName = _nameCtrl.text.trim();
    final territory = _territoryCtrl.text.trim();
    final specialty = _specialtyCtrl.text.trim();
    if (fullName.isEmpty || territory.isEmpty) {
      setState(() => _errorMsg = 'Full Name and Assigned Territory are required.');
      return;
    }
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(repAppProvider.notifier).completeRepSignup(
          name: fullName,
          phone: _phoneCtrl.text.trim(),
          track: _track,
          specialty: specialty.isNotEmpty
              ? specialty
              : (_track == 'Trade_OTC' ? 'OTC_Retail' : 'General_Medicine'),
          territory: territory,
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
    _phoneCtrl.clear();
    _specialtyCtrl.clear();
    _territoryCtrl.clear();
    _orgCodeCtrl.clear();
    setState(() => _errorMsg = null);
    await ref.read(repAppProvider.notifier).cancelPendingSignup();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repAppProvider);
    final pendingEmail = state.pendingGoogleEmail;
    final isOnboarding = pendingEmail != null && pendingEmail.isNotEmpty;

    if (isOnboarding &&
        _nameCtrl.text.isEmpty &&
        state.pendingGoogleName != null &&
        state.pendingGoogleName!.trim().isNotEmpty) {
      _nameCtrl.text = state.pendingGoogleName!.trim();
    }

    return Scaffold(
      backgroundColor: const Color(0xFF06090F),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.health_and_safety, color: Color(0xFF14B8A6), size: 32),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PharmaLead Sales Rep',
                              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Field Companion · Android & iOS · Google Sign-In',
                              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Backend Endpoint (${state.apiBaseUrl})',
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
                    const Text(
                      'Authenticate with Google to access your assigned territory leads, OCR capture hub, UCPMP sample quotas, and offline sync queue.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8), height: 1.45),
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
                          _submitting ? 'Signing in...' : 'Continue with Google',
                        ),
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'Complete Field Sales Rep Profile',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141C2B),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF14B8A6).withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user, color: Color(0xFF14B8A6), size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              pendingEmail,
                              style: const TextStyle(fontSize: 12, color: Color(0xFF5EEAD4)),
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
                        labelText: 'Full Name',
                        hintText: 'e.g. Rohan Deshmukh',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _phoneCtrl,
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
                      initialValue: _track,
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
                        if (v != null) setState(() => _track = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _specialtyCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Specialty',
                        hintText: 'e.g. Cardiology, OTC_Retail',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _territoryCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Assigned Territory',
                        hintText: 'e.g. Bengaluru_South',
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
                        icon: const Icon(Icons.badge_outlined),
                        label: Text(
                          _submitting
                              ? 'Activating Companion...'
                              : 'Activate Field Rep Companion',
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
