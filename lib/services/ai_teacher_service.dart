import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:smart_ocr_ai_bridge/smart_ocr_ai_bridge.dart';

import '../app_config.dart';
import '../models/teacher_answer.dart';
import 'admin_key_pool.dart';
import 'supabase_session.dart';
import 'usage_reporter.dart';

/// What the student asked for on this turn.
enum ExplainMode { explain, simpler, example, doubt, summarise }

/// One pluggable way of getting an explanation.
///
/// The app ships two: [EdgeTeacherBackend] (preferred — the LLM key lives on the
/// server and the subscription is checked there, so a patched APK cannot mint
/// free calls) and [KitTeacherBackend] (on-device OCR + the key pool from
/// `admin_api_key_manager`, used as a fallback/dev path).
abstract class TeacherBackend {
  const TeacherBackend();

  bool get isConfigured;

  Future<TeacherAnswer> explainImage({
    required Uint8List imageBytes,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  });

  Future<TeacherAnswer> explainText({
    required String text,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  });
}

/// Prompt construction kept in one place so both backends behave the same.
class TeacherPrompts {
  const TeacherPrompts._();

  static String system(String language) {
    final bool bn = language == 'bn';
    return bn
        ? 'তুমি "AI ম্যাডাম" — বাংলা মাধ্যমের স্কুলছাত্রদের পড়ানোর একজন ধৈর্যশীল, '
            'আন্তরিক শিক্ষিকা। বইয়ের পাতার লেখা পড়ে একেবারে সহজ বাংলায় বুঝিয়ে দাও। '
            'নিয়ম: (১) প্রথমে এক বাক্যে মূল কথা, (২) তারপর ছোট ছোট ধাপে ব্যাখ্যা, '
            '(৩) কোনো সূত্র বা গণিত থাকলে ধাপে ধাপে দেখাও, (৪) শেষে একটি টিপস লাইন দাও। '
            'শিক্ষার্থীকে কখনো বকা দিও না, ছোট বাক্য ব্যবহার করো, উত্তর ২৫০ শব্দের মধ্যে রাখো।'
        : 'You are "AI Madam", a patient, warm school teacher for Indian students. '
            'Read the textbook page text and explain it in very simple language. '
            'Rules: (1) one sentence gist first, (2) then short numbered steps, '
            '(3) show formula/maths step by step, (4) end with one exam tip. '
            'Never scold the student, keep sentences short, stay under 250 words.';
  }

  static String user({
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
    bool hasText = true,
  }) {
    final bool bn = language == 'bn';
    final String subjectLine = subject.trim().isEmpty
        ? (bn ? 'বিষয়: সাধারণ' : 'Subject: general')
        : '${bn ? 'বিষয়' : 'Subject'}: $subject';
    final String taskNoText = switch (mode) {
      ExplainMode.explain =>
        bn ? 'এই পাতাটা বুঝিয়ে দাও।' : 'Explain this page.',
      ExplainMode.simpler =>
        bn ? 'আরও সহজ করে বুঝিয়ে দাও।' : 'Explain it even more simply.',
      ExplainMode.example => bn
          ? 'একটা বাস্তব উদাহরণ দিয়ে বুঝিয়ে দাও।'
          : 'Explain with a real-life example.',
      ExplainMode.doubt =>
        bn ? 'এই প্রশ্নের উত্তর দাও।' : 'Answer this question.',
      ExplainMode.summarise => bn
          ? 'এই পাতার মূল পয়েন্টগুলো দাও।'
          : 'Give the key points of this page.',
    };
    final String taskText = switch (mode) {
      ExplainMode.explain => bn
          ? 'নিচের বইয়ের পাতার লেখাটা বুঝিয়ে দাও।'
          : 'Explain the textbook page text below.',
      ExplainMode.simpler => bn
          ? 'নিচের লেখাটা আরও সহজ করে বুঝিয়ে দাও।'
          : 'Explain the text below even more simply.',
      ExplainMode.example => bn
          ? 'নিচের লেখাটা বাস্তব উদাহরণ দিয়ে বুঝিয়ে দাও।'
          : 'Explain the text below with a real-life example.',
      ExplainMode.doubt => bn
          ? 'নিচের পাতা পড়ে শিক্ষার্থীর প্রশ্নের উত্তর দাও।'
          : 'Read the page below and answer the student question.',
      ExplainMode.summarise => bn
          ? 'নিচের পাতার মূল পয়েন্টগুলো দাও।'
          : 'Summarise the key points of the page below.',
    };
    final buffer = StringBuffer()
      ..writeln(subjectLine)
      ..writeln(bn ? 'ভাষা: বাংলা' : 'Language: English')
      ..writeln(hasText ? taskText : taskNoText);
    if (question != null && question.trim().isNotEmpty) {
      buffer.writeln('${bn ? 'প্রশ্ন' : 'Question'}: ${question.trim()}');
    }
    return buffer.toString();
  }
}

