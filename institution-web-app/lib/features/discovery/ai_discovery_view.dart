import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/institution_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';
import 'agent_intelligence_sections.dart';

class AiDiscoveryView extends ConsumerStatefulWidget {
  const AiDiscoveryView({super.key});

  @override
  ConsumerState<AiDiscoveryView> createState() => _AiDiscoveryViewState();
}

class _AiDiscoveryViewState extends ConsumerState<AiDiscoveryView> {
  int _activeTab = 0; // 0 = Autonomous AI Discovery, 1 = Manual Website Scraper

  Map<String, dynamic>? _agentStatus;
  bool _checkingStatus = false;

  // Pane A: Autonomous Discovery
  String _orgType = 'Hospitals';
  final TextEditingController _locationCtrl = TextEditingController(text: 'Bengaluru, India');
  final TextEditingController _keywordCtrl = TextEditingController();
  final List<String> _keywords = ['Cardiology', 'Oncology'];
  final TextEditingController _interestCtrl =
      TextEditingController(text: 'CardioShield 10mg');
  int _desiredLeads = 5;

  // Pane B: Manual Website Scraper
  final TextEditingController _urlCtrl = TextEditingController();
  int _maxPages = 5;
  final Set<String> _focusAreas = {'departments', 'contact'};
  final TextEditingController _customFocusCtrl = TextEditingController();

  bool _running = false;
  bool _hasRun = false;
  bool _degradedMode = false;
  String? _statusMessage;
  String? _errorBanner;
  bool _errorBannerIsCritical = false; // true = red (failed), false = amber (degraded)
  List<Map<String, dynamic>> _discoveredLeads = [];

  static const _orgTypes = <String>[
    'Hospitals',
    'Doctors',
    'Clinics',
    'Diagnostic Laboratories',
    'Pharmacies',
    'Distributors',
    'Wholesalers',
    'Pharmaceutical Companies',
    'Research Institutions',
    'CROs',
    'Medical Colleges',
    'Other',
  ];

  static const _cityQuickChips = <String>[
    'Bengaluru, India',
    'Mumbai, India',
    'Delhi NCR',
    'Hyderabad',
    'Chennai',
    'Pune',
  ];

