import '../app_config.dart';

/// Admin-editable runtime configuration (welcome video, notice banner, free-tier
/// meters, maintenance mode). Local-first: the admin console saves instantly on
/// the device and pushes to Supabase when a session is available.
class RemoteAppSettings {
  const RemoteAppSettings({
    this.welcomeVideoUrl = '',
    this.noticeEn = '',
    this.noticeBn = '',
    this.freeScansPerDay = AppConfig.freeScansPerDay,
    this.freeDoubtsPerDay = AppConfig.freeDoubtsPerDay,
    this.maintenanceMode = false,
    this.updatedAtIso = '',
    this.updatedBy = '',
  });

  final String welcomeVideoUrl;
  final String noticeEn;
  final String noticeBn;
  final int freeScansPerDay;
  final int freeDoubtsPerDay;
  final bool maintenanceMode;
  final String updatedAtIso;
  final String updatedBy;

  bool get hasNotice =>
      noticeEn.trim().isNotEmpty || noticeBn.trim().isNotEmpty;

  factory RemoteAppSettings.fromJson(Map<String, dynamic> json) {
    int readInt(String key, int fallback) {
      final value = json[key];
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value) ?? fallback;
      return fallback;
    }

    return RemoteAppSettings(
      welcomeVideoUrl: json['welcome_video_url'] as String? ?? '',
      noticeEn: json['notice_en'] as String? ?? '',
      noticeBn: json['notice_bn'] as String? ?? '',
      freeScansPerDay: readInt('free_scans_per_day', AppConfig.freeScansPerDay),
      freeDoubtsPerDay:
          readInt('free_doubts_per_day', AppConfig.freeDoubtsPerDay),
      maintenanceMode: json['maintenance_mode'] as bool? ?? false,
      updatedAtIso: json['updated_at'] as String? ?? '',
      updatedBy: json['updated_by'] as String? ?? '',
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'welcome_video_url': welcomeVideoUrl,
        'notice_en': noticeEn,
        'notice_bn': noticeBn,
        'free_scans_per_day': freeScansPerDay,
        'free_doubts_per_day': freeDoubtsPerDay,
        'maintenance_mode': maintenanceMode,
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
      updatedAtIso: updatedAtIso ?? this.updatedAtIso,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }
}
