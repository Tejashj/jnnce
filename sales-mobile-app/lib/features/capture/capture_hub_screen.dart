import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../auth/rep_auth_provider.dart';
import '../../theme/pharmalead_theme.dart';
import '../../theme/pharmalead_widgets.dart';

class CaptureHubScreen extends ConsumerStatefulWidget {
  const CaptureHubScreen({super.key});

  @override
  ConsumerState<CaptureHubScreen> createState() => _CaptureHubScreenState();
}

class _CaptureHubScreenState extends ConsumerState<CaptureHubScreen> {
  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _recorder = AudioRecorder();
  final TextEditingController _transcriptController = TextEditingController();
  final TextEditingController _ocrHintController = TextEditingController();

  String _selectedDocType = 'Visiting Card';
  String _selectedLang = 'en';
  String _selectedStage = 'Keep Current Stage';
  String? _selectedLeadId;
  bool _isRecording = false;
  int _recordSeconds = 15;
  Timer? _recordTimer;
  Map<String, dynamic>? _ocrExtracted;
  String? _feedbackMessage;

  static const _docTypes = <String>[
    'Visiting Card',
    'Hospital ID Badge',
    'Pharmacy Invoice',
    'Rx Pad',
  ];

  static const _stageOptions = <String>[
    'Keep Current Stage',
    'Discovery_Meeting',
    'Sample_Or_Scheme_Eval',
    'Negotiation',
    'Closed_Won',
  ];

  static const _debriefQuickTags = <String>[
    'Doctor requested starter packs',
    'Formulary review scheduled',
    'Pharmacy stockout reported',
    'Asked about renal dosing',
    'Follow-up call next week',
  ];

  @override
  void dispose() {
    _recordTimer?.cancel();
    _recorder.dispose();
    _transcriptController.dispose();
    _ocrHintController.dispose();
    super.dispose();
  }

