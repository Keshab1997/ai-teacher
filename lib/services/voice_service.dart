import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/ai_language.dart';
import '../utils/chat_ux_helpers.dart';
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

  static const Set<String> _indicAndRtlLangs = <String>{
    'bn',
    'hi',
    'ta',
    'te',
    'mr',
    'gu',
    'ur',
    'ar',
  };

  /// Maps logical `VoiceSpeedPreset.rate` (`0.75` slow, `1.0` normal, `1.25`
  /// fast) to the actual engine value expected by `flutter_tts`.
  ///
  /// CRITICAL: On Android & iOS (`!isWeb`), `flutter_tts` normalizes speech
  /// rate to `[0.0 .. 1.0]` where `0.5` = `1.0x` normal human speech and `1.0`
  /// = `2.0x` double speed! On Web (`isWeb`), `SpeechSynthesisUtterance.rate`
  /// uses `1.0` = browser default, where `~0.85` gives a calm teacher pace.
  static double normalizeTtsRate(
    double logicalRate, {
    required bool isWeb,
    required String localeId,
  }) {
    final lang = localeId.split(RegExp(r'[-_]')).first.toLowerCase();
    final calmerScript = _indicAndRtlLangs.contains(lang);

    if (isWeb) {
      final baseWeb = switch (logicalRate) {
        <= 0.80 => 0.72,
        >= 1.15 => 1.02,
        _ => 0.86,
      };
      return (calmerScript ? baseWeb - 0.03 : baseWeb).clamp(0.55, 1.20);
    }

    // Android / iOS (`0.5` == `1.0x` in flutter_tts!):
    // Keep "normal" around ~0.39–0.41 (~0.80x real speed) so Deepa Madam
    // articulates Bangla conjuncts, terms, and formulas clearly without rushing.
    final baseMobile = switch (logicalRate) {
      <= 0.80 => 0.33,
      >= 1.15 => 0.50,
      _ => 0.41,
    };
    return (calmerScript ? baseMobile - 0.02 : baseMobile).clamp(0.25, 0.65);
  }

  Future<void> _prepare(String localeId, double logicalRate) async {
    if (_lastLocale != localeId) {
      await _tts.setLanguage(localeId);
      _lastLocale = localeId;
    }
    if (!_ttsReady) {
      await _tts.awaitSpeakCompletion(true);
      await _tts.setPitch(1.0);
      await _tts.setVolume(1.0);
      _ttsReady = true;
    }
    final platformRate = normalizeTtsRate(
      logicalRate,
      isWeb: kIsWeb,
      localeId: localeId,
    );
    await _tts.setSpeechRate(platformRate);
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

/// Multi-language teacher voice controller with sentence-by-sentence pacing,
/// natural breathing pauses between headings/steps, and live mid-speech speed
/// switching.
class TeacherVoiceController extends SmartVoiceController {
  TeacherVoiceController({
    required super.prefs,
    super.backend = const NoopVoiceBackend(),
    this.preferences,
    bool? enableBreathingPauses,
  }) : _enableBreathingPauses =
            enableBreathingPauses ?? (backend is NativeVoiceBackend);

  final AppPreferences? preferences;
  final bool _enableBreathingPauses;

  bool _customSpeaking = false;
  bool _customListening = false;
  int _speakGeneration = 0;
  Completer<void>? _pauseCompleter;

  @override
  bool get isSpeaking => _customSpeaking || super.isSpeaking;

  @override
  bool get isListening => _customListening || super.isListening;

  int _scaledPauseMs(int baseMs, VoiceSpeedPreset preset) {
    return switch (preset) {
      VoiceSpeedPreset.slow => (baseMs * 1.3).round(),
      VoiceSpeedPreset.normal => baseMs,
      VoiceSpeedPreset.fast => (baseMs * 0.65).round(),
    };
  }

  Future<void> _waitCancelablePause(int delayMs, int token) async {
    if (!_enableBreathingPauses || delayMs <= 0 || _speakGeneration != token) {
      return;
    }
    final completer = Completer<void>();
    _pauseCompleter = completer;
    final timer = Timer(Duration(milliseconds: delayMs), () {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await completer.future;
    } finally {
      timer.cancel();
      if (identical(_pauseCompleter, completer)) {
        _pauseCompleter = null;
      }
    }
  }

  @override
  Future<void> speak(String text, {String? localeOverride}) async {
    await stop();
    final cleaned = ChatUxHelpers.cleanForSpeech(text);
    final phrases = ChatUxHelpers.splitIntoSpeechPhrases(
      cleaned.isEmpty ? text : cleaned,
    );
    if (phrases.isEmpty) return;

    final fallbackLang = preferences?.resolvedAiLanguageCode ?? 'en';
    final defaultLocale = localeOverride ??
        AiLanguages.detectSpeechLocale(
          text,
          fallbackLanguageCode: fallbackLang,
        );

    final token = ++_speakGeneration;
    _customSpeaking = true;
    notifyListeners();

    try {
      for (var i = 0; i < phrases.length; i++) {
        if (_speakGeneration != token) break;
        final phrase = phrases[i];
        final phraseLocale = localeOverride ??
            AiLanguages.detectSpeechLocale(
              phrase.text,
              fallbackLanguageCode: fallbackLang,
            );
        // Re-read `speedPreset` on every sentence so tapping Slow/Normal/Fast
        // while Madam is speaking takes effect immediately on the next phrase!
        final preset = speedPreset;
        await backend.speakChunk(
          text: phrase.text,
          localeId: phraseLocale.isEmpty ? defaultLocale : phraseLocale,
          rate: preset.rate,
        );
        if (_speakGeneration != token) break;
        if (i < phrases.length - 1) {
          await _waitCancelablePause(
            _scaledPauseMs(phrase.pauseAfterMs, preset),
            token,
          );
        }
      }
    } finally {
      if (_speakGeneration == token) {
        _customSpeaking = false;
        notifyListeners();
      }
    }
  }

  @override
  Future<void> stop() async {
    _speakGeneration++;
    final pendingPause = _pauseCompleter;
    if (pendingPause != null && !pendingPause.isCompleted) {
      pendingPause.complete();
    }
    final wasCustomSpeaking = _customSpeaking;
    _customSpeaking = false;
    await super.stop();
    if (wasCustomSpeaking) {
      notifyListeners();
    }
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
