/// Speech-to-text service wrapping the `speech_to_text` plugin.
library;

import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Singleton service for mobile speech recognition.
class SpeechService {
  static final SpeechService _instance = SpeechService._internal();

  /// The singleton instance.
  static SpeechService get instance => _instance;

  factory SpeechService() => _instance;

  SpeechService._internal();

  final SpeechToText _speech = SpeechToText();
  bool _isListening = false;
  Function(String)? _onResultCallback;

  /// Whether the service has been initialized.
  bool get isInitialized => _speech.isAvailable;

  /// Whether the microphone is currently listening.
  bool get isListening => _isListening;

  /// Initialize the speech recognizer. Returns `true` when available.
  Future<bool> initialize() async {
    return _speech.initialize();
  }

  /// Start listening for speech.
  ///
  /// [onResult] is invoked with the final recognized text.
  Future<void> startListening({
    required Function(String) onResult,
    String localeId = 'en_US',
    Duration listenFor = const Duration(seconds: 30),
    Duration pauseFor = const Duration(seconds: 5),
  }) async {
    await stopListening();

    _onResultCallback = onResult;
    _isListening = true;

    await _speech.listen(
      onResult: _handleResult,
      listenOptions: SpeechListenOptions(
        listenFor: listenFor,
        pauseFor: pauseFor,
        localeId: localeId,
        partialResults: true,
      ),
    );
  }

  void _handleResult(SpeechRecognitionResult result) {
    if (result.finalResult) {
      _isListening = false;
      _onResultCallback?.call(result.recognizedWords);
    }
  }

  /// Stop listening and clean up.
  Future<void> stopListening() async {
    if (_isListening) {
      _isListening = false;
      await _speech.stop();
    }
  }
}
