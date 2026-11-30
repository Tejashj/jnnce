import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/lead_model.dart';
import '../providers/app_providers.dart';
import '../services/offline_db.dart';
import '../services/ucpmp_guard.dart';
import '../widgets/clinical_peer_card.dart';

class ActionDrawerScreen extends ConsumerStatefulWidget {
  final LeadItem lead;

  const ActionDrawerScreen({super.key, required this.lead});

  @override
  ConsumerState<ActionDrawerScreen> createState() => _ActionDrawerScreenState();
}

class _ActionDrawerScreenState extends ConsumerState<ActionDrawerScreen> {
  final FlutterTts _tts = FlutterTts();
  String _selectedObjLang = 'en';
  int _ytdSamplesUsed = 0;
  int _requestedPacks = 2;
  int _patientCourses = 1;
  int _otcBoxes = 25;
  bool _includeMonsoonBundle = true;
  bool _includePosKit = true;
  String? _statusNote;

  Map<String, dynamic>? _liveCopilotBrief;
  final Map<String, String> _liveObjections = {};
  bool _usingLiveCopilot = false;

  @override
  void initState() {
    super.initState();
    _ytdSamplesUsed = widget.lead.ytdSamplesUsed;
    _loadLocalSampleCount();
    _loadLiveCopilotBriefings();
  }

