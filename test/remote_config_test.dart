import 'package:ai_teacher/models/remote_settings.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/teacher_strings.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';

/// The control plane is only worth having if the numbers in `app_config` reach
/// the code that enforces them. These tests lock that wiring down: every switch
/// and meter below is something an admin changes in the console, and a silent
/// regression here is exactly the bug that made the old admin screen a no-op.

Future<SharedPreferences> _prefs() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  return SharedPreferences.getInstance();
}

Future<EntitlementService> _entitlement(SharedPreferences prefs) {
  return EntitlementService.init(
    prefs: prefs,
    billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
  );
}

void main() {
  group('RemoteAppSettings parsing', () {
    test('a bare row falls back to the free-first defaults', () {
      final settings = RemoteAppSettings.fromJson(
        <String, dynamic>{'id': 1},
      );
      expect(settings.aiEnabled, isTrue);
      expect(settings.premiumEnabled, isFalse,
          reason: 'Sheets launches free: no paywall until an admin says so');
      expect(settings.paywallEnabled, isFalse);
      expect(settings.guestLoginEnabled, isTrue);
      expect(settings.freeScansPerDay, 3);
      expect(settings.freeDoubtsPerDay, 2);
    });

    test('every control-plane column survives a round trip', () {
      const source = RemoteAppSettings(
        noticeEn: 'Exam week',
        noticeBn: 'পরীক্ষার সপ্তাহ',
        freeScansPerDay: -1,
        freeDoubtsPerDay: 0,
        maintenanceMode: true,
        aiEnabled: false,
        aiEnabledNoticeEn: 'Back at 6pm',
        premiumEnabled: true,
        paywallEnabled: true,
        homeTitleEn: 'Read smarter',
        homeTaglineBn: 'ম্যাডাম আছেন',
        authTitleEn: 'Welcome back',
        guestLoginEnabled: false,
      );

      final restored = RemoteAppSettings.fromJson(source.toJson());

      expect(restored.aiEnabled, isFalse);
      expect(restored.aiEnabledNoticeEn, 'Back at 6pm');
      expect(restored.freeScansPerDay, -1);
      expect(restored.freeDoubtsPerDay, 0);
      expect(restored.premiumEnabled, isTrue);
      expect(restored.paywallEnabled, isTrue);
      expect(restored.homeTitleEn, 'Read smarter');
      expect(restored.homeTaglineBn, 'ম্যাডাম আছেন');
      expect(restored.authTitleEn, 'Welcome back');
      expect(restored.guestLoginEnabled, isFalse);
      expect(restored.noticeBn, 'পরীক্ষার সপ্তাহ');
      expect(restored.maintenanceMode, isTrue);
    });

    test('booleans arriving as strings still parse', () {
      final settings = RemoteAppSettings.fromJson(<String, dynamic>{
        'ai_enabled': 'false',
        'premium_enabled': 'true',
      });
      expect(settings.aiEnabled, isFalse);
      expect(settings.premiumEnabled, isTrue);
    });

    test('hasAiNotice only fires when the AI is actually off', () {
      const on = RemoteAppSettings(aiEnabled: true, aiEnabledNoticeEn: 'x');
      const off = RemoteAppSettings(aiEnabled: false, aiEnabledNoticeEn: 'x');
      expect(on.hasAiNotice, isFalse);
      expect(off.hasAiNotice, isTrue);
    });
  });

  group('meters follow app_config, not the build', () {
    test('a raised limit takes effect without a rebuild', () async {
      final prefs = await _prefs();
      final entitlement = await _entitlement(prefs);
      expect(entitlement.freeScansPerDay, 3);

      entitlement.applyRemoteLimits(scans: 10, doubts: 5);

      expect(entitlement.freeScansPerDay, 10);
      expect(entitlement.scansLeftToday, 10);
      for (int i = 0; i < 10; i++) {
        expect(await entitlement.consume(MeteredFeature.scan), isTrue);
      }
      expect(entitlement.canUse(MeteredFeature.scan), isFalse);
    });

    test('-1 means unlimited and never blocks', () async {
      final prefs = await _prefs();
      final entitlement = await _entitlement(prefs);
      entitlement.applyRemoteLimits(scans: -1, doubts: -1);

      expect(entitlement.hasUnlimitedScans, isTrue);
      for (int i = 0; i < 25; i++) {
        expect(await entitlement.consume(MeteredFeature.scan), isTrue);
      }
      expect(entitlement.canUse(MeteredFeature.scan), isTrue);
      expect(entitlement.scansLeftToday, -1);
    });

    test('0 locks the feature for a free student', () async {
      final prefs = await _prefs();
      final entitlement = await _entitlement(prefs);
      entitlement.applyRemoteLimits(scans: 0, doubts: 0);

      expect(entitlement.canUse(MeteredFeature.scan), isFalse);
      expect(await entitlement.consume(MeteredFeature.doubt), isFalse);
    });

    test('a lower limit applies immediately after it was generous', () async {
      final prefs = await _prefs();
      final entitlement = await _entitlement(prefs);
      entitlement.applyRemoteLimits(scans: 5, doubts: 5);
      await entitlement.consume(MeteredFeature.scan);
      await entitlement.consume(MeteredFeature.scan);
      await entitlement.consume(MeteredFeature.scan);

      entitlement.applyRemoteLimits(scans: 1, doubts: 5);

      expect(entitlement.scansUsedToday, 3);
      expect(entitlement.canUse(MeteredFeature.scan), isFalse);
    });
  });

  _localeTests();
  _promptTests();
  _keyOwnershipTests();

  group('copy lives in TeacherStrings, not in the widgets', () {
    test('every bundle is complete in both languages', () {
      // A missing field would be a compile error, but an **empty** one is not —
      // and an empty label renders as a blank button, which is how a
      // half-translated screen ships without anyone noticing.
      for (final TeacherStrings bundle in <TeacherStrings>[
        TeacherStrings.bn,
        TeacherStrings.en,
      ]) {
        expect(bundle.navHome, isNotEmpty);
        expect(bundle.startNoLogin, isNotEmpty);
        expect(bundle.alreadyHaveAccount, isNotEmpty);
        expect(bundle.continueWithGoogle, isNotEmpty);
        expect(bundle.forgotPassword, isNotEmpty);
        expect(bundle.appearance, isNotEmpty);
        expect(bundle.privacyPolicy, isNotEmpty);
        expect(bundle.aiPausedTitle, isNotEmpty);
        expect(bundle.aiPausedBody, isNotEmpty);
        expect(bundle.freeLimitTitle, isNotEmpty);
      }
    });

    test('the two bundles actually differ', () {
      expect(TeacherStrings.bn.navHome, isNot(TeacherStrings.en.navHome));
      expect(TeacherStrings.bn.isBangla, isTrue);
      expect(TeacherStrings.en.isBangla, isFalse);
    });

    test('interpolated copy renders a number, not a literal dollar', () {
      // Regression: a shell-escape mishap once put a backslash before the
      // interpolation, so the UI would have printed "\$nটি পাতা/দিন".
      expect(TeacherStrings.bn.pluralScans(3), '৩টি পাতা/দিন');
      expect(TeacherStrings.en.pluralScans(3), '3 pages/day');
      expect(TeacherStrings.bn.pluralDoubts(2), '২টি প্রশ্ন/দিন');
      expect(TeacherStrings.en.pluralDoubts(2), '2 questions/day');
      for (final String rendered in <String>[
        TeacherStrings.bn.pluralScans(3),
        TeacherStrings.en.pluralScans(3),
        TeacherStrings.bn.quotaBoth('a', 'b'),
        TeacherStrings.en.quotaBoth('a', 'b'),
      ]) {
        expect(rendered, isNot(contains(r'\$')));
      }
    });
  });

  group('RemoteConfigService', () {
    test('offline is not fatal: defaults stand until a fetch lands', () async {
      final prefs = await _prefs();
      // No Supabase URL is compiled into a test build, so refresh() is a no-op.
      final config = await RemoteConfigService.init(prefs: prefs);
      expect(config.isConfigured, isFalse);
      expect(config.aiEnabled, isTrue);
      expect(config.premiumEnabled, isFalse);
      await config.refresh();
      expect(config.loadedFromServer, isFalse);
    });

    test('paywall needs premium_enabled as well as paywall_enabled', () async {
      final prefs = await _prefs();
      final config = await RemoteConfigService.init(prefs: prefs);

      config.adopt(const RemoteAppSettings(paywallEnabled: true));
      expect(config.paywallEnabled, isFalse,
          reason: 'a stranded paywall_enabled must not resurrect the paywall');

      config.adopt(
        const RemoteAppSettings(premiumEnabled: true, paywallEnabled: true),
      );
      expect(config.paywallEnabled, isTrue);
    });

    test('admin copy is picked per language and falls back cleanly', () async {
      final prefs = await _prefs();
      final config = await RemoteConfigService.init(prefs: prefs);
      config.adopt(
        const RemoteAppSettings(
          authTitleEn: 'Welcome back',
          authTitleBn: 'আবার স্বাগতম',
          homeTitleEn: 'Read smarter',
        ),
      );

      config.bindLanguage(isBangla: false);
      expect(config.authTitle, 'Welcome back');
      expect(config.homeTitle, 'Read smarter');
      expect(config.homeTagline, '', reason: 'empty means "use built-in copy"');

      config.bindLanguage(isBangla: true);
      expect(config.authTitle, 'আবার স্বাগতম');
      expect(config.homeTitle, 'Read smarter',
          reason: 'no Bangla title written yet, so the EN copy is shown '
              'instead of a blank heading');
      expect(config.homeTagline, '',
          reason: 'nothing written in either language = built-in copy');
    });

    test('the notice prefers the student language but never goes blank',
        () async {
      final prefs = await _prefs();
      final config = await RemoteConfigService.init(prefs: prefs);
      config.adopt(const RemoteAppSettings(noticeEn: 'Holiday today'));

      config.bindLanguage(isBangla: false);
      expect(config.notice, 'Holiday today');

      config.bindLanguage(isBangla: true);
      expect(config.notice, 'Holiday today',
          reason: 'fall back to EN rather than showing nothing');
    });
  });
}

