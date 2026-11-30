import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../auth/rep_auth_provider.dart';
import '../../models/lead_model.dart';
import '../../services/offline_db.dart';
import '../../services/ucpmp_guard.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class ActionDrawerScreen extends ConsumerStatefulWidget {
  final LeadItem lead;

  const ActionDrawerScreen({super.key, required this.lead});

  @override
  ConsumerState<ActionDrawerScreen> createState() => _ActionDrawerScreenState();
}

class _ActionDrawerScreenState extends ConsumerState<ActionDrawerScreen> {
  final FlutterTts _tts = FlutterTts();
  String _selectedObjLang = 'en';
  String _selectedObjTopic = 'Efficacy vs Standard of Care';
  String? _selectedRxProductId;
  int _ytdSamplesUsed = 0;
  int _requestedPacks = 2;
  final int _patientCourses = 1;
  int _otcBoxes = 25;
  bool _includeMonsoonBundle = true;
  bool _includePosKit = true;
  String? _statusNote;

  Map<String, dynamic>? _liveCopilotBrief;
  final Map<String, String> _liveObjections = {};
  bool _usingLiveCopilot = false;

  static const _objectionTopics = <String>[
    'Price / Margin',
    'Efficacy vs Standard of Care',
    'Side-Effect Profile',
    'Elderly / Renal Safety',
  ];

  static const _samplePackOptions = <int>[1, 2, 4, 6, 12];
  static const _followUpOffsets = <String>['Tomorrow', 'In 3 Days', 'Next Week'];

  @override
  void initState() {
    super.initState();
    _ytdSamplesUsed = widget.lead.ytdSamplesUsed;
    _loadLocalSampleCount();
    _loadLiveCopilotBriefings();
  }

  @override
  void dispose() {
    try {
      _tts.stop();
    } catch (_) {}
    super.dispose();
  }

  Future<void> _loadLocalSampleCount() async {
    final products = ref.read(repAppProvider).products;
    if (products.isEmpty) return;
    try {
      final cached = await MobileOfflineDb.instance
          .getCachedSamplesUsed(widget.lead.id, products.first.id);
      if (mounted && cached > 0) {
        setState(() => _ytdSamplesUsed = widget.lead.ytdSamplesUsed + cached);
      }
    } catch (_) {}
  }

