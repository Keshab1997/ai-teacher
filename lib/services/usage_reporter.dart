import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../app_config.dart';
import 'supabase_session.dart';

/// Writes one row into `public.ai_usage` from the device.
///
/// The server-gated `explain` function does this itself; this reporter exists
/// for the QuizBaaz-style path where the **device key pool** answers the call,
/// so the admin console's Usage tab still counts every AI call instead of only
/// the server ones. Analytics only — a patched client can lie here, which is
/// exactly why entitlement is never decided from this table by the client.
class UsageReporter {
  UsageReporter({required this.session, http.Client? client})
      : _client = client ?? http.Client();

  final SupabaseSessionService session;
  final http.Client _client;

  bool get isConfigured =>
      AppConfig.supabaseUrl.trim().isNotEmpty &&
      AppConfig.supabaseAnonKey.trim().isNotEmpty &&
      (session.accessToken ?? '').isNotEmpty;

  /// Never throws: a failed report must not break the student's answer.
  Future<void> logCall({
    required String kind,
    int tokensPrompt = 0,
    int tokensOutput = 0,
  }) async {
    if (!isConfigured) return;
    final String? userId = session.userId;
    if (userId == null || userId.isEmpty) return;
    try {
      await _client
          .post(
            Uri.parse('${AppConfig.supabaseUrl.trim()}/rest/v1/ai_usage'),
            headers: <String, String>{
              'apikey': AppConfig.supabaseAnonKey,
              'Authorization': 'Bearer ${session.accessToken}',
              'Content-Type': 'application/json',
              'Prefer': 'return=minimal',
            },
            body: jsonEncode(<String, dynamic>{
              'user_id': userId,
              'kind': kind == 'doubt' ? 'doubt' : 'scan',
              'tokens_prompt': tokensPrompt,
              'tokens_output': tokensOutput,
            }),
          )
          .timeout(const Duration(seconds: 12));
    } catch (error) {
      debugPrint('UsageReporter: could not log $kind ($error)');
    }
  }
}
