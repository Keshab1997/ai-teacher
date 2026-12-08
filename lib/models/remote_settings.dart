import '../app_config.dart';

/// Admin-editable runtime configuration (welcome video, notice banner, free-tier
/// meters, maintenance mode, feature switches and screen copy).
///
/// This is the **single control plane**: the admin console writes it to
/// `public.app_config`, and every student device reads the same row on launch.
/// Nothing here is a build-time constant — if a switch is in this class, flipping
/// it in the admin console changes every installed app on its next start.
///
/// Local-first: the admin console saves instantly on the device and pushes to
/// Supabase when a session is available; [TeacherServices] keeps the last
/// fetched copy so the app still opens offline.
class RemoteAppSettings {
  const RemoteAppSettings({
    this.welcomeVideoUrl = '',
    this.noticeEn = '',
    this.noticeBn = '',
    this.freeScansPerDay = AppConfig.freeScansPerDay,
    this.freeDoubtsPerDay = AppConfig.freeDoubtsPerDay,
    this.maintenanceMode = false,
    this.aiEnabled = true,
    this.aiEnabledNoticeEn = '',
    this.aiEnabledNoticeBn = '',
    this.premiumEnabled = false,
    this.paywallEnabled = false,
    this.homeTitleEn = '',
    this.homeTitleBn = '',
    this.homeTaglineEn = '',
    this.homeTaglineBn = '',
    this.authTitleEn = '',
    this.authTitleBn = '',
    this.authSubtitleEn = '',
    this.authSubtitleBn = '',
    this.guestLoginEnabled = true,
    this.realtimeSearchEnabled = true,
    this.hubWebSearchEnabled = true,
    this.boardCalendarBn = '',
    this.boardCalendarEn = '',
    this.syllabusOverride = '',
    this.updatedAtIso = '',
    this.updatedBy = '',
  });

  final String welcomeVideoUrl;
  final String noticeEn;
  final String noticeBn;

  /// Free scans per student per day. `-1` = unlimited, `0` = feature locked.
  final int freeScansPerDay;

  /// Free doubts per student per day. `-1` = unlimited, `0` = feature locked.
  final int freeDoubtsPerDay;

  final bool maintenanceMode;

  // ── AI / cost ───────────────────────────────────────────────────────────────

  /// Cost kill switch. `false` closes every AI entry point in the app.
  final bool aiEnabled;
  final String aiEnabledNoticeEn;
  final String aiEnabledNoticeBn;

  // ── Monetisation ────────────────────────────────────────────────────────────

  /// Shows the Premium tab at all. Sheets is free-first, so this defaults off.
  final bool premiumEnabled;

  /// Shows the paywall's purchase buttons. Ignored when [premiumEnabled] is off.
  final bool paywallEnabled;

  // ── Home screen copy (empty = keep the built-in string) ─────────────────────

  final String homeTitleEn;
  final String homeTitleBn;
  final String homeTaglineEn;
  final String homeTaglineBn;

  // ── Login screen copy (empty = keep the built-in string) ────────────────────

  final String authTitleEn;
  final String authTitleBn;
  final String authSubtitleEn;
  final String authSubtitleBn;

  /// "Continue as guest" is the fastest way in; an admin may still close it.
  final bool guestLoginEnabled;

  /// Live news lookup for time-sensitive questions (Google News, 12 h cache).
  final bool realtimeSearchEnabled;

  /// Gemini Google-Search grounding through the AI Key Hub (vs Google News).
  final bool hubWebSearchEnabled;

  /// Exam calendar / routine in Bangla, injected into Deepa's prompt — empty = unused.
  final String boardCalendarBn;

  /// Exam calendar / routine in English, injected into Deepa's prompt — empty = unused.
  final String boardCalendarEn;

  /// Admin override for the bundled textbook contents
  /// (`assets/syllabus/wbbse.json` / `nctb.json`), same JSON shape — empty = bundled list only.
  final String syllabusOverride;

  final String updatedAtIso;
  final String updatedBy;

  bool get hasNotice =>
      noticeEn.trim().isNotEmpty || noticeBn.trim().isNotEmpty;

  /// True when the AI is off and there is something to tell the student.
  bool get hasAiNotice =>
      !aiEnabled &&
      (aiEnabledNoticeEn.trim().isNotEmpty ||
          aiEnabledNoticeBn.trim().isNotEmpty);

  /// `-1` means the meter never runs out. Used by the meter widgets.
  static bool isUnlimited(int perDay) => perDay < 0;

