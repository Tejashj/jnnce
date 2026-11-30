import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/pharmalead_theme.dart';
import '../theme/pharmalead_widgets.dart';
import 'institution_auth_provider.dart';

class InstitutionAuthScreen extends ConsumerStatefulWidget {
  final VoidCallback onOpenEndpointDialog;

  const InstitutionAuthScreen({
    super.key,
    required this.onOpenEndpointDialog,
  });

  @override
  ConsumerState<InstitutionAuthScreen> createState() => _InstitutionAuthScreenState();
}

class _InstitutionAuthScreenState extends ConsumerState<InstitutionAuthScreen> {
  bool _submitting = false;
  String? _errorMsg;

  final TextEditingController _orgNameCtrl = TextEditingController();
  final TextEditingController _licenseCtrl = TextEditingController();

  @override
  void dispose() {
    _orgNameCtrl.dispose();
    _licenseCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });
    final err = await ref.read(institutionAppProvider.notifier).continueWithGoogle();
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
    final err = await ref.read(institutionAppProvider.notifier).completeGoogleOrgSignup(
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

  Future<void> _handleSwitchAccount() async {
    _orgNameCtrl.clear();
    _licenseCtrl.clear();
    setState(() => _errorMsg = null);
    await ref.read(institutionAppProvider.notifier).cancelPendingGoogleSignup();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(institutionAppProvider);
    final pendingEmail = state.pendingGoogleEmail;
    final isOnboarding = pendingEmail != null && pendingEmail.isNotEmpty;

    return Scaffold(
      backgroundColor: PharmaLeadColors.scaffold,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: GlassCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.4),
                          ),
                        ),
                        child: const Icon(
                          Icons.health_and_safety,
                          color: PharmaLeadColors.clinicalTealBright,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PharmaLead Institution Command Center',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Web Enterprise Portal · Google Sign-In',
                              style: TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Backend Endpoint (${state.apiBaseUrl})',
                        onPressed: widget.onOpenEndpointDialog,
                        icon: const Icon(Icons.tune, color: PharmaLeadColors.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (!isOnboarding) ...[
                    const SectionHeader(
                      icon: Icons.verified_user_outlined,
                      title: 'Sign in with Google',
                      accentColor: PharmaLeadColors.clinicalTealBright,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Authenticate with Google to access your Institution Command Center or provision a new pharma organization.',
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
                        style: FilledButton.styleFrom(
                          backgroundColor: PharmaLeadColors.clinicalTeal,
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
                    const SectionHeader(
                      icon: Icons.apartment_outlined,
                      title: 'Complete Institution Profile',
                      accentColor: PharmaLeadColors.clinicalTealBright,
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: PharmaLeadColors.inputFill,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.verified_user,
                            color: PharmaLeadColors.clinicalTealBright,
                            size: 18,
                          ),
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
                    const SizedBox(height: 16),
                    TextField(
                      controller: _orgNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Organization Name',
                        hintText: 'e.g. MedCore Lifesciences Pvt Ltd',
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _licenseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Drug License Number',
                        hintText: 'e.g. DL-KA-2026-0001',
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
                  if (_errorMsg != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: PharmaLeadColors.hotCritical.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: PharmaLeadColors.hotCritical),
                      ),
                      child: Text(
                        _errorMsg!,
                        style: const TextStyle(
                          color: PharmaLeadColors.hotCritical,
                          fontSize: 12,
                        ),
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