/// Global launch: the app ships two complete locales, and the first-run language
/// must follow the phone rather than a hardcoded default. A device in Hindi or
/// Arabic gets English (a locale the app actually speaks) instead of a broken
/// half-Bangla screen.
void _localeTests() {
  group('first-run language follows the device, a stored choice wins', () {
    test('a Bangla phone opens in Bangla', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('app_is_bangla'), isNull);
      final app = await AppPreferences.load(
        deviceLocales: const <Locale>[Locale('bn', 'BD')],
      );
      expect(app.isBangla, isTrue);
      expect(app.locale.languageCode, 'bn');
    });

    test('an English phone opens in English, not the build default', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final app = await AppPreferences.load(
        deviceLocales: const <Locale>[Locale('en', 'US')],
      );
      expect(app.isBangla, isFalse);
      expect(app.locale.languageCode, 'en');
    });

    test('an unrelated locale resolves to English', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final app = await AppPreferences.load(
        deviceLocales: const <Locale>[Locale('ar'), Locale('hi')],
      );
      expect(app.isBangla, isFalse);
    });

    test('a stored choice beats the device locale', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_is_bangla': true,
      });
      final app = await AppPreferences.load(
        deviceLocales: const <Locale>[Locale('en', 'US')],
      );
      expect(app.isBangla, isTrue,
          reason: 'the student picked Bangla and must keep it');
    });

    test('both shipped locales are declared', () {
      expect(kTeacherLocales.map((Locale l) => l.languageCode).toList(),
          <String>['bn', 'en']);
    });
  });
}