  factory RemoteAppSettings.fromJson(Map<String, dynamic> json) {
    int readInt(String key, int fallback) {
      final value = json[key];
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? fallback;
      return fallback;
    }

    String readText(String key) => json[key] as String? ?? '';

    bool readBool(String key, bool fallback) {
      final value = json[key];
      if (value is bool) return value;
      if (value is String) return value.toLowerCase() == 'true';
      return fallback;
    }

    return RemoteAppSettings(
      welcomeVideoUrl: readText('welcome_video_url'),
      noticeEn: readText('notice_en'),
      noticeBn: readText('notice_bn'),
      freeScansPerDay: readInt('free_scans_per_day', AppConfig.freeScansPerDay),
      freeDoubtsPerDay:
          readInt('free_doubts_per_day', AppConfig.freeDoubtsPerDay),
      maintenanceMode: readBool('maintenance_mode', false),
      aiEnabled: readBool('ai_enabled', true),
      aiEnabledNoticeEn: readText('ai_enabled_notice_en'),
      aiEnabledNoticeBn: readText('ai_enabled_notice_bn'),
      premiumEnabled: readBool('premium_enabled', false),
      paywallEnabled: readBool('paywall_enabled', false),
      homeTitleEn: readText('home_title_en'),
      homeTitleBn: readText('home_title_bn'),
      homeTaglineEn: readText('home_tagline_en'),
      homeTaglineBn: readText('home_tagline_bn'),
      authTitleEn: readText('auth_title_en'),
      authTitleBn: readText('auth_title_bn'),
      authSubtitleEn: readText('auth_subtitle_en'),
      authSubtitleBn: readText('auth_subtitle_bn'),
      guestLoginEnabled: readBool('guest_login_enabled', true),
      realtimeSearchEnabled: readBool('realtime_search_enabled', true),
      hubWebSearchEnabled: readBool('hub_web_search_enabled', true),
      boardCalendarBn: readText('board_calendar_bn'),
      boardCalendarEn: readText('board_calendar_en'),
      syllabusOverride: readText('syllabus_override'),
      updatedAtIso: readText('updated_at'),
      updatedBy: readText('updated_by'),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'welcome_video_url': welcomeVideoUrl,
        'notice_en': noticeEn,
        'notice_bn': noticeBn,
        'free_scans_per_day': freeScansPerDay,
        'free_doubts_per_day': freeDoubtsPerDay,
        'maintenance_mode': maintenanceMode,
        'ai_enabled': aiEnabled,
        'ai_enabled_notice_en': aiEnabledNoticeEn,
        'ai_enabled_notice_bn': aiEnabledNoticeBn,
        'premium_enabled': premiumEnabled,
        'paywall_enabled': paywallEnabled,
        'home_title_en': homeTitleEn,
        'home_title_bn': homeTitleBn,
        'home_tagline_en': homeTaglineEn,
        'home_tagline_bn': homeTaglineBn,
        'auth_title_en': authTitleEn,
        'auth_title_bn': authTitleBn,
        'auth_subtitle_en': authSubtitleEn,
        'auth_subtitle_bn': authSubtitleBn,
        'guest_login_enabled': guestLoginEnabled,
        'realtime_search_enabled': realtimeSearchEnabled,
        'hub_web_search_enabled': hubWebSearchEnabled,
        'board_calendar_bn': boardCalendarBn,
        'board_calendar_en': boardCalendarEn,
        'syllabus_override': syllabusOverride,
        'updated_at': updatedAtIso,
        'updated_by': updatedBy,
      };

  RemoteAppSettings copyWith({
    String? welcomeVideoUrl,
    String? noticeEn,
    String? noticeBn,
    int? freeScansPerDay,
    int? freeDoubtsPerDay,
    bool? maintenanceMode,
    bool? aiEnabled,
    String? aiEnabledNoticeEn,
    String? aiEnabledNoticeBn,
    bool? premiumEnabled,
    bool? paywallEnabled,
    String? homeTitleEn,
    String? homeTitleBn,
    String? homeTaglineEn,
    String? homeTaglineBn,
    String? authTitleEn,
    String? authTitleBn,
    String? authSubtitleEn,
    String? authSubtitleBn,
    bool? guestLoginEnabled,
    bool? realtimeSearchEnabled,
    bool? hubWebSearchEnabled,
    String? boardCalendarBn,
    String? boardCalendarEn,
    String? syllabusOverride,
    String? updatedAtIso,
    String? updatedBy,
  }) {
    return RemoteAppSettings(
      welcomeVideoUrl: welcomeVideoUrl ?? this.welcomeVideoUrl,
      noticeEn: noticeEn ?? this.noticeEn,
      noticeBn: noticeBn ?? this.noticeBn,
      freeScansPerDay: freeScansPerDay ?? this.freeScansPerDay,
      freeDoubtsPerDay: freeDoubtsPerDay ?? this.freeDoubtsPerDay,
      maintenanceMode: maintenanceMode ?? this.maintenanceMode,
      aiEnabled: aiEnabled ?? this.aiEnabled,
      aiEnabledNoticeEn: aiEnabledNoticeEn ?? this.aiEnabledNoticeEn,
      aiEnabledNoticeBn: aiEnabledNoticeBn ?? this.aiEnabledNoticeBn,
      premiumEnabled: premiumEnabled ?? this.premiumEnabled,
      paywallEnabled: paywallEnabled ?? this.paywallEnabled,
      homeTitleEn: homeTitleEn ?? this.homeTitleEn,
      homeTitleBn: homeTitleBn ?? this.homeTitleBn,
      homeTaglineEn: homeTaglineEn ?? this.homeTaglineEn,
      homeTaglineBn: homeTaglineBn ?? this.homeTaglineBn,
      authTitleEn: authTitleEn ?? this.authTitleEn,
      authTitleBn: authTitleBn ?? this.authTitleBn,
      authSubtitleEn: authSubtitleEn ?? this.authSubtitleEn,
      authSubtitleBn: authSubtitleBn ?? this.authSubtitleBn,
      guestLoginEnabled: guestLoginEnabled ?? this.guestLoginEnabled,
      realtimeSearchEnabled:
          realtimeSearchEnabled ?? this.realtimeSearchEnabled,
      hubWebSearchEnabled: hubWebSearchEnabled ?? this.hubWebSearchEnabled,
      boardCalendarBn: boardCalendarBn ?? this.boardCalendarBn,
      boardCalendarEn: boardCalendarEn ?? this.boardCalendarEn,
      syllabusOverride: syllabusOverride ?? this.syllabusOverride,
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }
}