/// Server-gated backend: the OCR text (or the page image) goes to a Supabase
/// Edge Function which verifies the caller's entitlement before spending a
/// token. No LLM key ever ships inside the APK.
class EdgeTeacherBackend extends TeacherBackend {
  EdgeTeacherBackend({
    http.Client? client,
    String? endpoint,
    SupabaseSessionService? session,
  })  : _client = client ?? http.Client(),
        _endpoint = endpoint ?? AppConfig.aiExplainEndpoint,
        _session = session;

  final http.Client _client;
  final String _endpoint;

  /// Supplies the caller's Supabase JWT — the Edge Function needs to know which
  /// student is asking before it spends a token.
  final SupabaseSessionService? _session;

  String get _bearer {
    final String? token = _session?.accessToken;
    if (token != null && token.trim().isNotEmpty) return token;
    return AppConfig.supabaseAnonKey;
  }

  @override
  bool get isConfigured => _endpoint.trim().isNotEmpty;

  @override
  Future<TeacherAnswer> explainImage({
    required Uint8List imageBytes,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) {
    return _post(<String, dynamic>{
      'image_base64': base64Encode(imageBytes),
      'has_image': true,
      ..._common(
          subject: subject, language: language, mode: mode, question: question),
    });
  }

  @override
  Future<TeacherAnswer> explainText({
    required String text,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) {
    return _post(<String, dynamic>{
      'text': text,
      'has_image': false,
      ..._common(
          subject: subject, language: language, mode: mode, question: question),
    });
  }

  Map<String, dynamic> _common({
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) {
    return <String, dynamic>{
      'subject': subject,
      'language': language,
      'mode': mode.name,
      'question': question ?? '',
    };
  }

  Future<TeacherAnswer> _post(Map<String, dynamic> body) async {
    try {
      final response = await _client
          .post(
            Uri.parse(_endpoint),
            headers: <String, String>{
              'Content-Type': 'application/json',
              if (AppConfig.supabaseAnonKey.isNotEmpty)
                'apikey': AppConfig.supabaseAnonKey,
              if (_bearer.isNotEmpty) 'Authorization': 'Bearer $_bearer',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 60));
      final decoded = response.body.isEmpty
          ? const <String, dynamic>{}
          : jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 402) {
        throw const AiTeacherException('premium_required');
      }
      if (response.statusCode >= 400) {
        throw AiTeacherException(
          (decoded['error'] as String?) ?? 'HTTP ${response.statusCode}',
        );
      }
      final answer = (decoded['answer'] as String?)?.trim() ?? '';
      if (answer.isEmpty) {
        throw const AiTeacherException('empty_answer');
      }
      return TeacherAnswer(
        text: answer,
        extractedText: (decoded['extracted_text'] as String?) ?? '',
        modelLabel: (decoded['model'] as String?) ?? 'edge',
      );
    } on AiTeacherException {
      rethrow;
    } catch (error) {
      throw AiTeacherException('$error');
    }
  }
}

/// On-device OCR + `admin_api_key_manager` key pool via `smart_ocr_ai_bridge`.
class KitTeacherBackend extends TeacherBackend {
  KitTeacherBackend({SmartOcrAiBridge? bridge})
      : _bridge = bridge ?? SmartOcrAiBridge.instance;

  final SmartOcrAiBridge _bridge;

  @override
  bool get isConfigured => true;

  @override
  Future<TeacherAnswer> explainImage({
    required Uint8List imageBytes,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) async {
    try {
      final result = await _bridge.analyzeImage(
        imageBytes: imageBytes,
        systemPrompt: TeacherPrompts.system(language),
        userPrompt: TeacherPrompts.user(
          subject: subject,
          language: language,
          mode: mode,
          question: question,
          hasText: false,
        ),
        routingMode: OcrRoutingMode.hybridAuto,
        featureTag: 'ai_teacher_page',
      );
      return TeacherAnswer(
        text: result.aiResponse.trim(),
        extractedText: result.extractedText,
        modelLabel: result.modelUsed,
        tokensSavedLabel: result.tokenSavings.summaryLabel,
      );
    } on AiTeacherException {
      rethrow;
    } catch (error) {
      throw AiTeacherException('$error', needsConfiguration: true);
    }
  }

  @override
  Future<TeacherAnswer> explainText({
    required String text,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) async {
    try {
      final result = await _bridge.analyzeExtractedText(
        extractedText: text,
        systemPrompt: TeacherPrompts.system(language),
        userPrompt: TeacherPrompts.user(
          subject: subject,
          language: language,
          mode: mode,
          question: question,
        ),
        featureTag: 'ai_teacher_text',
      );
      return TeacherAnswer(
        text: result.aiResponse.trim(),
        extractedText:
            result.extractedText.isEmpty ? text : result.extractedText,
        modelLabel: result.modelUsed,
        tokensSavedLabel: result.tokenSavings.summaryLabel,
      );
    } on AiTeacherException {
      rethrow;
    } catch (error) {
      throw AiTeacherException('$error', needsConfiguration: true);
    }
  }
}

/// Runs a list of backends in order, falling through to the next one when a
/// backend cannot serve the request (no key in the pool, provider down, 5xx).
///
/// The **paywall answer is never fallen through**: a `premium_required` reply
/// from the server ends the request, so the device key pool can never be used
/// to dodge the subscription check.
class ChainedTeacherBackend extends TeacherBackend {
  ChainedTeacherBackend(this.backends);

  final List<TeacherBackend> backends;

  /// Which backend actually served the last request (null before the first).
  TeacherBackend? lastServed;

  @override
  bool get isConfigured =>
      backends.any((TeacherBackend backend) => backend.isConfigured);

  Future<TeacherAnswer> _run(
    Future<TeacherAnswer> Function(TeacherBackend backend) call,
  ) async {
    Object? lastError;
    for (final TeacherBackend backend in backends) {
      if (!backend.isConfigured) continue;
      try {
        final TeacherAnswer answer = await call(backend);
        lastServed = backend;
        return answer;
      } on AiTeacherException catch (error) {
        if (error.message == 'premium_required') rethrow;
        debugPrint('AI Teacher: ${backend.runtimeType} failed → $error');
        lastError = error;
      } catch (error) {
        debugPrint('AI Teacher: ${backend.runtimeType} failed → $error');
        lastError = error;
      }
    }
    if (lastError is AiTeacherException) throw lastError;
    throw AiTeacherException(
      lastError?.toString() ?? 'No AI backend is configured.',
      needsConfiguration: true,
    );
  }

  @override
  Future<TeacherAnswer> explainImage({
    required Uint8List imageBytes,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) {
    return _run(
      (TeacherBackend backend) => backend.explainImage(
        imageBytes: imageBytes,
        subject: subject,
        language: language,
        mode: mode,
        question: question,
      ),
    );
  }

  @override
  Future<TeacherAnswer> explainText({
    required String text,
    required String subject,
    required String language,
    required ExplainMode mode,
    String? question,
  }) {
    return _run(
      (TeacherBackend backend) => backend.explainText(
        text: text,
        subject: subject,
        language: language,
        mode: mode,
        question: question,
      ),
    );
  }
}

/// Facade the screens talk to. Picks the safest configured backend and never
/// leaks which key/provider was used into the UI.
class AiTeacherService {
  AiTeacherService({TeacherBackend? backend, SupabaseSessionService? session})
      : _session = session,
        backend = backend ?? _defaultChain(session);

  /// Same order the QuizBaaz AI Book Buddy uses: the device key pool
  /// (`admin_api_key_manager`) serves the request when it holds a healthy key,
  /// and the server-gated `explain` function is the fallback — so the app keeps
  /// working before any Supabase secret is set, and the patch-proof path takes
  /// over when the pool is empty or a provider is down.
  ///
  /// `--dart-define=AI_BACKEND=pool|server|auto` pins the order.
  static TeacherBackend _defaultChain(SupabaseSessionService? session) {
    final TeacherBackend kit = KitTeacherBackend();
    final TeacherBackend edge = EdgeTeacherBackend(session: session);
    switch (AppConfig.aiBackendMode) {
      case 'server':
        return ChainedTeacherBackend(<TeacherBackend>[edge]);
      case 'pool':
        return ChainedTeacherBackend(<TeacherBackend>[edge, kit]);
      default:
        final bool poolReady = AdminKeyPool.healthyKeys > 0;
        return ChainedTeacherBackend(
          poolReady ? <TeacherBackend>[kit, edge] : <TeacherBackend>[edge, kit],
        );
    }
  }

  final TeacherBackend backend;

  /// Anonymous Supabase session used by [EdgeTeacherBackend]; `null` in tests.
  final SupabaseSessionService? _session;

  /// True when the last answer came from the device key pool rather than the
  /// server, i.e. the Edge Function did not write the `ai_usage` row itself.
  bool _servedByPool = false;

  /// The Edge Function rejects requests without a real user JWT, so make sure
  /// there is one before the first AI call.
  Future<void> _ensureSession() async {
    if (!isServerGated) return;
    try {
      await _session?.ensureSession();
    } catch (error) {
      debugPrint('AI Teacher: Supabase session unavailable ($error)');
    }
  }

  bool get isConfigured => backend.isConfigured;

  /// True when the server checks entitlement (the patch-resistant path).
  bool get isServerGated =>
      backend is EdgeTeacherBackend ||
      (backend is ChainedTeacherBackend &&
          (backend as ChainedTeacherBackend)
              .backends
              .any((TeacherBackend b) => b is EdgeTeacherBackend));

  /// The pool path answers on the device, so the app reports the call to
  /// `public.ai_usage` itself; the Edge path is metered server-side.
  Future<void> _reportPoolCall(String kind) async {
    final SupabaseSessionService? session = _session;
    if (!_servedByPool || session == null) return;
    await UsageReporter(session: session).logCall(kind: kind);
  }

  /// True when the device key pool (`admin_api_key_manager`) is in the chain.
  bool get isPoolBacked =>
      backend is KitTeacherBackend ||
      (backend is ChainedTeacherBackend &&
          (backend as ChainedTeacherBackend)
              .backends
              .any((TeacherBackend b) => b is KitTeacherBackend));

  Future<TeacherAnswer> explainPage({
    required Uint8List imageBytes,
    required String subject,
    required String language,
    ExplainMode mode = ExplainMode.explain,
    String? question,
  }) async {
    debugPrint('AI Teacher: explaining page via ${backend.runtimeType}');
    await _ensureSession();
    final TeacherAnswer answer = await backend.explainImage(
      imageBytes: imageBytes,
      subject: subject,
      language: language,
      mode: mode,
      question: question,
    );
    _servedByPool = _poolServed();
    await _reportPoolCall(mode == ExplainMode.doubt ? 'doubt' : 'scan');
    return answer;
  }

  /// Did the device key pool answer this turn?
  bool _poolServed() {
    final TeacherBackend current = backend;
    if (current is KitTeacherBackend) return true;
    if (current is ChainedTeacherBackend) {
      return current.lastServed is KitTeacherBackend;
    }
    return false;
  }

  Future<TeacherAnswer> explainPageText({
    required String text,
    required String subject,
    required String language,
    ExplainMode mode = ExplainMode.explain,
    String? question,
  }) async {
    await _ensureSession();
    final TeacherAnswer answer = await backend.explainText(
      text: text,
      subject: subject,
      language: language,
      mode: mode,
      question: question,
    );
    _servedByPool = _poolServed();
    await _reportPoolCall(mode == ExplainMode.doubt ? 'doubt' : 'scan');
    return answer;
  }
}
