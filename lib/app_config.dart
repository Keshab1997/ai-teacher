import 'package:flutter/material.dart';

/// Central app identity, branding, remote config metadata and monetisation
/// constants. Nothing here is a secret: API keys live in the Supabase Edge
/// Function environment, never in the client.
class AppConfig {
  const AppConfig._();

  static const String appName = 'AI Teacher';
  static const String taglineEn =
      'Scan a page. Ask a question. Madam explains.';
  static const String taglineBn =
      'বইয়ের পাতা তুলুন, প্রশ্ন করুন — ম্যাডাম বুঝিয়ে দেবেন।';
  static const String packageId = 'com.keshabstudios.aiteacher';
  static const Color seedColor = Color(0xFF2F3AA8);
  static const String pulseConfigUrl =
      'https://raw.githubusercontent.com/Keshab1997/ai-teacher/main/pulse.json';
  static const String privacyPolicyUrl =
      'https://github.com/Keshab1997/ai-teacher/blob/main/PRIVACY_POLICY.md';
  static const String supportEmail = 'support@example.com';
  static const bool defaultBangla = true;

  /// Play Store subscription / unlock product ids passed to the billing backend.
  static const String planMonthly = 'ai_teacher_premium_monthly';
  static const String planYearly = 'ai_teacher_premium_yearly';

  /// Display prices shown before Play Billing resolves the real ones.
  static const String priceMonthly = '₹99';
  static const String priceYearly = '₹799';

  /// Supabase project (anon key is public by design; RLS + Edge Functions are
  /// the security boundary). Filled in from the Supabase dashboard.
  static const String supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: '',
  );
  static const String supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: '',
  );

  /// Dashboard link only. Server Hub credentials never compile into the app.
  static const String aiHubAppId = 'server-managed';
  static const String aiHubDashboardUrl = 'https://ai-key-hub-pi.vercel.app';

  /// Client can detect proxy configuration, not the server's secret health.
  static bool get aiHubConfigured =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Legacy adapter configuration retained for compatibility/tests only.
  /// Production routing never selects this endpoint.
  static const String aiExplainEndpoint = String.fromEnvironment(
    'AI_EXPLAIN_ENDPOINT',
    defaultValue: '',
  );

  /// Welcome video streamed on first launch (Supabase Storage or any CDN).
  static const String welcomeVideoUrl = String.fromEnvironment(
    'WELCOME_VIDEO_URL',
    defaultValue: '',
  );

  /// Legacy setting retained for compatibility; ignored by production routing.
  static const String aiBackendMode = String.fromEnvironment(
    'AI_BACKEND',
    defaultValue: 'auto',
  );

  /// Free-tier meters. Premium removes both limits.
  static const int freeScansPerDay = 3;
  static const int freeDoubtsPerDay = 2;
}
