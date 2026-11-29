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
  Future<AiChatResponse> complete(
      {required List<AiMessage> messages,
      required String action,
      String? studyId}) async {
    final s = session;
    if (s == null || !s.isConfigured) {
      throw const AiTeacherException('Server AI is not configured.',
          needsConfiguration: true, stopFallback: true);
    }
    final previous = s.userId;
    if (!await s.ensureSession()) {
      throw const AiTeacherException('Sign in to use AI.', stopFallback: true);
    }
    final owner = s.userId;
    if (previous != null && previous != owner) {
      throw const AiTeacherException('Account changed. Reopen this lesson.',
          stopFallback: true);
    }
    final requestId = ScanStore.newId();
    final response = await _client
        .post(Uri.parse('${s.supabaseUrl}/functions/v1/teacher-ai'),
            headers: {
              'Content-Type': 'application/json',
              'apikey': s.anonKey,
              'Authorization': 'Bearer ${s.accessToken}'
            },
            body: jsonEncode({
              'request_id': requestId,
              'study_id': studyId ?? requestId,
              'action': action,
              'messages': messages.map((m) => m.toJson()).toList()
            }))
        .timeout(const Duration(seconds: 140))
        .whenComplete(() {
      unawaited(onUsage?.call() ?? Future<void>.value());
    });
    if (owner != s.userId) {
      throw const AiTeacherException('Account changed. Reopen this lesson.',
          stopFallback: true);
    }
    final row = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode != 200) {
      throw AiTeacherException('${row['error'] ?? 'ai_unavailable'}',
          needsConfiguration: row['error'] == 'server_not_configured',
          stopFallback: true);
    }
    return AiChatResponse.fromJson(row);
  }
}
