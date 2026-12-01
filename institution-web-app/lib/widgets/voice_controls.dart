import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../theme/pharmalead_theme.dart';

class VoiceMicButton extends StatefulWidget {
  final ValueChanged<String> onResult;
  final String localeId;
  final String tooltip;

  const VoiceMicButton({
    super.key,
    required this.onResult,
    this.localeId = 'en_IN',
    this.tooltip = 'Voice Dictation',
  });

  @override
  State<VoiceMicButton> createState() => _VoiceMicButtonState();
}

class _VoiceMicButtonState extends State<VoiceMicButton> {
  final SpeechToText _speech = SpeechToText();
  bool _listening = false;
  bool _available = true;

  Future<void> _toggleListen() async {
    if (_listening) {
      try {
        await _speech.stop();
      } catch (_) {}
      if (mounted) setState(() => _listening = false);
      return;
    }

    try {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            if (mounted) setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
      );
      if (!ok) {
        if (mounted) {
          setState(() => _available = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Microphone unavailable in this browser/device.'),
              duration: Duration(seconds: 2),
            ),
          );
        }
        return;
      }
      if (mounted) setState(() => _listening = true);
      await _speech.listen(
        listenOptions: SpeechListenOptions(localeId: widget.localeId),
        onResult: (res) {
          if (res.recognizedWords.isNotEmpty) {
            widget.onResult(res.recognizedWords);
          }
          if (res.finalResult && mounted) {
            setState(() => _listening = false);
          }
        },
      );
    } catch (_) {
      if (mounted) setState(() => _listening = false);
    }
  }

  @override
  void dispose() {
    try {
      _speech.cancel();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: _listening ? 'Listening... Tap to stop' : widget.tooltip,
      child: IconButton(
        onPressed: _available ? _toggleListen : null,
        icon: Icon(
          _listening ? Icons.mic : Icons.mic_none_outlined,
          color: _listening
              ? PharmaLeadColors.hotCritical
              : PharmaLeadColors.clinicalTealBright,
        ),
        style: _listening
            ? IconButton.styleFrom(
                backgroundColor: PharmaLeadColors.hotCritical.withValues(alpha: 0.16),
              )
            : null,
      ),
    );
  }
}

class VoiceSpeakButton extends StatefulWidget {
  final String text;
  final String? label;
  final String language;

  const VoiceSpeakButton({
    super.key,
    required this.text,
    this.label,
    this.language = 'en-IN',
  });

  @override
  State<VoiceSpeakButton> createState() => _VoiceSpeakButtonState();
}

class _VoiceSpeakButtonState extends State<VoiceSpeakButton> {
  final FlutterTts _tts = FlutterTts();
  bool _speaking = false;

  Future<void> _toggleSpeak() async {
    if (_speaking) {
      try {
        await _tts.stop();
      } catch (_) {}
      if (mounted) setState(() => _speaking = false);
      return;
    }
    if (widget.text.trim().isEmpty) return;

    try {
      await _tts.setLanguage(widget.language);
      await _tts.setSpeechRate(0.95);
      _tts.setCompletionHandler(() {
        if (mounted) setState(() => _speaking = false);
      });
      if (mounted) setState(() => _speaking = true);
      await _tts.speak(widget.text);
    } catch (_) {
      if (mounted) setState(() => _speaking = false);
    }
  }

  @override
  void dispose() {
    try {
      _tts.stop();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.label != null) {
      return OutlinedButton.icon(
        onPressed: _toggleSpeak,
        icon: Icon(
          _speaking ? Icons.stop_circle_outlined : Icons.volume_up_outlined,
          size: 16,
          color: _speaking
              ? PharmaLeadColors.hotCritical
              : PharmaLeadColors.clinicalTealBright,
        ),
        label: Text(_speaking ? 'Stop Audio' : widget.label!),
      );
    }
    return Tooltip(
      message: _speaking ? 'Stop Read Aloud' : 'Read Aloud',
      child: IconButton(
        onPressed: _toggleSpeak,
        icon: Icon(
          _speaking ? Icons.stop_circle_outlined : Icons.volume_up_outlined,
          size: 18,
          color: _speaking
              ? PharmaLeadColors.hotCritical
              : PharmaLeadColors.clinicalTealBright,
        ),
      ),
    );
  }
}