  Future<void> _captureOcr(ImageSource source, String label) async {
    try {
      final image = await _picker.pickImage(source: source, imageQuality: 85);
      if (image == null) return;
      final bytes = await image.readAsBytes();
      final hint = _ocrHintController.text.trim().isNotEmpty
          ? '$_selectedDocType: ${_ocrHintController.text.trim()}'
          : _selectedDocType;
      final res = await ref.read(repAppProvider.notifier).submitOrQueueOcrScan(
            bytes: bytes,
            filename: image.name,
            textHint: hint.isNotEmpty ? hint : label,
          );
      setState(() {
        _ocrExtracted = res['ocr_extracted'] as Map<String, dynamic>? ?? res;
        _feedbackMessage = res['queued'] == true
            ? res['message']?.toString()
            : 'OCR Scan Ingested & Routed!';
      });
    } catch (e) {
      setState(() => _feedbackMessage = 'Camera/Gallery OCR notice: $e');
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isRecording) {
      _recordTimer?.cancel();
      try {
        await _recorder.stop();
      } catch (_) {}
      setState(() => _isRecording = false);
      return;
    }

    try {
      final hasPermission = await _recorder.hasPermission();
      if (!hasPermission) {
        setState(
          () => _feedbackMessage = 'Microphone permission denied; enter debrief notes below.',
        );
        return;
      }
      final dir = await getTemporaryDirectory();
      final outPath = '${dir.path}/debrief_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(const RecordConfig(), path: outPath);

      setState(() {
        _isRecording = true;
        _recordSeconds = 15;
      });
      _recordTimer?.cancel();
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
        if (_recordSeconds <= 1) {
          timer.cancel();
          try {
            await _recorder.stop();
          } catch (_) {}
          if (mounted) {
            setState(() {
              _isRecording = false;
              _feedbackMessage = 'Audio captured; review or submit visit debrief below.';
            });
          }
        } else if (mounted) {
          setState(() => _recordSeconds -= 1);
        }
      });
    } catch (_) {
      setState(
        () => _feedbackMessage = 'Microphone unavailable here; enter debrief notes below.',
      );
    }
  }

  Future<void> _submitVoiceDebrief({bool forceAdrAlert = false}) async {
    final leads = ref.read(repAppProvider).roleLeads;
    final leadId = _selectedLeadId ?? (leads.isNotEmpty ? leads.first.id : null);
    if (leadId == null) {
      setState(() => _feedbackMessage = 'No active lead selected for debrief.');
      return;
    }
    var notes = _transcriptController.text.trim();
    if (forceAdrAlert && !notes.toUpperCase().contains('ADR')) {
      notes = notes.isEmpty
          ? 'ADR ALERT: Doctor reported suspected adverse drug reaction requiring urgent Medical Affairs review.'
          : 'ADR ALERT: $notes';
    }
    if (notes.isEmpty) {
      setState(() => _feedbackMessage = 'Please record or enter visit debrief notes.');
      return;
    }
    final msg = await ref.read(repAppProvider.notifier).submitOrQueueVoiceDebrief(
          leadId: leadId,
          transcript: notes,
          language: _selectedLang,
        );
    if (_selectedStage != 'Keep Current Stage') {
      await ref.read(repAppProvider.notifier).updateLeadStageOrQueue(leadId, _selectedStage);
    }
    setState(() => _feedbackMessage = msg);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(repAppProvider);
    final leads = state.roleLeads;
    final activeLeadId = (_selectedLeadId != null &&
            leads.any((l) => l.id == _selectedLeadId))
        ? _selectedLeadId
        : (leads.isNotEmpty ? leads.first.id : null);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_feedbackMessage != null)
          GlassCard(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            borderColor: PharmaLeadColors.clinicalTeal.withValues(alpha: 0.6),
            child: Text(
              _feedbackMessage!,
              style: const TextStyle(
                color: PharmaLeadColors.clinicalTealBright,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionHeader(
                icon: Icons.document_scanner_outlined,
                title: 'Scan Business Card or Invoice',
                subtitle: 'Snap a photo of a visiting card or pharmacy bill to auto-create a lead without typing.',
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _selectedDocType,
                decoration: const InputDecoration(
                  labelText: 'Capture Document Type',
                  isDense: true,
                ),
                items: _docTypes
                    .map((dt) => DropdownMenuItem(value: dt, child: Text(dt)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _selectedDocType = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ocrHintController,
                decoration: const InputDecoration(
                  labelText: 'Optional Extra Note (Clinic, Ward, Distributor)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => _captureOcr(ImageSource.camera, 'Doctor Visiting Card'),
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('Scan Visiting Card / Badge'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _captureOcr(ImageSource.gallery, 'Distributor Invoice'),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Pick Invoice from Gallery'),
                  ),
                ],
              ),
              if (_ocrExtracted != null) ...[
                const SizedBox(height: 12),
                GlassCard(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Extracted Fields:\n$_ocrExtracted',
                    style: const TextStyle(fontSize: 12, color: PharmaLeadColors.textPrimary),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeader(
                icon: Icons.mic_none_outlined,
                title: '15-Second Multilingual Voice Debrief',
                subtitle: 'English, Kannada & Hindi with automated ADR screening',
                accentColor: PharmaLeadColors.signalOrange,
                trailing: StatusBadge(
                  label: '${state.currentLat.toStringAsFixed(2)}, ${state.currentLng.toStringAsFixed(2)}',
                  icon: Icons.my_location,
                ),
              ),
              const SizedBox(height: 12),
              if (leads.isNotEmpty)
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: activeLeadId,
                  decoration: const InputDecoration(
                    labelText: 'Select Visited Doctor / Pharmacy',
                    border: OutlineInputBorder(),
                  ),
                  items: leads
                      .map((l) => DropdownMenuItem(
                            value: l.id,
                            child: Text('${l.fullName} (${l.organizationName})'),
                          ))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedLeadId = v),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedLang,
                      decoration: const InputDecoration(
                        labelText: 'Debrief Language',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'en', child: Text('English')),
                        DropdownMenuItem(value: 'kn', child: Text('Kannada')),
                        DropdownMenuItem(value: 'hi', child: Text('Hindi')),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedLang = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _selectedStage,
                      decoration: const InputDecoration(
                        labelText: 'Pipeline Stage',
                        isDense: true,
                      ),
                      items: _stageOptions
                          .map(
                            (st) => DropdownMenuItem(
                              value: st,
                              child: Text(st == 'Keep Current Stage' ? st : st.replaceAll('_', ' ')),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedStage = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                '1-Click Field Debrief Quick-Tags',
                style: TextStyle(fontSize: 11, color: PharmaLeadColors.textSecondary),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _debriefQuickTags
                    .map(
                      (tag) => ActionChip(
                        label: Text('+ $tag', style: const TextStyle(fontSize: 11)),
                        onPressed: () {
                          final cur = _transcriptController.text.trim();
                          setState(() {
                            if (cur.isEmpty) {
                              _transcriptController.text = tag;
                            } else if (!cur.contains(tag)) {
                              _transcriptController.text = '$cur. $tag';
                            }
                          });
                        },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _isRecording
                          ? PharmaLeadColors.hotCritical
                          : PharmaLeadColors.clinicalTeal,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _toggleVoiceRecording,
                    icon: Icon(_isRecording ? Icons.stop : Icons.mic),
                    label: Text(
                      _isRecording ? 'Recording ($_recordSeconds s)...' : 'Record 15s Debrief',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'GPS: ${state.currentLat.toStringAsFixed(3)}, ${state.currentLng.toStringAsFixed(3)}',
                    style: PharmaLeadTheme.numericStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: PharmaLeadColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _transcriptController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Voice Transcript / Visit Notes (Auto-screened for ADR & MSL)',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _submitVoiceDebrief(),
                      child: const Text('Log Visit Debrief'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: PharmaLeadColors.hotCritical,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _submitVoiceDebrief(forceAdrAlert: true),
                    icon: const Icon(Icons.warning_amber_rounded, size: 18),
                    label: const Text('1-Tap ADR'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
