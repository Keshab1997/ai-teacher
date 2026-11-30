import 'dart:async';
import 'dart:convert';
import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:http/http.dart' as http;
import '../models/teacher_answer.dart';
import 'scan_store.dart';
import 'supabase_session.dart';

/// Production transport. There is no Hub app token, direct route or fallback.
class ServerAiTransport {
  ServerAiTransport({required this.session, http.Client? client})
      : _client = client ?? http.Client();
  final SupabaseSessionService? session;
  final http.Client _client;
  Future<void> Function()? onUsage;
  bool get isConfigured => session?.isConfigured ?? false;

  Future<String> _requireOwnerSession() async {
    final s = session;
    if (s == null || !s.isConfigured) {
      throw const AiTeacherException(
        'Server AI is not configured.',
        needsConfiguration: true,
        stopFallback: true,
      );
    }
    final previous = s.userId;
    if (!await s.ensureSession()) {
      throw const AiTeacherException('Sign in to use AI.', stopFallback: true);
    }
    final owner = s.userId;
    if (owner == null || (previous != null && previous != owner)) {
      throw const AiTeacherException(
        'Account changed. Reopen this lesson.',
        stopFallback: true,
      );
    }
    return owner;
  }

  Future<AiChatResponse> complete({
    required List<AiMessage> messages,
    required String action,
    String? studyId,
    bool eco = false,
    bool compactHistory = false,
    bool hedged = false,
    AiModelTier? tier,
  }) async {
    final owner = await _requireOwnerSession();
    final s = session!;
    final requestId = ScanStore.newId();
    final response = await _client
        .post(
          Uri.parse('${s.supabaseUrl}/functions/v1/teacher-ai'),
          headers: {
            'Content-Type': 'application/json',
            'apikey': s.anonKey,
            'Authorization': 'Bearer ${s.accessToken}',
          },
          body: jsonEncode({
            'request_id': requestId,
            'study_id': studyId ?? requestId,
            'action': action,
            'messages': messages.map((m) => m.toJson()).toList(),
            if (eco) 'eco': true,
            if (compactHistory) 'compact_history': true,
            if (hedged) 'hedged': true,
            if (tier != null && tier != AiModelTier.balanced)
              'tier': tier.wireValue,
          }),
        )
        .timeout(const Duration(seconds: 140))
        .whenComplete(() {
      unawaited(onUsage?.call() ?? Future<void>.value());
    });
    if (owner != s.userId) {
      throw const AiTeacherException(
        'Account changed. Reopen this lesson.',
        stopFallback: true,
      );
    }
    final row = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw AiTeacherException(
        '${row['error'] ?? 'ai_unavailable'}',
        needsConfiguration: row['error'] == 'server_not_configured',
        stopFallback: true,
      );
    }
    return AiChatResponse.fromJson(row);
  }

  /// Real-time SSE token stream via `/functions/v1/teacher-ai` (`stream: true`)
  /// with transparent fallback if the HTTP client returns buffered JSON.
  Stream<AiStreamEvent> stream({
    required List<AiMessage> messages,
    required String action,
    String? studyId,
    bool eco = false,
    bool compactHistory = false,
    bool hedged = false,
    AiModelTier? tier,
  }) async* {
    final owner = await _requireOwnerSession();
    final s = session!;
    final requestId = ScanStore.newId();
    final req = http.Request(
      'POST',
      Uri.parse('${s.supabaseUrl}/functions/v1/teacher-ai'),
    )
      ..headers.addAll({
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        'apikey': s.anonKey,
        'Authorization': 'Bearer ${s.accessToken}',
      })
      ..body = jsonEncode({
        'request_id': requestId,
        'study_id': studyId ?? requestId,
        'action': action,
        'stream': true,
        'messages': messages.map((m) => m.toJson()).toList(),
        if (eco) 'eco': true,
        if (compactHistory) 'compact_history': true,
        if (hedged) 'hedged': true,
        if (tier != null && tier != AiModelTier.balanced)
          'tier': tier.wireValue,
      });

    http.StreamedResponse streamed;
    try {
      streamed = await _client.send(req).timeout(const Duration(seconds: 90));
    } catch (error) {
      unawaited(onUsage?.call() ?? Future<void>.value());
      throw AiTeacherException('$error', stopFallback: true);
    }

    if (owner != s.userId) {
      unawaited(onUsage?.call() ?? Future<void>.value());
      throw const AiTeacherException(
        'Account changed. Reopen this lesson.',
        stopFallback: true,
      );
    }

    if (streamed.statusCode != 200) {
      final rawErr = await streamed.stream.bytesToString();
      unawaited(onUsage?.call() ?? Future<void>.value());
      Map<String, dynamic> row = const <String, dynamic>{};
      try {
        final parsed = jsonDecode(rawErr);
        if (parsed is Map<String, dynamic>) row = parsed;
      } catch (_) {}
      throw AiTeacherException(
        '${row['error'] ?? 'ai_unavailable'}',
        needsConfiguration: row['error'] == 'server_not_configured',
        stopFallback: true,
      );
    }

    final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();
    if (!contentType.contains('text/event-stream')) {
      final rawText = await streamed.stream.bytesToString();
      unawaited(onUsage?.call() ?? Future<void>.value());
      final reply =
          AiChatResponse.fromJson(jsonDecode(rawText) as Map<String, dynamic>);
      yield AiStreamEvent(
        type: AiStreamEventType.meta,
        provider: reply.provider,
        model: reply.model,
        attempts: reply.attempts,
        cached: reply.cached,
        hedged: reply.hedged,
      );
      if (reply.text.isNotEmpty) {
        yield AiStreamEvent(
          type: AiStreamEventType.delta,
          delta: reply.text,
          accumulatedText: reply.text,
          provider: reply.provider,
          model: reply.model,
          attempts: reply.attempts,
          cached: reply.cached,
          hedged: reply.hedged,
        );
      }
      yield AiStreamEvent(
        type: AiStreamEventType.done,
        accumulatedText: reply.text,
        provider: reply.provider,
        model: reply.model,
        attempts: reply.attempts,
        cached: reply.cached,
        hedged: reply.hedged,
        response: reply,
      );
      return;
    }

    final textBuffer = StringBuffer();
    var lineBuffer = '';
    var currentProvider = '';
    var currentModel = '';
    var currentAttempts = 1;
    var currentCached = false;
    var currentHedged = false;
    int? currentPreflightMs;
    var emittedDone = false;

    Iterable<AiStreamEvent> parseBlock(String block) sync* {
      var eventName = 'message';
      final dataLines = <String>[];
      for (final rawLine in block.split('\n')) {
        final line = rawLine.endsWith('\r')
            ? rawLine.substring(0, rawLine.length - 1)
            : rawLine;
        if (line.startsWith('event:')) {
          eventName = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          dataLines.add(line.substring(5).trimLeft());
        }
      }
      if (dataLines.isEmpty) return;
      Map<String, dynamic> data;
      try {
        final decoded = jsonDecode(dataLines.join('\n'));
        if (decoded is! Map<String, dynamic>) return;
        data = decoded;
      } catch (_) {
        return;
      }
      final resolvedEvent = eventName != 'message'
          ? eventName
          : (data['type'] as String? ?? 'message');
      if (resolvedEvent == 'meta') {
        currentProvider = data['provider'] as String? ?? currentProvider;
        currentModel = data['model'] as String? ?? currentModel;
        currentAttempts =
            (data['attempts'] as num?)?.toInt() ?? currentAttempts;
        currentCached = data['cached'] == true;
        currentHedged = data['hedged'] == true;
        currentPreflightMs =
            (data['preflight_ms'] as num?)?.toInt() ?? currentPreflightMs;
        yield AiStreamEvent(
          type: AiStreamEventType.meta,
          accumulatedText: textBuffer.toString(),
          provider: currentProvider,
          model: currentModel,
          attempts: currentAttempts,
          cached: currentCached,
          hedged: currentHedged,
          preflightMs: currentPreflightMs,
        );
      } else if (resolvedEvent == 'delta') {
        final chunk =
            (data['text'] as String?) ?? (data['delta'] as String?) ?? '';
        if (chunk.isNotEmpty) {
          textBuffer.write(chunk);
          yield AiStreamEvent(
            type: AiStreamEventType.delta,
            delta: chunk,
            accumulatedText: textBuffer.toString(),
            provider: currentProvider,
            model: currentModel,
            attempts: currentAttempts,
            cached: currentCached,
            hedged: currentHedged,
            preflightMs: currentPreflightMs,
          );
        }
      } else if (resolvedEvent == 'done') {
        emittedDone = true;
        final response = AiChatResponse.fromJson(data);
        final fullText =
            response.text.isNotEmpty ? response.text : textBuffer.toString();
        yield AiStreamEvent(
          type: AiStreamEventType.done,
          accumulatedText: fullText,
          provider: response.provider.isNotEmpty
              ? response.provider
              : currentProvider,
          model: response.model.isNotEmpty ? response.model : currentModel,
          attempts: response.attempts,
          cached: response.cached || currentCached,
          hedged: response.hedged || currentHedged,
          preflightMs: response.preflightMs ?? currentPreflightMs,
          response: response,
        );
      } else if (resolvedEvent == 'error') {
        final err = data['error'];
        final msg = err is Map<String, dynamic>
            ? (err['message'] as String? ?? 'ai_unavailable')
            : '${err ?? 'ai_unavailable'}';
        throw AiTeacherException(msg, stopFallback: true);
      }
    }

    try {
      await for (final chunk in streamed.stream
          .transform(utf8.decoder)
          .timeout(const Duration(seconds: 45))) {
        lineBuffer += chunk.replaceAll('\r\n', '\n');
        while (true) {
          final sep = lineBuffer.indexOf('\n\n');
          if (sep < 0) break;
          final block = lineBuffer.substring(0, sep);
          lineBuffer = lineBuffer.substring(sep + 2);
          if (block.trim().isEmpty) continue;
          for (final ev in parseBlock(block)) {
            yield ev;
          }
        }
      }
      if (lineBuffer.trim().isNotEmpty) {
        for (final ev in parseBlock(lineBuffer)) {
          yield ev;
        }
      }
      if (!emittedDone && textBuffer.isNotEmpty) {
        final full = textBuffer.toString();
        final fallback = AiChatResponse(
          text: full,
          model: currentModel,
          provider: currentProvider,
          keyName: '',
          finishReason: 'stop',
          usage: const AiUsage(
            promptTokens: 0,
            completionTokens: 0,
            totalTokens: 0,
          ),
          latencyMs: 0,
          attempts: currentAttempts,
          cached: currentCached,
          hedged: currentHedged,
        );
        yield AiStreamEvent(
          type: AiStreamEventType.done,
          accumulatedText: full,
          provider: currentProvider,
          model: currentModel,
          attempts: currentAttempts,
          cached: currentCached,
          hedged: currentHedged,
          response: fallback,
        );
      }
    } on TimeoutException {
      throw const AiTeacherException('stream_timeout', stopFallback: true);
    } finally {
      unawaited(onUsage?.call() ?? Future<void>.value());
    }
  }
}