  Future<void> _loadLiveCopilotBriefings({String? productIdOverride}) async {
    final apiClient = ref.read(apiClientProvider);
    final products = ref
        .read(repAppProvider)
        .products
        .where((p) => p.trackType == widget.lead.trackType)
        .toList();
    final productId = productIdOverride ??
        _selectedRxProductId ??
        (products.isNotEmpty ? products.first.id : null);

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
        objection: _selectedObjTopic,
        language: 'en',
      );
      final objKn = await apiClient.fetchCopilotBriefing(
        widget.lead.id,
        productId: productId,
        leadName: widget.lead.fullName,
        specialty: widget.lead.specialty,
        mode: 'objection',
        objection: _selectedObjTopic,
        language: 'kn',
      );
      final objHi = await apiClient.fetchCopilotBriefing(
        widget.lead.id,
        productId: productId,
        leadName: widget.lead.fullName,
        specialty: widget.lead.specialty,
        mode: 'objection',
        objection: _selectedObjTopic,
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
    } catch (_) {}
  }

  Future<void> _logQuickFollowUp(String timeframe, ProductItem? product) async {
    final msg = await ref.read(repAppProvider.notifier).submitOrQueueVoiceDebrief(
          leadId: widget.lead.id,
          productId: product?.id,
          transcript: 'Scheduled follow-up call $timeframe ($_selectedObjTopic).',
          language: _selectedObjLang,
        );
    if (mounted) {
      setState(() => _statusNote = 'Follow-up ($timeframe): $msg');
    }
  }

  bool _hasSixAgentIntelligence(Map<String, dynamic> enrichment) {
    return enrichment['next_action'] is Map ||
        enrichment['opportunity_prediction'] is Map ||
        enrichment['potential'] is Map;
  }

  Widget _buildSixAgentBriefingCard(Map<String, dynamic> enrichment) {
    final nextAction = Map<String, dynamic>.from((enrichment['next_action'] as Map?) ?? {});
    final oppPred =
        Map<String, dynamic>.from((enrichment['opportunity_prediction'] as Map?) ?? {});
    final potential = Map<String, dynamic>.from((enrichment['potential'] as Map?) ?? {});

    String clean(dynamic v, [String fallback = 'Not disclosed']) {
      final s = v?.toString().trim() ?? '';
      return s.isEmpty || s.toLowerCase() == 'null' ? fallback : s;
    }

    final actionType = clean(nextAction['action_type'], 'Follow Up');
    final timing = clean(nextAction['recommended_timing'], 'Within 24h');
    final goal = clean(nextAction['action_goal'], 'Confirm account requirements');
    final talkingPoint = clean(nextAction['talking_point'], '');
    final lossRisk = clean(oppPred['loss_risk'], 'Low');
    final salesFocus = clean(
      oppPred['recommended_sales_focus'],
      clean(potential['recommended_approach'], ''),
    );

    return GlassCard(
      borderColor: PharmaLeadColors.signalOrange.withValues(alpha: 0.55),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionHeader(
            icon: Icons.auto_awesome_outlined,
            title: '6-Agent Field Briefing',
            subtitle: 'Timing: $timing',
            accentColor: PharmaLeadColors.signalOrange,
            trailing: StatusBadge(label: actionType, color: PharmaLeadColors.signalOrange),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusBadge(
                label: 'Loss Risk: $lossRisk',
                color: lossRisk.toLowerCase() == 'high'
                    ? PharmaLeadColors.hotCritical
                    : (lossRisk.toLowerCase() == 'medium'
                        ? PharmaLeadColors.warmWarning
                        : PharmaLeadColors.compliantGreen),
              ),
              if (potential['overall_score'] != null)
                StatusBadge(
                  label: 'Potential ${potential['overall_score']}/100',
                  color: PharmaLeadColors.clinicalTealBright,
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Action Goal: $goal',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          if (talkingPoint.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Talking Point: "$talkingPoint"',
              style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textPrimary),
            ),
          ],
          if (salesFocus.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Sales Focus: $salesFocus',
              style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _play15sAudioBrief(ProductItem product) async {
    final script = _liveCopilotBrief?['tts_script']?.toString() ??
        'Briefing for ${widget.lead.fullName} on ${product.name}. '
            'Approved indication: ${product.approvedIndications}. '
            'Safety precaution: ${product.contraindications}.';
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

    final msg = await ref.read(repAppProvider.notifier).dispatchOrQueueSample(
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
            hintText: 'Describe reported symptoms (e.g., severe rash, dizziness)...',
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

    final msg = await ref.read(repAppProvider.notifier).submitOrQueueVoiceDebrief(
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
    final orgName = ref.read(repAppProvider).activeOrgName;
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
    final state = ref.watch(repAppProvider);
    final products = state.products.where((p) => p.trackType == widget.lead.trackType).toList();
    final activeProduct = (_selectedRxProductId != null &&
            products.any((p) => p.id == _selectedRxProductId))
        ? products.firstWhere((p) => p.id == _selectedRxProductId)
        : (products.isNotEmpty
            ? products.first
            : (state.products.isNotEmpty ? state.products.first : null));
    final remainingLimit = (12 - _ytdSamplesUsed).clamp(0, 12);

    final otcCalc = calculateOtcTradeSlab(
      mrpInr: activeProduct?.mrpInr ?? 135.0,
      baseMarginPct: activeProduct?.retailerMarginPct ?? 24.0,
      paidBoxes: _otcBoxes,
      includeMonsoonBundle: _includeMonsoonBundle,
      includePosCounterKit: _includePosKit,
    );

    final fallbackObjectionText = _selectedObjLang == 'kn'
        ? '${activeProduct?.name ?? 'Product'} ಅನ್ನು ಕೇವಲ ಅನುಮೋದಿತ ಸೂಚನೆಗಳಿಗಾಗಿ (${activeProduct?.approvedIndications ?? ''}) ಮಾತ್ರ ಶಿಫಾರಸು ಮಾಡಲಾಗಿದೆ.'
        : _selectedObjLang == 'hi'
            ? '${activeProduct?.name ?? 'Product'} केवल अनुमोदित संकेत (${activeProduct?.approvedIndications ?? ''}) के लिए है। सुरक्षा: ${activeProduct?.contraindications ?? ''}'
            : '${activeProduct?.name ?? 'Product'} is indicated strictly for ${activeProduct?.approvedIndications ?? 'CDSCO approved use'}. Precaution: ${activeProduct?.contraindications ?? 'Review full PI'}.';

    final objectionText = _liveObjections[_selectedObjLang] ?? fallbackObjectionText;
    final liveBullets = (_liveCopilotBrief?['bullets'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        [];

    return Scaffold(
      appBar: AppBar(title: Text(widget.lead.fullName)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_statusNote != null)
            GlassCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              borderColor: PharmaLeadColors.signalOrange.withValues(alpha: 0.65),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _statusNote!,
                    style: const TextStyle(color: PharmaLeadColors.warmWarning, fontSize: 13),
                  ),
                  if (_statusNote!.contains('Intents:')) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _statusNote!
                          .split('Intents:')
                          .last
                          .split(',')
                          .map((s) => s.trim())
                          .where((s) => s.isNotEmpty)
                          .map((tag) => StatusBadge(label: tag))
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
          GlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${widget.lead.organizationName} · ${widget.lead.organizationType}',
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ),
                    StatusBadge(label: widget.lead.trackType),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  widget.lead.xgboostScore != null && widget.lead.neuralNetScore != null
                      ? '${widget.lead.specialty.replaceAll('_', ' ')} · Stacked ${widget.lead.mlScore.toStringAsFixed(1)} (XGB ${widget.lead.xgboostScore!.toStringAsFixed(0)} + PyTorch ${widget.lead.neuralNetScore!.toStringAsFixed(0)})'
                      : '${widget.lead.specialty.replaceAll('_', ' ')} · XGB+PyTorch Stacked ${widget.lead.mlScore.toStringAsFixed(1)}',
                  style: PharmaLeadTheme.numericStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: PharmaLeadColors.clinicalTealBright,
                  ),
                ),
              ],
            ),
          ),
          if (_hasSixAgentIntelligence(widget.lead.enrichmentJson)) ...[
            const SizedBox(height: 14),
            _buildSixAgentBriefingCard(widget.lead.enrichmentJson),
          ],
          const SizedBox(height: 16),
          if (widget.lead.isRx && activeProduct != null) ...[
            GlassCard(
              borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.55),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeader(
                    icon: Icons.bolt,
                    title: _usingLiveCopilot
                        ? '60s OPD Flashcard · Live RAG'
                        : '60s OPD Waiting Room Flashcard',
                    trailing: FilledButton.icon(
                      onPressed: () => _play15sAudioBrief(activeProduct),
                      icon: const Icon(Icons.volume_up_outlined, size: 18),
                      label: const Text('Play 15s Audio'),
                    ),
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
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final talkingPoint =
                          (widget.lead.enrichmentJson['next_action'] as Map?)?['talking_point']
                              ?.toString();
                      final bulletsText = liveBullets.isNotEmpty
                          ? liveBullets.map((b) => '• $b').join('\n')
                          : '• Approved Indication: ${activeProduct.approvedIndications}\n'
                              '• Contraindications: ${activeProduct.contraindications}\n'
                              '• UCPMP 2024: Max 12 packs/yr & <=3 patient courses.';
                      final summary = [
                        'UCPMP-Compliant Monograph Summary — ${activeProduct.name} (${activeProduct.skuCode})',
                        'Prepared for: ${widget.lead.fullName} (${widget.lead.organizationName})',
                        bulletsText,
                        if (talkingPoint != null && talkingPoint.trim().isNotEmpty)
                          'Key Clinical Talking Point: $talkingPoint',
                      ].join('\n');
                      await Clipboard.setData(ClipboardData(text: summary));
                      if (mounted) {
                        setState(
                          () => _statusNote =
                              'Copied compliant doctor summary for ${activeProduct.name}.',
                        );
                      }
                    },
                    icon: const Icon(Icons.copy_all_outlined, size: 17),
                    label: const Text('Copy Compliant Doctor Summary'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            GlassCard(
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
                      color: PharmaLeadColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _selectedObjTopic,
                    decoration: const InputDecoration(
                      labelText: 'Objection Topic',
                      isDense: true,
                    ),
                    items: _objectionTopics
                        .map((top) => DropdownMenuItem(value: top, child: Text(top)))
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _selectedObjTopic = v);
                      _loadLiveCopilotBriefings(productIdOverride: activeProduct.id);
                    },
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
            GlassCard(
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
                          color: PharmaLeadColors.signalOrange,
                        ),
                      ),
                      Text(
                        '$_ytdSamplesUsed / 12 Used ($remainingLimit left)',
                        style: PharmaLeadTheme.numericStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: PharmaLeadColors.signalOrange,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: (_ytdSamplesUsed / 12.0).clamp(0.0, 1.0),
                    minHeight: 8,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: PharmaLeadColors.inputFill,
                    color: _ytdSamplesUsed >= 12
                        ? PharmaLeadColors.hotCritical
                        : PharmaLeadColors.clinicalTeal,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: activeProduct.id,
                    decoration: const InputDecoration(
                      labelText: 'Sample Medicine (Rx)',
                      isDense: true,
                    ),
                    items: (products.isNotEmpty ? products : [activeProduct])
                        .map(
                          (p) => DropdownMenuItem(
                            value: p.id,
                            child: Text('${p.name} (${p.skuCode})'),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() => _selectedRxProductId = v);
                      _loadLiveCopilotBriefings(productIdOverride: v);
                    },
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Quick Pack Select · Remaining annual limit: $remainingLimit pack(s)',
                    style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: _samplePackOptions
                        .map(
                          (packs) => ChoiceChip(
                            label: Text('$packs pack${packs == 1 ? '' : 's'}'),
                            selected: _requestedPacks == packs,
                            onSelected: packs <= remainingLimit || remainingLimit == 0
                                ? (_) => setState(() => _requestedPacks = packs)
                                : null,
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Selected: $_requestedPacks pack(s) (Courses: $_patientCourses)',
                          style: PharmaLeadTheme.numericStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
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
            const SizedBox(height: 14),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1-CLICK FOLLOW-UP REMINDER',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: PharmaLeadColors.clinicalTealBright,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _followUpOffsets
                        .map(
                          (when) => ActionChip(
                            avatar: const Icon(Icons.schedule, size: 15),
                            label: Text(when),
                            onPressed: () => _logQuickFollowUp(when, activeProduct),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          ] else ...[
            GlassCard(
              borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.55),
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
                      color: PharmaLeadColors.clinicalTealBright,
                    ),
                  ),
                  if (_liveCopilotBrief?['pitch_summary'] != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _liveCopilotBrief!['pitch_summary'].toString(),
                      style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textSecondary),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    'Order Quantity: $_otcBoxes Boxes (+${otcCalc.bonusBoxes} Bonus Boxes)',
                    style: PharmaLeadTheme.numericStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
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
                    style: PharmaLeadTheme.numericStyle(
                      fontSize: 13,
                      color: PharmaLeadColors.compliantGreen,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            GlassCard(
              padding: const EdgeInsets.all(14),
              borderColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.65),
              child: Text(
                'UCPMP 2024 Statutory Notice: Rx physician sample dispatches are hard-blocked for ${widget.lead.organizationType} non-prescriber accounts.',
                style: const TextStyle(color: PharmaLeadColors.hotCritical, fontSize: 12),
              ),
            ),
          ],
          const SizedBox(height: 18),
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
                  label: Text(widget.lead.consentVerified ? 'WhatsApp' : 'Consent Locked'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _launchConsentGatedChannel(false),
                  icon: const Icon(Icons.email_outlined),
                  label: Text(widget.lead.consentVerified ? 'Email' : 'Consent Locked'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
