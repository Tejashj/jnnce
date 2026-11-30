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
  bool _isSignup = false;
  bool _submitting = false;
  String? _errorMsg;

  final TextEditingController _orgNameCtrl = TextEditingController();
  final TextEditingController _licenseCtrl = TextEditingController(text: 'DL-KA-2026-4410');
  final TextEditingController _emailCtrl = TextEditingController(text: 'admin@apexpharma.in');
  final TextEditingController _orgCodeCtrl = TextEditingController(text: 'PL-APEX01');
  final TextEditingController _passwordCtrl = TextEditingController(text: 'Pharma@2026');

  @override
  void dispose() {
    _orgNameCtrl.dispose();
    _licenseCtrl.dispose();
    _emailCtrl.dispose();
    _orgCodeCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _errorMsg = null;
    });

    final notifier = ref.read(fieldAppProvider.notifier);
    String? err;
    if (_isSignup) {
      if (_orgNameCtrl.text.trim().isEmpty || _emailCtrl.text.trim().isEmpty) {
        err = 'Organization name and admin email are required.';
      } else {
        err = await notifier.signupOrganization(
          name: _orgNameCtrl.text.trim(),
          licenseNo: _licenseCtrl.text.trim(),
          adminEmail: _emailCtrl.text.trim(),
          password: _passwordCtrl.text.trim(),
        );
      }
    } else {
      err = await notifier.loginOrganization(
        adminEmail: _emailCtrl.text.trim(),
        orgCode: _orgCodeCtrl.text.trim(),
        password: _passwordCtrl.text.trim(),
      );
    }

    if (mounted) {
      setState(() {
        _submitting = false;
        _errorMsg = err;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);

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
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PharmaLead AI SaaS',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'Multi-Tenant Rx/OTC Safety & Field Intelligence',
                              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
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
                  const SizedBox(height: 18),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('Org Sign In')),
                      ButtonSegment(value: true, label: Text('Register Pharma Org')),
                    ],
                    selected: {_isSignup},
                    onSelectionChanged: (sel) => setState(() {
                      _isSignup = sel.first;
                      _errorMsg = null;
                      if (_isSignup) {
                        _orgNameCtrl.text = 'Biocon Clinical Labs';
                        _emailCtrl.text = 'ops@biocon-demo.in';
                      } else {
                        _emailCtrl.text = 'admin@apexpharma.in';
                        _orgCodeCtrl.text = 'PL-APEX01';
                      }
                    }),
                  ),
                  const SizedBox(height: 16),
                  if (_isSignup) ...[
                    TextField(
                      controller: _orgNameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Pharmaceutical Organization Name',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _licenseCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Drug / CDSCO License Number',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Admin Email',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (!_isSignup) ...[
                    TextField(
                      controller: _orgCodeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Organization Code (e.g. PL-APEX01)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: _passwordCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Password (Firebase Auth / Local Session)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (_errorMsg != null) ...[
                    const SizedBox(height: 12),
                    Container(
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
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon: Icon(_isSignup ? Icons.business_center : Icons.login),
                      label: Text(
                        _submitting
                            ? 'Authenticating...'
                            : (_isSignup
                                ? 'Create Organization Workspace'
                                : 'Sign In to Workspace'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _submitting
                          ? null
                          : () => ref.read(fieldAppProvider.notifier).enterDefaultDemoOrg(),
                      icon: const Icon(Icons.bolt, color: Color(0xFFF59E0B)),
                      label: const Text('Instant Demo: Apex Pharma India (org_default_pharma)'),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Endpoint: ${state.apiBaseUrl} · Firebase Auth auto-activates when configured, with automatic REST/SQLite tenant isolation fallback.',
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
