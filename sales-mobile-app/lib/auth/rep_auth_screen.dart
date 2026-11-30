import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/pharmalead_theme.dart';
import '../theme/pharmalead_widgets.dart';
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
  final TextEditingController _orgCodeCtrl = TextEditingController();
  String _track = 'MR_Rx';
  String _specialty = 'Cardiology';
  String _territoryHub = 'Bengaluru Central';

  static const _territoryHubs = <String, (double, double)>{
    'Bengaluru Central': (12.9716, 77.5946),
    'Bengaluru West': (12.9784, 77.5521),
    'Mumbai Metro': (19.0760, 72.8777),
    'Pune': (18.5204, 73.8567),
    'Delhi NCR': (28.6139, 77.2090),
    'Chennai': (13.0827, 80.2707),
    'Hyderabad': (17.3850, 78.4867),
    'Ahmedabad': (23.0225, 72.5714),
    'Kolkata': (22.5726, 88.3639),
    'Jaipur': (26.9124, 75.7873),
  };

  static const _specialties = <String>[
    'Cardiology',
    'Oncology',
    'Endocrinology',
    'Neurology',
    'General_Medicine',
    'Pediatrics',
    'Pulmonology',
    'OTC_Retail',
    'Hospital & Institutional',
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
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
    if (fullName.isEmpty) {
      setState(() => _errorMsg = 'Full Name is required.');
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
          specialty: _specialty,
          territory: _territoryHub,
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
    _orgCodeCtrl.clear();
    setState(() {
      _specialty = 'Cardiology';
      _territoryHub = 'Bengaluru Central';
      _errorMsg = null;
    });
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
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: GlassCard(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    icon: Icons.health_and_safety,
                    title: 'PharmaLead Sales Rep',
                    subtitle: 'Field Companion · Android & iOS · Google Sign-In',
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
                      'Authenticate with Google to access your assigned territory leads, OCR capture hub, UCPMP sample quotas, and offline sync queue.',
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
                        if (v != null) {
                          setState(() {
                            _track = v;
                            if (_track == 'Trade_OTC' && _specialty == 'Cardiology') {
                              _specialty = 'OTC_Retail';
                            }
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _specialty,
                      decoration: const InputDecoration(
                        labelText: 'Specialty',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _specialties
                          .map((s) => DropdownMenuItem(value: s, child: Text(s.replaceAll('_', ' '))))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _specialty = v);
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _territoryHub,
                      decoration: InputDecoration(
                        labelText: 'Territory Hub (Auto GPS)',
                        helperText:
                            'Coordinates: ${_territoryHubs[_territoryHub]!.$1.toStringAsFixed(4)}, ${_territoryHubs[_territoryHub]!.$2.toStringAsFixed(4)}',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: _territoryHubs.keys
                          .map((hub) => DropdownMenuItem(value: hub, child: Text(hub)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _territoryHub = v);
                      },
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