  @override
  void dispose() {
    if (!kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS)) {
      _tts.stop();
    }
    super.dispose();
  }

  Future<void> _loadLocalSampleCount() async {
    final products = ref.read(fieldAppProvider).products;
    if (products.isEmpty) return;
    final cached = await OfflineDb.instance
        .getCachedSamplesUsed(widget.lead.id, products.first.id);
    if (mounted && cached > 0) {
      setState(() => _ytdSamplesUsed = widget.lead.ytdSamplesUsed + cached);
    }
  }

  Future<void> _loadLiveCopilotBriefings() async {
    final apiClient = ref.read(apiClientProvider);
    final products = ref
        .read(fieldAppProvider)
        .products
        .where((p) => p.trackType == widget.lead.trackType)
        .toList();
    final productId = products.isNotEmpty ? products.first.id : null;

    try {
      final brief = await apiClient.fetchCopilotBriefing(
        widget.lead.id,
        productId: productId,
        leadName: widget.lead.fullName,
        specialty: widget.lead.specialty,
        mode: widget.lead.isRx ? 'opd_flashcard' : 'otc_pitch',
      );

      final objEn = await apiClient.fetchCopilotBriefing(
        widget.lead.id,
        productId: productId,
        leadName: widget.lead.fullName,
        specialty: widget.lead.specialty,
        mode: 'objection',
        language: 'en',
      );
      final objKn = await apiClient.fetchCopilotBriefing(
        widget.lead.id,
        productId: productId,
        leadName: widget.lead.fullName,
        specialty: widget.lead.specialty,
        mode: 'objection',
        language: 'kn',
      );
      final objHi = await apiClient.fetchCopilotBriefing(
        widget.lead.id,
        productId: productId,
        leadName: widget.lead.fullName,
        specialty: widget.lead.specialty,
        mode: 'objection',
        language: 'hi',
      );

      if (!mounted) return;
      setState(() {
        _liveCopilotBrief = brief;
        if (objEn['response'] != null) _liveObjections['en'] = objEn['response'].toString();
        if (objKn['response'] != null) _liveObjections['kn'] = objKn['response'].toString();
        if (objHi['response'] != null) _liveObjections['hi'] = objHi['response'].toString();
        _usingLiveCopilot = true;
      });
    } catch (_) {
      // Offline fallback: retain inline monograph strings cleanly
    }
  }

  Future<void> _play15sAudioBrief(ProductItem product) async {
    final script = _liveCopilotBrief?['tts_script']?.toString() ??
        'Briefing for ${widget.lead.fullName} on ${product.name}. '
            'Approved indication: ${product.approvedIndications}. '
            'Safety precaution: ${product.contraindications}.';
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.windows)) {
      setState(() => _statusNote = '15s OPD Script Ready: $script');
      return;
    }
    try {
      await _tts.setLanguage('en-IN');
      await _tts.setSpeechRate(0.52);
      await _tts.speak(script);
      setState(() => _statusNote = 'Playing 15s OPD Audio Brief via TTS...');
    } catch (_) {
      setState(() => _statusNote = '15s OPD Script: $script');
    }
  }

  Future<void> _handleDispatchSample(ProductItem product) async {
    final validation = validateRxSampleDispatch(
      lead: widget.lead,
      product: product,
      ytdPacksUsed: _ytdSamplesUsed,
      requestedPacks: _requestedPacks,
      patientCourses: _patientCourses,
    );
    if (!validation.allowed) {
      setState(() => _statusNote = validation.blockReason);
      return;
    }

    final msg = await ref.read(fieldAppProvider.notifier).dispatchOrQueueSample(
          leadId: widget.lead.id,
          productId: product.id,
          entryType: 'Rx_Sample',
          quantityPacks: _requestedPacks,
          patientCourses: _patientCourses,
        );
    setState(() {
      _ytdSamplesUsed += _requestedPacks;
      _statusNote = msg;
    });
  }

  Future<void> _reportAdverseReaction(ProductItem? product) async {
    final controller = TextEditingController();
    final symptomText = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0D131E),
        title: const Text(
          'Urgent Pharmacovigilance (ADR) Report',
          style: TextStyle(color: Color(0xFFFB7185)),
        ),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Describe reported symptoms (e.g., severe rash, dizziness, hospitalization)...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFB7185)),
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Escalate ADR'),
          ),
        ],
      ),
    );
    if (symptomText == null || symptomText.isEmpty) return;

    final msg = await ref.read(fieldAppProvider.notifier).submitOrQueueVoiceDebrief(
          leadId: widget.lead.id,
          productId: product?.id,
          transcript: 'ADR ALERT: $symptomText',
          language: 'en',
        );
    setState(() => _statusNote = msg);
  }

  Future<void> _launchConsentGatedChannel(bool isWhatsapp) async {
    if (!widget.lead.consentVerified) {
      setState(() => _statusNote = 'Outreach Blocked: Digital consent not verified.');
      return;
    }
    final orgName = ref.read(fieldAppProvider).activeOrgName;
    final orgLabel = orgName.isNotEmpty ? orgName : 'our medical team';
    if (isWhatsapp && (widget.lead.phone == null || widget.lead.phone!.trim().isEmpty)) {
      setState(() => _statusNote = 'Cannot open WhatsApp: no phone number on lead record.');
      return;
    }
    if (!isWhatsapp && (widget.lead.email == null || widget.lead.email!.trim().isEmpty)) {
      setState(() => _statusNote = 'Cannot open Email: no email address on lead record.');
      return;
    }
    final Uri uri = isWhatsapp
        ? Uri.parse(
            'https://wa.me/91${widget.lead.phone!.trim()}?text=${Uri.encodeComponent('Hello ${widget.lead.fullName}, sharing approved clinical monograph from $orgLabel.')}')
        : Uri.parse(
            'mailto:${widget.lead.email!.trim()}?subject=${Uri.encodeComponent('Approved Product Monograph')}&body=${Uri.encodeComponent('Dear ${widget.lead.fullName}, please find attached approved prescribing information.')}');

    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      setState(() => _statusNote = 'Could not launch external app for ${uri.scheme}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final products = state.products.where((p) => p.trackType == widget.lead.trackType).toList();
    final activeProduct = products.isNotEmpty
        ? products.first
        : (state.products.isNotEmpty ? state.products.first : null);

    final otcCalc = calculateOtcTradeSlab(
      mrpInr: activeProduct?.mrpInr ?? 135.0,
      baseMarginPct: activeProduct?.retailerMarginPct ?? 24.0,
      paidBoxes: _otcBoxes,
      includeMonsoonBundle: _includeMonsoonBundle,
      includePosCounterKit: _includePosKit,
    );

    final String fallbackObjectionText = _selectedObjLang == 'kn'
        ? '${activeProduct?.name ?? 'Product'} ಅನ್ನು ಕೇವಲ ಅನುಮೋದಿತ ಸೂಚನೆಗಳಿಗಾಗಿ (${activeProduct?.approvedIndications ?? ''}) ಮಾತ್ರ ಶಿಫಾರಸು ಮಾಡಲಾಗಿದೆ.'
        : _selectedObjLang == 'hi'
            ? '${activeProduct?.name ?? 'Product'} केवल अनुमोदित संकेत (${activeProduct?.approvedIndications ?? ''}) के लिए है। सुरक्षा: ${activeProduct?.contraindications ?? ''}'
            : '${activeProduct?.name ?? 'Product'} is indicated strictly for ${activeProduct?.approvedIndications ?? 'CDSCO approved use'}. Precaution: ${activeProduct?.contraindications ?? 'Review full PI'}.';

    final String objectionText = _liveObjections[_selectedObjLang] ?? fallbackObjectionText;
    final List<String> liveBullets = (_liveCopilotBrief?['bullets'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.lead.fullName),
        backgroundColor: const Color(0xFF0D131E),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_statusNote != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF141C2B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFF59E0B)),
              ),
              child: Text(
                _statusNote!,
                style: const TextStyle(color: Color(0xFFFDE68A), fontSize: 13),
              ),
            ),

          // Header Summary Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0D131E),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF1F2A3C)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${widget.lead.organizationName} · ${widget.lead.organizationType}',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  '${widget.lead.trackType} · ${widget.lead.specialty.replaceAll('_', ' ')} · ML Score ${widget.lead.mlScore.toStringAsFixed(1)}',
                  style: const TextStyle(color: Color(0xFF14B8A6), fontSize: 13),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          if (widget.lead.isRx && activeProduct != null) ...[
            // Rx: 60-Second OPD Waiting Room Flashcard + 15s Audio Brief
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF14B8A6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _usingLiveCopilot
                              ? '60-SEC OPD FLASHCARD · LIVE RAG'
                              : '60-SEC OPD WAITING ROOM FLASHCARD',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF14B8A6),
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _play15sAudioBrief(activeProduct),
                        icon: const Icon(Icons.volume_up_outlined, size: 18),
                        label: const Text('Play 15s Audio Brief'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (liveBullets.isNotEmpty)
                    ...liveBullets.map(
                      (b) => Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text('• $b'),
                      ),
                    )
                  else ...[
                    Text('• Approved Indication: ${activeProduct.approvedIndications}'),
                    const SizedBox(height: 4),
                    Text('• Contraindications: ${activeProduct.contraindications}'),
                    const SizedBox(height: 4),
                    const Text('• UCPMP 2024: Max 12 packs/yr & <=3 patient courses with sign-off.'),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Multilingual Objection Handling Cards
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _usingLiveCopilot
                        ? 'OBJECTION-HANDLING COPILOT (LIVE EN / KN / HI)'
                        : 'OBJECTION-HANDLING COPILOT (EN / KN / HI)',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'en', label: Text('English')),
                      ButtonSegment(value: 'kn', label: Text('Kannada')),
                      ButtonSegment(value: 'hi', label: Text('Hindi')),
                    ],
                    selected: {_selectedObjLang},
                    onSelectionChanged: (s) => setState(() => _selectedObjLang = s.first),
                  ),
                  const SizedBox(height: 10),
                  Text(objectionText, style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Senior KOL -> Junior Peculiar-Case Treatment Recommendations
            ClinicalPeerCard(
              initialHospital: widget.lead.organizationName,
              initialSpecialty: widget.lead.specialty,
            ),

            const SizedBox(height: 14),

            // UCPMP Sample Dispatch Logger (X / 12 Packs Used This Year)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF1F2A3C)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'UCPMP SAMPLE DISPATCH LOGGER',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                      Text(
                        '$_ytdSamplesUsed / 12 Packs Used This Year',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFF59E0B),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (_ytdSamplesUsed / 12.0).clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: const Color(0xFF141C2B),
                    color: _ytdSamplesUsed >= 12
                        ? const Color(0xFFFB7185)
                        : const Color(0xFF14B8A6),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text('Packs: $_requestedPacks (Courses: $_patientCourses)'),
                      ),
                      IconButton(
                        onPressed: _requestedPacks > 1
                            ? () => setState(() => _requestedPacks -= 1)
                            : null,
                        icon: const Icon(Icons.remove_circle_outline),
                      ),
                      IconButton(
                        onPressed: () => setState(() => _requestedPacks += 1),
                        icon: const Icon(Icons.add_circle_outline),
                      ),
                    ],
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => _handleDispatchSample(activeProduct),
                      child: const Text('Log Compliant Sample Dispatch'),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            // OTC: Interactive Retailer Trade Margin & Volume Slab Calculator
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF0D131E),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF14B8A6)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _usingLiveCopilot
                        ? 'RETAILER TRADE MARGIN & SLAB CALCULATOR · LIVE'
                        : 'RETAILER TRADE MARGIN & VOLUME SLAB CALCULATOR',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF14B8A6),
                    ),
                  ),
                  if (_liveCopilotBrief?['pitch_summary'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _liveCopilotBrief!['pitch_summary'].toString(),
                      style: const TextStyle(fontSize: 12, color: Color(0xFFCBD5E1)),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text('Order Quantity: $_otcBoxes Boxes (+${otcCalc.bonusBoxes} Bonus Boxes)'),
                  Slider(
                    value: _otcBoxes.toDouble(),
                    min: 5,
                    max: 100,
                    divisions: 19,
                    onChanged: (v) => setState(() => _otcBoxes = v.round()),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Seasonal Monsoon/Winter Restock Bundle'),
                    value: _includeMonsoonBundle,
                    onChanged: (v) => setState(() => _includeMonsoonBundle = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('POS Counter Display Kit'),
                    value: _includePosKit,
                    onChanged: (v) => setState(() => _includePosKit = v),
                  ),
                  const Divider(),
                  Text(
                    'Net Invoice: INR ${otcCalc.netInvoiceInr} | Effective Margin: ${otcCalc.effectiveMarginPct}%',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF2DD4BF),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF2B121B),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFB7185)),
              ),
              child: Text(
                'UCPMP 2024 Statutory Notice: Rx physician sample dispatches are hard-blocked for ${widget.lead.organizationType} non-prescriber accounts.',
                style: const TextStyle(color: Color(0xFFFECDD3), fontSize: 12),
              ),
            ),
          ],

          const SizedBox(height: 18),

          // Safety & Outreach Footer
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => _reportAdverseReaction(activeProduct),
              icon: const Icon(Icons.warning_amber_rounded),
              label: const Text('Report Adverse Drug Reaction (ADR)'),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _launchConsentGatedChannel(true),
                  icon: const Icon(Icons.chat_outlined),
                  label: Text(
                    widget.lead.consentVerified ? 'WhatsApp' : 'Consent Locked',
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _launchConsentGatedChannel(false),
                  icon: const Icon(Icons.email_outlined),
                  label: Text(
                    widget.lead.consentVerified ? 'Email' : 'Consent Locked',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
