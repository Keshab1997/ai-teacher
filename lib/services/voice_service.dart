import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

import '../models/ai_language.dart';
import 'app_preferences.dart';

/// Real TTS + STT adapter for `smart_voice_speech_kit`, supporting বাংলা,
/// English, Hindi, Tamil, Telugu, Marathi, Gujarati, Urdu, Arabic, Spanish,
/// Portuguese, Indonesian, and French locales.
class NativeVoiceBackend extends VoiceBackend {
  NativeVoiceBackend({FlutterTts? tts, SpeechToText? speech})
      : _tts = tts ?? FlutterTts(),
        _speech = speech ?? SpeechToText();

  final FlutterTts _tts;
  final SpeechToText _speech;
  bool _ttsReady = false;
  String _lastLocale = '';

  Future<void> _prepare(String localeId, double rate) async {
    if (_lastLocale != localeId) {
      await _tts.setLanguage(localeId);
      _lastLocale = localeId;
    }
    if (!_ttsReady) {
      await _tts.awaitSpeakCompletion(true);
      _ttsReady = true;
    }
    await _tts.setSpeechRate(rate);
  }

  @override
  Future<void> speakChunk({
    required String text,
    required String localeId,
    required double rate,
  }) async {
    try {
      await _prepare(localeId, rate);
      await _tts.speak(text);
    } catch (error) {
      debugPrint('TTS failed: $error');
    }
  }

  @override
  Future<void> stopSpeaking() async {
    try {
      await _tts.stop();
    } catch (error) {
      debugPrint('TTS stop failed: $error');
    }
  }

  @override
  Future<String?> listenOnce({required String localeId}) async {
    final completer = Completer<String?>();
    try {
      final available = await _speech.initialize();
      if (!available) return null;
      unawaited(
        _speech.listen(
          localeId: localeId,
          listenFor: const Duration(seconds: 20),
          pauseFor: const Duration(seconds: 3),
          onResult: (SpeechRecognitionResult result) {
            if (result.finalResult && !completer.isCompleted) {
              completer.complete(result.recognizedWords);
            }
          },
        ),
      );
      return await completer.future.timeout(
        const Duration(seconds: 22),
        onTimeout: () async {
          await _speech.stop();
          return null;
        },
      );
    } catch (error) {
      debugPrint('STT failed: $error');
      await _speech.stop();
      return null;
    }
  }
}

/// Multi-language voice controller that honours the student's chosen AI
/// Teaching & Voice language (`preferences.resolvedAiLanguageCode`) even when
/// the app UI is in another language.
class TeacherVoiceController extends SmartVoiceController {
  TeacherVoiceController({
    required super.prefs,
    super.backend = const NoopVoiceBackend(),
    this.preferences,
  });

  final AppPreferences? preferences;
  bool _customListening = false;

  @override
  bool get isListening => _customListening || super.isListening;

  @override
  Future<void> speak(String text, {String? localeOverride}) {
    final resolvedOverride = localeOverride ??
        AiLanguages.detectSpeechLocale(
          text,
          fallbackLanguageCode: preferences?.resolvedAiLanguageCode ?? 'en',
        );
    return super.speak(text, localeOverride: resolvedOverride);
  }

  @override
  Future<String?> listenOnce({bool bangla = false}) async {
    if (preferences == null) {
      return super.listenOnce(bangla: bangla);
    }
    if (isListening) return null;
    _customListening = true;
    notifyListeners();
    try {
      return await backend.listenOnce(
        localeId: preferences!.resolvedAiVoiceLocale,
      );
    } finally {
      _customListening = false;
      notifyListeners();
    }
  }
}

/// Builds the shared voice controller once at startup.
Future<SmartVoiceController> buildVoiceController({
  AppPreferences? preferences,
  VoiceBackend? backend,
  SharedPreferences? prefs,
}) async {
  final resolvedPrefs = prefs ?? await SharedPreferences.getInstance();
  return TeacherVoiceController(
    prefs: resolvedPrefs,
    backend: backend ?? NativeVoiceBackend(),
    preferences: preferences,
  );
}