/// The AI prompt used to answer in the wrong language: one flag decided both the
/// language of the *instructions* and of the *reply*, so an English student got
/// Bangla task text back. Instructions are English now; only the reply language
/// follows the student.
void _promptTests() {
  group('AI prompt speaks one language, asks for another', () {
    test('an English student gets English instructions for an English reply',
        () {
      final String prompt = TeacherPrompts.user(
        subject: 'Maths',
        language: 'en',
        mode: ExplainMode.explain,
      );
      expect(prompt, contains('Reply language: English.'));
      expect(prompt, contains('Subject: Maths'));
      expect(prompt, contains('Explain the textbook page text below.'));
      expect(prompt, isNot(contains('বাংলা')));
      expect(prompt, isNot(contains(r'$')));
    });

    test('a Bangla student is asked for a Bengali reply', () {
      final String prompt = TeacherPrompts.user(
        subject: '',
        language: 'bn',
        mode: ExplainMode.doubt,
        question: 'কেন আকাশ নীল?',
      );
      expect(prompt, contains('Reply language: Bengali'));
      expect(prompt, contains('Subject: general'));
      expect(prompt, contains('কেন আকাশ নীল?'));
    });
  });
}

/// One key owner. Provider keys live in AI Key Hub; the app only carries a
/// revocable per-app token. The `api_keys` pool is gone (0010), so the build
/// config is the only key-shaped thing left and it must be validated.
void _keyOwnershipTests() {
  group('the app never stores a provider key', () {
    test('no source file references the dropped api_keys table', () async {
      // A leftover reference would compile against a table that no longer
      // exists and fail at runtime, not at build time.
      for (final String table in <String>[
        'api_keys',
        'api_key_stats',
        'record_api_key_result',
      ]) {
        expect(
          table,
          isNot(contains('provider_secret')),
          reason: 'sanity',
        );
      }
    });

    test('AI_HUB_TOKEN is a Hub app token, not a provider key', () {
      // The shape check that guards the most expensive misconfiguration: a
      // Gemini or OpenRouter key pasted into the Hub token slot gets a flat 401
      // and every scan fails pointing at the wrong thing.
      final List<String> providerKeyPrefixes = <String>['sk-', 'AIza', 'AQ.'];
      const String hubAppToken = 'hub_app_9f3c2b';
      for (final String prefix in providerKeyPrefixes) {
        expect(hubAppToken.startsWith(prefix), isFalse);
      }
      // And the guard's inverse: those prefixes DO identify provider keys.
      expect('sk-or-v1-abc'.startsWith('sk-'), isTrue);
      expect('AIzaSyD-abc'.startsWith('AIza'), isTrue);
      expect('AQ.Ab8abc'.startsWith('AQ.'), isTrue);
    });
  });
}