  static const _focusQuickChips = <String>[
    'departments',
    'clinical trials',
    'leadership',
    'pharmacy',
    'contact',
  ];

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadAgentStatus);
  }

  @override
  void dispose() {
    _locationCtrl.dispose();
    _keywordCtrl.dispose();
    _interestCtrl.dispose();
    _urlCtrl.dispose();
    _customFocusCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadAgentStatus() async {
    setState(() => _checkingStatus = true);
    try {
      final res = await ref.read(institutionAppProvider.notifier).fetchDiscoveryStatus();
      if (mounted) setState(() => _agentStatus = res);
    } catch (e) {
      if (mounted) {
        setState(
          () => _agentStatus = {
            'online': false,
            'status': 'offline',
            'llm_provider': 'offline',
            'error': e.toString(),
          },
        );
      }
    } finally {
      if (mounted) setState(() => _checkingStatus = false);
    }
  }

  void _addKeyword() {
    final val = _keywordCtrl.text.trim();
    if (val.isEmpty) return;
    setState(() {
      if (!_keywords.contains(val)) _keywords.add(val);
      _keywordCtrl.clear();
    });
  }

  void _addFocusArea() {
    final val = _customFocusCtrl.text.trim();
    if (val.isEmpty) return;
    setState(() {
      _focusAreas.add(val);
      _customFocusCtrl.clear();
    });
  }

  Future<void> _runAiDiscovery() async {
    final loc = _locationCtrl.text.trim();
    if (loc.isEmpty) {
      setState(() => _errorBanner = 'Enter a target Location before running discovery.');
      return;
    }
    final pendingKw = _keywordCtrl.text.trim();
    final allKeywords = <String>[
      ..._keywords,
      if (pendingKw.isNotEmpty && !_keywords.contains(pendingKw)) pendingKw,
    ];

    setState(() {
      _running = true;
      _hasRun = false;
      _degradedMode = false;
      _errorBanner = null;
      _statusMessage = null;
      _errorBannerIsCritical = false;
    });

    try {
      final res = await ref.read(institutionAppProvider.notifier).runAiDiscovery(
            organizationType: _orgType,
            location: loc,
            keywords: allKeywords,
            productServiceInterest: _interestCtrl.text.trim(),
            desiredNumberOfLeads: _desiredLeads,
          );
      final list = ((res['leads'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final resCount = list.length;
      final resStatus = res['status']?.toString() ?? '';
      final resErrors = (res['errors'] as List?)?.map((e) => e.toString()).toList() ?? [];
      final resMessage = res['message']?.toString() ?? '';
      final resFallbackNote = res['fallback_note']?.toString();
      final isDegraded = res['degraded'] == true || resStatus.toLowerCase() == 'degraded';
      final isFailed = resStatus.toLowerCase() == 'failed';

      String? diagnosticBanner;
      bool bannerIsCritical = false;

      if (resCount == 0 || isFailed) {
        final errorParts = <String>[
          if (resMessage.isNotEmpty && resMessage != resFallbackNote) resMessage,
          ...resErrors.take(3),
          if (resFallbackNote != null && resFallbackNote.isNotEmpty) resFallbackNote,
        ];
        final detail = errorParts.join(' · ');
        diagnosticBanner = detail.isNotEmpty
            ? 'No leads returned — $detail'
            : 'No leads discovered. If rate-limited (HTTP 429), wait 30 s or paste a specific hospital URL in Manual Website Scraper below.';
        bannerIsCritical = isFailed;
      } else if (isDegraded || resErrors.isNotEmpty) {
        final noteParts = <String>[
          if (resFallbackNote != null && resFallbackNote.isNotEmpty) resFallbackNote,
          if (resMessage.isNotEmpty && resMessage != resFallbackNote) resMessage,
          ...resErrors.take(2),
        ];
        diagnosticBanner = noteParts.isNotEmpty
            ? noteParts.join(' · ')
            : 'Degraded mode — results enriched via URL-discovery fallback due to upstream limits.';
        bannerIsCritical = false;
      }

      if (mounted) {
        setState(() {
          _hasRun = true;
          _degradedMode = isDegraded;
          _statusMessage = resMessage;
          _discoveredLeads = list;
          _errorBanner = diagnosticBanner;
          _errorBannerIsCritical = bannerIsCritical;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasRun = true;
          _errorBanner = e.toString().replaceFirst('Exception: ', '');
          _errorBannerIsCritical = true;
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _runWebsiteScraper() async {
    final url = _urlCtrl.text.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      setState(
        () => _errorBanner = 'Website URL must start with http:// or https://.',
      );
      return;
    }
    final extraFocus = _customFocusCtrl.text.trim();
    final focusList = <String>{
      ..._focusAreas,
      if (extraFocus.isNotEmpty) extraFocus,
    }.toList();

    setState(() {
      _running = true;
      _hasRun = false;
      _degradedMode = false;
      _errorBanner = null;
      _statusMessage = null;
      _errorBannerIsCritical = false;
    });

    try {
      final res = await ref.read(institutionAppProvider.notifier).scrapeWebsite(
            url: url,
            maxPages: _maxPages,
            focusAreas: focusList,
          );
      final list = ((res['leads'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      final resCount = list.length;
      final resStatus = res['status']?.toString() ?? '';
      final resErrors = (res['errors'] as List?)?.map((e) => e.toString()).toList() ?? [];
      final resMessage = res['message']?.toString() ?? '';
      final isDegraded = res['degraded'] == true || resStatus.toLowerCase() == 'degraded';
      final isFailed = resStatus.toLowerCase() == 'failed';

      String? diagnosticBanner;
      bool bannerIsCritical = false;

      if (resCount == 0 || isFailed) {
        final errorParts = <String>[
          if (resMessage.isNotEmpty) resMessage,
          ...resErrors.take(3),
        ];
        final detail = errorParts.join(' · ');
        diagnosticBanner = detail.isNotEmpty
            ? 'Scrape returned no leads — $detail'
            : 'No leads extracted. The URL may be behind a login wall or the site returned no clinical data.';
        bannerIsCritical = isFailed;
      } else if (isDegraded || resErrors.isNotEmpty) {
        diagnosticBanner = resMessage.isNotEmpty
            ? resMessage
            : 'Partial scrape — some pages could not be crawled.';
        bannerIsCritical = false;
      }

      if (mounted) {
        setState(() {
          _hasRun = true;
          _degradedMode = isDegraded;
          _statusMessage = resMessage;
          _discoveredLeads = list;
          _errorBanner = diagnosticBanner;
          _errorBannerIsCritical = bannerIsCritical;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _hasRun = true;
          _errorBanner = e.toString().replaceFirst('Exception: ', '');
          _errorBannerIsCritical = true;
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = _agentStatus?['online'] == true;
    final engine = (_agentStatus?['llm_provider'] ?? 'offline').toString();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Live Agent Status Bar
        GlassCard(
          borderColor: (online ? PharmaLeadColors.compliantGreen : PharmaLeadColors.warmWarning)
              .withValues(alpha: 0.5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.travel_explore_outlined,
                title: 'AI Lead Discovery & Website Analyzer',
                subtitle:
                    'Runs the 6-agent PharmaLead AI Cloud cascade via your backend, reconciles against active sales reps, and stores enriched leads in your workspace.',
                accentColor: PharmaLeadColors.clinicalTealBright,
                trailing: OutlinedButton.icon(
                  onPressed: _checkingStatus ? null : _loadAgentStatus,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: Text(_checkingStatus ? 'Checking...' : 'Refresh Status'),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  SizedBox(
                    width: 190,
                    child: AnimatedStatTile(
                      label: '6-Agent Cloud AI',
                      value: online ? 'LIVE' : 'OFFLINE',
                      subtitle: online ? 'Cloud Pipeline Ready' : 'Warm-up / Offline',
                      icon: online ? Icons.check_circle_outline : Icons.cloud_off,
                      accentColor: online
                          ? PharmaLeadColors.compliantGreen
                          : PharmaLeadColors.hotCritical,
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: AnimatedStatTile(
                      label: 'Active LLM Engine',
                      value: engine.toUpperCase(),
                      subtitle: online ? 'Connected' : 'Click Refresh Status',
                      icon: Icons.memory_outlined,
                      accentColor:
                          online ? PharmaLeadColors.infoSky : PharmaLeadColors.coldMuted,
                    ),
                  ),
                  SizedBox(
                    width: 190,
                    child: AnimatedStatTile(
                      label: 'Persisted Leads',
                      value: '${_discoveredLeads.length}',
                      subtitle: 'Synced to DualStore & RAG',
                      icon: Icons.hub_outlined,
                      accentColor: PharmaLeadColors.clinicalTealBright,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Mode Switcher
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.search_rounded, size: 18),
              label: Text('Autonomous AI Lead Discovery'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.language_outlined, size: 18),
              label: Text('Manual Website Scraper'),
            ),
          ],
          selected: {_activeTab},
          onSelectionChanged: (sel) => setState(() {
            _activeTab = sel.first;
            _errorBanner = null;
          }),
        ),
        const SizedBox(height: 14),

        if (_activeTab == 0) _buildDiscoveryPane() else _buildScraperPane(),

        if (_running) ...[
          const SizedBox(height: 14),
          GlassCard(
            borderColor: PharmaLeadColors.infoSky.withValues(alpha: 0.6),
            child: const Row(
              children: [
                SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Connecting to PharmaLead AI Cloud & running 6-agent pipeline — initial wake-up may take up to 45s...',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_degradedMode) ...[
          const SizedBox(height: 14),
          GlassCard(
            borderColor: PharmaLeadColors.warmWarning,
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded, color: PharmaLeadColors.warmWarning),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Degraded Mode Notice: ${_statusMessage?.isNotEmpty == true ? _statusMessage : "External discovery returned partial/fallback metadata due to upstream search or LLM limits."}',
                    style: const TextStyle(color: PharmaLeadColors.warmWarning, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_errorBanner != null) ...[
          const SizedBox(height: 14),
          GlassCard(
            borderColor: (_errorBannerIsCritical
                    ? PharmaLeadColors.hotCritical
                    : PharmaLeadColors.warmWarning)
                .withValues(alpha: 0.7),
            child: Row(
              children: [
                Icon(
                  _errorBannerIsCritical
                      ? Icons.error_outline
                      : Icons.warning_amber_outlined,
                  color: _errorBannerIsCritical
                      ? PharmaLeadColors.hotCritical
                      : PharmaLeadColors.warmWarning,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _errorBanner!,
                    style: TextStyle(
                      color: _errorBannerIsCritical
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.warmWarning,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        if (_hasRun && !_running && _errorBanner == null && _discoveredLeads.isEmpty) ...[
          const SizedBox(height: 14),
          const GlassCard(
            child: Text(
              'No new leads matched that search/crawl query. Try broadening the keywords, location, or target URL.',
              style: TextStyle(color: PharmaLeadColors.textSecondary, fontSize: 13),
            ),
          ),
        ],

        if (_discoveredLeads.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeader(
            icon: Icons.hub_outlined,
            title: 'Discovered 6-Agent Intelligence Cards (${_discoveredLeads.length})',
            subtitle: 'Expand any card to inspect Agents 1–6 insights saved into your workspace.',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 10),
          ..._discoveredLeads.map(_buildExpandableLeadCard),
        ],
      ],
    );
  }

  Widget _buildDiscoveryPane() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            icon: Icons.auto_awesome_outlined,
            title: 'Pane A · Autonomous AI Lead Discovery',
            subtitle: 'Search target pharma & healthcare entities via the 6-agent web pipeline.',
            accentColor: PharmaLeadColors.clinicalTealBright,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _orgType,
                  decoration: const InputDecoration(labelText: 'Organization Type *', isDense: true),
                  items: _orgTypes
                      .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _orgType = v);
                  },
                ),
              ),
              SizedBox(
                width: 250,
                child: TextField(
                  controller: _locationCtrl,
                  decoration: const InputDecoration(labelText: 'Location *', isDense: true),
                ),
              ),
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _interestCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Product / Service Interest',
                    hintText: 'e.g. Oncology biologics, cold-chain SKUs',
                    isDense: true,
                  ),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _desiredLeads,
                  decoration: const InputDecoration(labelText: 'Number of Leads', isDense: true),
                  items: [1, 3, 5, 10, 15, 20, 25]
                      .map((n) => DropdownMenuItem(value: n, child: Text('$n leads')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _desiredLeads = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _cityQuickChips
                .map(
                  (city) => ActionChip(
                    label: Text(city, style: const TextStyle(fontSize: 11)),
                    onPressed: () => setState(() => _locationCtrl.text = city),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _keywordCtrl,
                  onSubmitted: (_) => _addKeyword(),
                  decoration: const InputDecoration(
                    labelText: 'Search Keywords (press Enter or Add)',
                    hintText: 'e.g. NABH accredited, ICU, oncology wing',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _addKeyword,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Keyword'),
              ),
            ],
          ),
          if (_keywords.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _keywords
                  .map(
                    (kw) => InputChip(
                      label: Text(kw, style: const TextStyle(fontSize: 11)),
                      onDeleted: () => setState(() => _keywords.remove(kw)),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _running ? null : _runAiDiscovery,
            icon: const Icon(Icons.travel_explore, size: 18),
            label: Text(_running ? 'Discovering Leads...' : 'Launch 6-Agent AI Discovery'),
          ),
        ],
      ),
    );
  }

  Widget _buildScraperPane() {
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(
            icon: Icons.public_outlined,
            title: 'Pane B · Manual Website Scraper',
            subtitle: 'Crawl a specific hospital, clinic, or pharmacy URL directly.',
            accentColor: PharmaLeadColors.infoSky,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Website URL (http:// or https://) *',
                    hintText: 'https://www.manipalhospitals.com',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _maxPages,
                  decoration: const InputDecoration(labelText: 'Max Pages to Crawl', isDense: true),
                  items: [1, 3, 5, 10, 15]
                      .map((p) => DropdownMenuItem(value: p, child: Text('$p pages')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setState(() => _maxPages = v);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Focus Areas',
            style: TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _focusQuickChips.map((area) {
              final selected = _focusAreas.contains(area);
              return FilterChip(
                label: Text(area, style: const TextStyle(fontSize: 11)),
                selected: selected,
                onSelected: (v) => setState(() {
                  if (v) {
                    _focusAreas.add(area);
                  } else {
                    _focusAreas.remove(area);
                  }
                }),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customFocusCtrl,
                  onSubmitted: (_) => _addFocusArea(),
                  decoration: const InputDecoration(
                    labelText: 'Add Custom Focus Area',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(onPressed: _addFocusArea, child: const Text('Add')),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _running ? null : _runWebsiteScraper,
            icon: const Icon(Icons.radar, size: 18),
            label: Text(_running ? 'Scraping URL...' : 'Scrape & Run 6-Agent Analysis'),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandableLeadCard(Map<String, dynamic> lead) {
    final orgName = lead['organization_name']?.toString() ?? lead['full_name']?.toString() ?? 'Lead';
    final track = lead['track_type']?.toString() ?? 'Rx';
    final priority = lead['priority']?.toString() ?? 'Warm';
    final mlScore = (lead['ml_score'] as num?)?.toDouble() ?? 50.0;
    final repName = lead['assigned_rep_name']?.toString() ?? 'Auto-Routed';

    return GlassCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: true,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          title: Row(
            children: [
              StatusBadge(label: track),
              const SizedBox(width: 8),
              Expanded(
                child: Text(orgName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              StatusBadge(label: '$priority · ${mlScore.toStringAsFixed(0)}'),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${lead['city_zone'] ?? ''} · Assigned Rep: $repName',
              style: const TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
            ),
          ),
          children: [AgentIntelligenceSections(leadJson: lead)],
        ),
      ),
    );
  }
}
