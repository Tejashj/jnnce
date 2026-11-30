import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../providers/app_providers.dart';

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

  String _selectedLang = 'en';
  String? _selectedLeadId;
  bool _isRecording = false;
  int _recordSeconds = 15;
  Timer? _recordTimer;
  Map<String, dynamic>? _ocrExtracted;
  String? _feedbackMessage;

  bool get _isMobileDevice =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void dispose() {
    _recordTimer?.cancel();
    if (_isMobileDevice) {
      _recorder.dispose();
    }
    _transcriptController.dispose();
    _ocrHintController.dispose();
    super.dispose();
  }

  Future<void> _captureOcr(ImageSource source, String label) async {
    try {
      if (!_isMobileDevice && source == ImageSource.camera) {
        await _pickOcrFileBytes(label);
        return;
      }
      final XFile? image = await _picker.pickImage(source: source, imageQuality: 85);
      if (image == null) return;
      final bytes = await image.readAsBytes();
      final res = await ref.read(fieldAppProvider.notifier).submitOrQueueOcrScan(
            bytes: bytes,
            filename: image.name,
            textHint: _ocrHintController.text.isNotEmpty
                ? _ocrHintController.text
                : label,
          );
      setState(() {
        _ocrExtracted = res['ocr_extracted'] as Map<String, dynamic>? ?? res;
        _feedbackMessage = res['queued'] == true
            ? res['message']?.toString()
            : 'OCR Scan Ingested & Routed!';
      });
    } catch (e) {
      setState(() => _feedbackMessage = 'Camera/OCR capture notice: $e');
    }
  }

  Future<void> _pickOcrFileBytes(String label) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      if (file.bytes == null) return;
      final res = await ref.read(fieldAppProvider.notifier).submitOrQueueOcrScan(
            bytes: file.bytes,
            filename: file.name,
            textHint: _ocrHintController.text.isNotEmpty
                ? _ocrHintController.text
                : label,
          );
      setState(() {
        _ocrExtracted = res['ocr_extracted'] as Map<String, dynamic>? ?? res;
        _feedbackMessage = res['queued'] == true
            ? res['message']?.toString()
            : 'OCR Image Uploaded & Routed!';
      });
    } catch (e) {
      setState(() => _feedbackMessage = 'File picker OCR notice: $e');
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.macOS &&
            defaultTargetPlatform != TargetPlatform.windows)) {
      setState(() {
        _feedbackMessage = 'Microphone unavailable here; select a Quick Demo Voice Preset below.';
      });
      return;
    }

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
        setState(() => _feedbackMessage = 'Microphone permission denied — use a preset below.');
        return;
      }
      if (!kIsWeb) {
        final dir = await getTemporaryDirectory();
        final outPath = '${dir.path}/debrief_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(), path: outPath);
      } else {
        setState(() {
          _feedbackMessage = 'Web mic recording guarded; use a Quick Demo Preset or type transcript.';
        });
        return;
      }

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
              if (_transcriptController.text.isEmpty) {
                _transcriptController.text =
                    'Met doctor in OPD; requested CardioShield clinical monograph and starter sample pack.';
              }
            });
          }
        } else if (mounted) {
          setState(() => _recordSeconds -= 1);
        }
      });
    } catch (e) {
      setState(() => _feedbackMessage = 'Voice recorder unavailable on this host; use a preset below.');
    }
  }

  Future<void> _submitVoiceDebrief() async {
    final leads = ref.read(fieldAppProvider).roleLeads;
    final leadId = _selectedLeadId ?? (leads.isNotEmpty ? leads.first.id : null);
    if (leadId == null) {
      setState(() => _feedbackMessage = 'No active lead selected for debrief.');
      return;
    }
    if (_transcriptController.text.trim().isEmpty) {
      setState(() => _feedbackMessage = 'Please record, pick a preset, or enter debrief notes.');
      return;
    }
    final msg = await ref.read(fieldAppProvider.notifier).submitOrQueueVoiceDebrief(
          leadId: leadId,
          transcript: _transcriptController.text.trim(),
          language: _selectedLang,
        );
    setState(() => _feedbackMessage = msg);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(fieldAppProvider);
    final leads = state.roleLeads;
    final activeLeadId = _selectedLeadId ?? (leads.isNotEmpty ? leads.first.id : null);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (_feedbackMessage != null)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF141C2B),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF14B8A6)),
            ),
            child: Text(
              _feedbackMessage!,
              style: const TextStyle(color: Color(0xFF2DD4BF), fontWeight: FontWeight.w600),
            ),
          ),

        // 1. Multi-Format Camera / File OCR Scanner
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
              const Row(
                children: [
                  Icon(Icons.document_scanner_outlined, color: Color(0xFF14B8A6)),
                  SizedBox(width: 8),
                  Text(
                    'ZERO-TYPING CAMERA & INVOICE OCR SCANNER',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: Color(0xFF14B8A6),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _ocrHintController,
                decoration: const InputDecoration(
                  labelText: 'Optional Context Hint (Visiting Card / Invoice / OTC Shelf)',
                  border: OutlineInputBorder(),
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
                    label: Text(_isMobileDevice ? 'Scan Visiting Card' : 'Pick Card Image'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _pickOcrFileBytes('Distributor Invoice'),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Upload Invoice / Shelf'),
                  ),
                ],
              ),
              if (_ocrExtracted != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF141C2B),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'Extracted Fields:\n${_ocrExtracted.toString()}',
                    style: const TextStyle(fontSize: 12, color: Color(0xFFE2E8F0)),
                  ),
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 16),

        // 2. 15-Second Multilingual Voice Debrief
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
              const Row(
                children: [
                  Icon(Icons.mic_none_outlined, color: Color(0xFFF59E0B)),
                  SizedBox(width: 8),
                  Text(
                    '15-SECOND MULTILINGUAL VOICE DEBRIEF',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: Color(0xFFF59E0B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (leads.isNotEmpty)
                DropdownButtonFormField<String>(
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
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'en', label: Text('English')),
                  ButtonSegment(value: 'kn', label: Text('Kannada')),
                  ButtonSegment(value: 'hi', label: Text('Hindi')),
                ],
                selected: {_selectedLang},
                onSelectionChanged: (s) => setState(() => _selectedLang = s.first),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _isRecording
                          ? const Color(0xFFFB7185)
                          : const Color(0xFF14B8A6),
                      foregroundColor: Colors.black,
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
                    style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Quick Demo Voice Presets:',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Color(0xFF94A3B8)),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ActionChip(
                    label: const Text('EN: OPD Monograph'),
                    onPressed: () {
                      setState(() {
                        _selectedLang = 'en';
                        _transcriptController.text =
                            'Met doctor in OPD; requested CardioShield clinical monograph and 2 starter packs.';
                      });
                    },
                  ),
                  ActionChip(
                    label: const Text('KN: Kannada Debrief'),
                    onPressed: () {
                      setState(() {
                        _selectedLang = 'kn';
                        _transcriptController.text =
                            'ಡಾಕ್ಟರ್ ಅವರನ್ನು ಭೇಟಿಯಾದೆವು; CardioShield 10mg ಮಾಹಿತಿ ಮತ್ತು ಮಾದರಿ ಪ್ಯಾಕ್ ಕೇಳಿದ್ದಾರೆ.';
                      });
                    },
                  ),
                  ActionChip(
                    label: const Text('HI: Hindi Debrief'),
                    onPressed: () {
                      setState(() {
                        _selectedLang = 'hi';
                        _transcriptController.text =
                            'डॉक्टर से ओपीडी में मुलाकात हुई; उन्होंने क्लीनिकल मोनोग्राफ और 2 सैंपल पैक मांगे।';
                      });
                    },
                  ),
                  ActionChip(
                    label: const Text('ADR Safety Alert Test'),
                    backgroundColor: const Color(0xFF2B121B),
                    onPressed: () {
                      setState(() {
                        _selectedLang = 'en';
                        _transcriptController.text =
                            'Doctor reported patient had severe rash and hospitalization post dose.';
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _transcriptController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Voice Transcript / Visit Notes (Auto-screened for ADR & MSL)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _submitVoiceDebrief,
                  child: const Text('Log Visit & Run ADR Safety Screen'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
