import 'package:flutter/material.dart';
import 'package:local_vault_backup/local_vault_backup.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_config.dart';

/// The languages the UI is actually written in.
///
/// Bengali is listed first because it is the default for the home market, but the
/// app is launching globally, so English is a first-class locale rather than a
/// fallback: a student whose phone is set to हिन्दी or العربية gets English (and
/// correct Material date pickers) instead of a half-Bangla screen.
const List<Locale> kTeacherLocales = <Locale>[
  Locale('bn'),
  Locale('en'),
];

/// Persists user UI preferences (ThemeMode & EN/বাংলা language) locally via
/// [SharedPreferences], with an in-memory constructor for fast offline tests
/// and a ready-made [VaultBackupEngine] adapter for encrypted backups.
class AppPreferences extends ChangeNotifier {
  AppPreferences._({
    required SharedPreferences? prefs,
    required ThemeMode themeMode,
    required bool isBangla,
  })  : _prefs = prefs,
        _themeMode = themeMode,
        _isBangla = isBangla;

  /// Ephemeral preferences for widget tests and local screenshot rendering.
  factory AppPreferences.inMemory({
    ThemeMode themeMode = ThemeMode.system,
    bool isBangla = AppConfig.defaultBangla,
  }) {
    return AppPreferences._(
      prefs: null,
      themeMode: themeMode,
      isBangla: isBangla,
    );
  }

  static const String _themeKey = 'app_theme_mode';
  static const String _banglaKey = 'app_is_bangla';
  static const String _accountPromptKey = 'app_account_prompt_seen';

  final SharedPreferences? _prefs;
  ThemeMode _themeMode;
  bool _isBangla;

  ThemeMode get themeMode => _themeMode;
  bool get isBangla => _isBangla;

  /// The language the UI should render in right now.
  Locale get locale => Locale(_isBangla ? 'bn' : 'en');

  /// True once the student has seen the sign-in / guest screen on first launch.
  bool get accountPromptSeen => _prefs?.getBool(_accountPromptKey) ?? false;

  Future<void> markAccountPromptSeen() async {
    await _prefs?.setBool(_accountPromptKey, true);
    notifyListeners();
  }

  /// Loads persisted preferences from [SharedPreferences].
  ///
  /// When the student has never picked a language, the **device locale** decides,
  /// not a hardcoded default: a phone set to English should open in English even
  /// though this app ships Bangla-first. [deviceLocales] is only used for that
  /// first-run decision and is ignored once a choice is stored.
  static Future<AppPreferences> load({List<Locale>? deviceLocales}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedTheme = prefs.getString(_themeKey);
      final themeMode = _parseThemeMode(savedTheme);
      final isBangla = prefs.getBool(_banglaKey) ??
          _localeSuggestsBangla(deviceLocales) ??
          AppConfig.defaultBangla;
      return AppPreferences._(
        prefs: prefs,
        themeMode: themeMode,
        isBangla: isBangla,
      );
    } catch (_) {
      return AppPreferences.inMemory();
    }
  }

  /// `null` when the device locale says nothing about Bangla vs English, so the
  /// caller can fall back to the build default.
  static bool? _localeSuggestsBangla(List<Locale>? deviceLocales) {
    if (deviceLocales == null || deviceLocales.isEmpty) return null;
    for (final Locale locale in deviceLocales) {
      if (locale.languageCode == 'bn') return true;
      // A device set to English (or any non-Bangla language) is served English,
      // because English is the app's other complete locale.
      if (locale.languageCode == 'en') return false;
    }
    return false;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _prefs?.setString(_themeKey, mode.name);
  }

  Future<void> setBangla(bool value) async {
    if (_isBangla == value) return;
    _isBangla = value;
    notifyListeners();
    await _prefs?.setBool(_banglaKey, value);
  }

  Future<void> toggleBangla() => setBangla(!_isBangla);

  Future<void> cycleTheme() {
    switch (_themeMode) {
      case ThemeMode.system:
        return setThemeMode(ThemeMode.dark);
      case ThemeMode.dark:
        return setThemeMode(ThemeMode.light);
      case ThemeMode.light:
        return setThemeMode(ThemeMode.system);
    }
  }

  /// Exports local preferences (extend with app database tables in new apps).
  Future<Map<String, dynamic>> exportVaultData() async {
    return <String, dynamic>{_themeKey: _themeMode.name, _banglaKey: _isBangla};
  }

  /// Restores preferences from a verified [local_vault_backup] payload.
  Future<void> importVaultData(Map<String, dynamic> payload) async {
    if (payload.containsKey(_themeKey)) {
      await setThemeMode(_parseThemeMode(payload[_themeKey] as String?));
    }
    if (payload[_banglaKey] is bool) {
      await setBangla(payload[_banglaKey] as bool);
    }
  }

  /// Ready-to-use offline encrypted backup & restore engine for
  /// preferences-only callers (schema v1). The full study vault — preferences
  /// plus owner-scoped Hive study records — uses `StudyVaultBackup` (schema
  /// v2), which migrates these v1 backups on restore.
  VaultBackupEngine createVaultEngine() {
    return VaultBackupEngine(
      appId: AppConfig.packageId,
      schemaVersion: 1,
      adapter: CallbackVaultAdapter(
        onExport: exportVaultData,
        onImport: importVaultData,
      ),
    );
  }

  static ThemeMode _parseThemeMode(String? raw) {
    switch (raw) {
      case 'light':
        return ThemeMode.light;
      case 'dark':
        return ThemeMode.dark;
      default:
        return ThemeMode.system;
    }
  }
}
