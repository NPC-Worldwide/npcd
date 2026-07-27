/// Generic voice-input floating action button.
///
/// Wraps [SpeechService] and [TtsService] to provide a pulsing microphone
/// button that transcribes speech and optionally reads back results.
library;

import 'package:flutter/material.dart';

import '../voice/speech_service.dart';
import '../voice/tts_service.dart';

/// Voice-input FAB that listens to the microphone and returns transcribed text.
class VoiceInputFab extends StatefulWidget {
  /// Called when listening begins.
  final VoidCallback? onListeningStarted;

  /// Called with the final recognized text.
  final Function(String)? onResult;

  /// Optional child widget. Defaults to a microphone icon.
  final Widget? child;

  /// Optional TTS service for spoken feedback.
  final TtsService? ttsService;

  /// Create a voice input FAB.
  const VoiceInputFab({
    this.onListeningStarted,
    this.onResult,
    this.child,
    this.ttsService,
    super.key,
  });

  @override
  State<VoiceInputFab> createState() => _VoiceInputFabState();
}

class _VoiceInputFabState extends State<VoiceInputFab>
    with SingleTickerProviderStateMixin {
  final SpeechService _speechService = SpeechService.instance;
  bool _isListening = false;
  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 900),
      vsync: this,
    );
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.3).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _pulseController.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _pulseController.reverse();
      } else if (status == AnimationStatus.dismissed) {
        _pulseController.forward();
      }
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _speechService.stopListening();
    super.dispose();
  }

  Future<void> _toggleListening() async {
    if (_isListening) {
      await _speechService.stopListening();
      setState(() {
        _isListening = false;
      });
      _pulseController.stop();
      _pulseController.reset();
      return;
    }

    final available = await _speechService.initialize();
    if (!available) {
      widget.onResult?.call('Voice recognition not available');
      return;
    }

    setState(() {
      _isListening = true;
    });
    _pulseController.forward();
    widget.onListeningStarted?.call();
    widget.ttsService?.stop();

    await _speechService.startListening(
      onResult: (result) async {
        setState(() {
          _isListening = false;
        });
        _pulseController.stop();
        _pulseController.reset();
        widget.onResult?.call(result);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.child ??
        FloatingActionButton(
          onPressed: _toggleListening,
          backgroundColor: _isListening ? Colors.green : Colors.blue,
          child: Icon(
            _isListening ? Icons.mic : Icons.mic_none,
            color: Colors.white,
          ),
        );

    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: _isListening ? _pulseAnimation.value : 1.0,
          child: child,
        );
      },
      child: child,
    );
  }
}
