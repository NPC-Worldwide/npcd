/// Text-to-speech service wrapping the `flutter_tts` plugin.
library;

import 'package:flutter_tts/flutter_tts.dart';

/// Singleton text-to-speech service.
class TtsService {
  static final TtsService _instance = TtsService._internal();

  /// The singleton instance.
  static TtsService get instance => _instance;

  factory TtsService() => _instance;

  TtsService._internal();

  final FlutterTts _flutterTts = FlutterTts();
  bool _initialized = false;

  /// Whether the TTS engine has been initialized.
  bool get isInitialized => _initialized;

  /// Initialize and configure the TTS engine.
  Future<bool> initialize({
    String language = 'en-US',
    double speechRate = 0.9,
    double volume = 1.0,
    double pitch = 1.0,
  }) async {
    await _flutterTts.setLanguage(language);
    await _flutterTts.setSpeechRate(speechRate);
    await _flutterTts.setVolume(volume);
    await _flutterTts.setPitch(pitch);
    _initialized = true;
    return true;
  }

  /// Speak the provided [text]. Stops any current utterance first.
  Future<void> speak(String text) async {
    if (text.trim().isEmpty) return;
    await stop();
    await _flutterTts.speak(text);
  }

  /// Stop the current utterance.
  Future<void> stop() async {
    await _flutterTts.stop();
  }
}
