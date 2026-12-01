import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/screens/admin/admin_subscriptions_screen.dart';
import 'package:ai_teacher/services/admin_console_service.dart';
import 'package:ai_teacher/services/admin_demo_data.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

/// The Plans (tab 2) and Usage (tab 3) tabs, on the **preview** console: every
/// row is identifiable (name + `ID 3F9C1E2A` + email), a lapsed plan says
/// EXPIRED instead of disappearing, the heaviest user opens a drill-down sheet,
/// and both tabs export the CSV the owner actually asked for.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<TeacherServices> services() async {
    final AppPulseController pulse = AppPulseController(
        source: MemoryPulseSource(const PulseConfig()),
        storage: InMemoryPulseStorage(),
        appVersion: '1',
        buildNumber: 1);
    final SmartReviewController review = SmartReviewController(
        feedbackSink: MemoryFeedbackSink(),
        storage: InMemoryReviewStorage(),
        storeAdapter: FakeStoreReviewAdapter(),
        appName: 'Test',
        appVersion: '1',
        buildNumber: '1');
    final TeacherServices s = await TeacherServices.forShots(
        preferences: AppPreferences.inMemory(isBangla: false),
        pulseController: pulse,
        reviewController: review);
    s.admin.enableDemoMode();
    return s;
  }

  /// A phone-tall viewport: the console lists are long and a ListView only
  /// builds what is on screen.
  void tall(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// A fresh `ValueKey` per tab: `DefaultTabController` keeps its index when
  /// the widget type at the root is unchanged.
  Widget console(
    TeacherServices s, {
    required int tab,
    required String key,
    double textScale = 1.0,
  }) {
    return TeacherScope(
      services: s,
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (BuildContext context, Widget? child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AdminHomeScreen(
          key: ValueKey<String>(key),
          initialTabIndex: tab,
        ),
      ),
    );
  }

  /// Records what the screens put on the clipboard (`Clipboard.setData`), so a
  /// CSV export can be asserted end to end.
  List<String> clipboardRecorder() {
    final List<String> copied = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform,
            (MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        final Map<dynamic, dynamic>? args =
            call.arguments as Map<dynamic, dynamic>?;
        final String? text = args?['text'] as String?;
        if (text != null) copied.add(text);
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });
    return copied;
  }

  /// The preview's own sample data, read synchronously: awaiting a console
  /// call inside a widget test would wait on the fake clock and never return.
  AdminUsageUser heaviestPreviewUser() {
    return AdminUsageUser.fromJson(
        AdminDemoData().usageTopUsers(days: 14).first);
  }

  String previewText(WidgetTester tester) {
    final SelectableText preview =
        tester.widget<SelectableText>(find.byType(SelectableText).last);
    return preview.data ?? '';
  }

  group('Plans tab (preview console)', () {
    testWidgets('every row carries the id chip, the email and a platform chip',
        (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(console(s, tab: 2, key: 'plans-ids'));
      await tester.pumpAndSettle();

      // Nothing asks for a server session: the preview fills the tab.
      expect(find.textContaining('Server session needed'), findsNothing);

      // Name + id + email for the paying student…
      expect(find.text('Riya Das'), findsOneWidget);
      expect(find.text('ID 3F9C1E2A'), findsOneWidget);
      expect(find.textContaining('riya.das@example.com'), findsOneWidget);
      // …and a platform chip that spells the source out.
      expect(find.text('Play'), findsWidgets);
      expect(find.text('Promo'), findsWidgets);
      expect(find.text('ACTIVE'), findsWidgets);
      // The one-tap actions live on the row itself.
      expect(find.byTooltip('Extend 30d'), findsWidgets);
      expect(find.byTooltip('Revoke'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a lapsed plan shows an explicit Expired state, and extends',
        (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(console(s, tab: 2, key: 'plans-expired'));
      await tester.pumpAndSettle();

      // The default 'Valid now' preset hides lapsed plans: that is the point.
      expect(find.text('EXPIRED'), findsNothing);

      await tester
          .tap(find.byKey(const ValueKey<String>('plans-preset-expired')));
      await tester.pumpAndSettle();

      // Sadia's promo ran out (promo_30d, 44 days ago) — she stays listed, with
      // her id and an explicit EXPIRED chip.
      expect(find.text('Sadia Islam'), findsOneWidget);
      expect(find.text('ID C47D0B58'), findsOneWidget);
      expect(find.text('EXPIRED'), findsWidgets);
      expect(find.textContaining('Ended'), findsWidgets);

      final Finder sadia = find.ancestor(
        of: find.text('Sadia Islam'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: sadia, matching: find.text('EXPIRED')),
        findsOneWidget,
      );
      // An expired row can be revived…
      final Finder extend =
          find.descendant(of: sadia, matching: find.byTooltip('Extend 30d'));
      expect(extend, findsOneWidget);
      // …and has nothing left to revoke.
      expect(
        find.descendant(of: sadia, matching: find.byTooltip('Revoke')),
        findsNothing,
      );

      await tester.ensureVisible(extend);
      await tester.tap(extend);
      await tester.pumpAndSettle();
      expect(find.textContaining('gets premium until'), findsOneWidget);
      await tester.tap(find.text('Extend 30d').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('now valid until'), findsOneWidget);

      // She is premium now, so she leaves the Expired preset…
      expect(find.text('Sadia Islam'), findsNothing);
      // …and shows up as ACTIVE under Valid now, with an end date ahead.
      await tester
          .tap(find.byKey(const ValueKey<String>('plans-preset-validNow')));
      await tester.pumpAndSettle();
      final Finder revived = find.ancestor(
        of: find.text('Sadia Islam'),
        matching: find.byType(ListTile),
      );
      expect(revived, findsOneWidget);
      expect(
        find.descendant(of: revived, matching: find.text('ACTIVE')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Export CSV copies the id and previews the same text',
        (WidgetTester tester) async {
      tall(tester);
      final List<String> copied = clipboardRecorder();
      final TeacherServices s = await services();
      await tester.pumpWidget(console(s, tab: 2, key: 'plans-csv'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('plans-export-csv')));
      await tester.pumpAndSettle();

      expect(copied, hasLength(1));
      final String csv = copied.single;
      expect(csv.split('\n').first,
          'user_id,name,email,plan_id,platform,is_active,expires_at');
      expect(csv, contains('3f9c1e2a-7b4d-4c8e-9a10-2e5b8c1d4a01'));
      expect(csv, contains('riya.das@example.com'));
      expect(csv, contains('ai_teacher_premium_yearly,play,true,'));
      // The preview dialog shows exactly what landed on the clipboard.
      expect(previewText(tester), csv);

      await tester.tap(find.text('Copied — close'));
      await tester.pumpAndSettle();
      expect(find.text('Copied — close'), findsNothing);
    });
  });

  group('Usage tab (preview console)', () {
    testWidgets('heaviest users carry the id chip and open a drill-down sheet',
        (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      final AdminUsageUser heaviest = heaviestPreviewUser();

      await tester.pumpWidget(console(s, tab: 3, key: 'usage-ids'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Server session needed'), findsNothing);
      expect(find.text('Heaviest users'), findsOneWidget);
      expect(find.text('ID ${heaviest.studentId}'), findsWidgets);
      expect(
        find.text(heaviest.email.isEmpty ? 'No email on file' : heaviest.email),
        findsWidgets,
      );
      // The range chips stay.
      expect(find.text('7d'), findsOneWidget);
      expect(find.text('14d'), findsOneWidget);
      expect(find.text('30d'), findsOneWidget);

      // Tap the top row → the student sheet, with the full id.
      final Finder row = find.byKey(const ValueKey<String>('usage-top-0'));
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();

      expect(find.text('Copy student id'), findsOneWidget);
      expect(find.text('Copy email'), findsOneWidget);
      expect(find.textContaining(heaviest.userId), findsWidgets);
      expect(find.text('Scans'), findsWidgets);
      expect(find.text('Doubts'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('copying the id from the sheet uses the full UUID',
        (WidgetTester tester) async {
      tall(tester);
      final List<String> copied = clipboardRecorder();
      final TeacherServices s = await services();
      final AdminUsageUser heaviest = heaviestPreviewUser();

      await tester.pumpWidget(console(s, tab: 3, key: 'usage-copy'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('usage-top-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy student id'));
      await tester.pumpAndSettle();

      expect(copied, contains(heaviest.userId));
      expect(heaviest.userId, hasLength(36));
    });

    testWidgets('both tables export CSV with the heavy user ids in them',
        (WidgetTester tester) async {
      tall(tester);
      final List<String> copied = clipboardRecorder();
      final TeacherServices s = await services();
      final AdminUsageUser heaviest = heaviestPreviewUser();

      await tester.pumpWidget(console(s, tab: 3, key: 'usage-csv'));
      await tester.pumpAndSettle();

      final Finder dailyCsv =
          find.byKey(const ValueKey<String>('usage-daily-csv'));
      await tester.ensureVisible(dailyCsv);
      await tester.tap(dailyCsv);
      await tester.pumpAndSettle();
      expect(copied, hasLength(1));
      expect(copied.single.split('\n').first,
          'day,scans,doubts,tokens_prompt,tokens_output,tokens,users');
      expect(copied.single.split('\n').length, 15, reason: '14 days + header');
      expect(previewText(tester), copied.single);
      await tester.tap(find.text('Copied — close'));
      await tester.pumpAndSettle();

      final Finder usersCsv =
          find.byKey(const ValueKey<String>('usage-users-csv'));
      await tester.ensureVisible(usersCsv);
      await tester.tap(usersCsv);
      await tester.pumpAndSettle();
      expect(copied, hasLength(2));
      final String users = copied.last;
      expect(users.split('\n').first,
          'user_id,name,email,class_level,plan,scans,doubts,tokens');
      // Ten heaviest users, each row starting with the full UUID support needs.
      expect(users.split('\n').length, 11);
      expect(users, contains(heaviest.userId));
      expect(previewText(tester), users);

      // Every exported row parses as seven-ish columns — no stray commas.
      for (final String line in users.split('\n')) {
        expect(line.split(',').length, 8, reason: line);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('Plans — expiry presets', () {
    /// One subscription row with just the fields the presets look at.
    AdminSubscriptionRow row(
      String id, {
      bool active = true,
      bool valid = true,
      DateTime? expires,
    }) {
      return AdminSubscriptionRow(
        userId: id,
        displayName: id,
        email: '$id@example.com',
        planId: 'plan_30d',
        platform: 'manual',
        isActive: active,
        stillValid: valid,
        expiresAt: expires,
      );
    }

    test('each preset picks exactly its window', () {
      final DateTime now = DateTime.utc(2026, 12, 1, 12);
      final List<AdminSubscriptionRow> rows = <AdminSubscriptionRow>[
        row('in-3d', expires: now.add(const Duration(days: 3))),
        row('exactly-7d', expires: now.add(const Duration(days: 7))),
        row('in-20d', expires: now.add(const Duration(days: 20))),
        row('in-200d', expires: now.add(const Duration(days: 200))),
        row('yesterday',
            valid: false, expires: now.subtract(const Duration(days: 1))),
        row('lifetime', expires: null),
        row('inactive-null', active: false, valid: false, expires: null),
      ];
      List<String> ids(PlanPreset preset) => applyPlanPreset(rows, preset, now)
          .map((AdminSubscriptionRow r) => r.userId)
          .toList();

      // 3 days out: this week and this month, but not "expired".
      expect(ids(PlanPreset.expiring7), <String>['in-3d', 'exactly-7d']);
      expect(ids(PlanPreset.expiring30),
          <String>['in-3d', 'exactly-7d', 'in-20d']);
      // 20 days out: the month window only.
      expect(ids(PlanPreset.expiring7), isNot(contains('in-20d')));
      expect(ids(PlanPreset.expiring30), contains('in-20d'));
      // Expired yesterday: the Expired preset, never a live one.
      expect(ids(PlanPreset.expired), <String>['yesterday']);
      expect(ids(PlanPreset.validNow), isNot(contains('yesterday')));
      expect(ids(PlanPreset.expiring30), isNot(contains('yesterday')));
      // No end date: the lifetime grant, not the switched-off row.
      expect(ids(PlanPreset.noExpiry), <String>['lifetime']);
      // Still-valid plans, whatever their end date.
      expect(ids(PlanPreset.validNow),
          <String>['in-3d', 'exactly-7d', 'in-20d', 'in-200d', 'lifetime']);
      expect(ids(PlanPreset.all), hasLength(rows.length));
      // Every preset except `all` is a strict subset of `all`.
      for (final PlanPreset preset in PlanPreset.values) {
        if (preset == PlanPreset.all) continue;
        expect(applyPlanPreset(rows, preset, now).length,
            lessThanOrEqualTo(rows.length));
      }
    });

    testWidgets('the chips filter the loaded rows and the export follows',
        (WidgetTester tester) async {
      tall(tester);
      final List<String> copied = clipboardRecorder();
      final TeacherServices s = await services();
      await tester.pumpWidget(console(s, tab: 2, key: 'plans-presets'));
      await tester.pumpAndSettle();

      // Default preset: the four live plans; Sadia's lapsed promo is out.
      expect(find.text('Riya Das'), findsOneWidget);
      expect(find.text('Sadia Islam'), findsNothing);
      expect(find.textContaining('Valid now · 4 of 5 plans'), findsOneWidget);
      expect(find.text('Rows shown'), findsOneWidget);

      // Expired: the lapsed promo alone.
      await tester
          .tap(find.byKey(const ValueKey<String>('plans-preset-expired')));
      await tester.pump();
      expect(find.text('Sadia Islam'), findsOneWidget);
      expect(find.text('Riya Das'), findsNothing);
      expect(find.textContaining('Expired · 1 of 5 plans'), findsOneWidget);
      expect(find.text('EXPIRED'), findsWidgets);

      // The export writes the filtered rows, not the whole window.
      await tester.tap(find.byKey(const ValueKey<String>('plans-export-csv')));
      await tester.pumpAndSettle();
      expect(copied, hasLength(1));
      expect(copied.single, contains('c47d0b58-3e2a-4f19-b6c7-9d8e0f1a2b03'));
      expect(copied.single,
          isNot(contains('3f9c1e2a-7b4d-4c8e-9a10-2e5b8c1d4a01')));
      expect(copied.single.split('\n'), hasLength(2), reason: 'header + 1 row');
      await tester.tap(find.text('Copied — close'));
      await tester.pumpAndSettle();

      // Nothing in the sample data expires this week — the empty state says so.
      await tester
          .tap(find.byKey(const ValueKey<String>('plans-preset-expiring7')));
      await tester.pump();
      expect(find.text('Nothing expires in the next 7 days.'), findsOneWidget);
      expect(
          find.textContaining('Expiring ≤ 7 d · 0 of 5 plans'), findsOneWidget);

      // No lifetime grants in the sample data either.
      await tester
          .tap(find.byKey(const ValueKey<String>('plans-preset-noExpiry')));
      await tester.pump();
      expect(
          find.textContaining('No lifetime or manual grants'), findsOneWidget);

      // All: every plan in the window.
      await tester.tap(find.byKey(const ValueKey<String>('plans-preset-all')));
      await tester.pump();
      expect(find.textContaining('All · 5 of 5 plans'), findsOneWidget);
      expect(find.text('Riya Das'), findsOneWidget);
      expect(find.text('Sadia Islam'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Usage — student profile', () {
    testWidgets('the drill-down loads the profile by id, then keeps the ledger',
        (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      final AdminUsageUser heaviest = heaviestPreviewUser();
      // The sample console answers `admin_users_page` for a full uuid.
      expect(heaviest.email, isNotEmpty, reason: 'fixture keeps an email');

      await tester.pumpWidget(console(s, tab: 3, key: 'usage-profile'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('usage-top-0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      // The fixed one-line slot while `admin_users_page` runs.
      expect(find.text('Loading profile…'), findsOneWidget);

      await tester.pumpAndSettle();
      expect(find.text('Loading profile…'), findsNothing);
      // Profile block, above the ledger.
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Joined'), findsOneWidget);
      expect(find.text('Plan ends'), findsOneWidget);
      expect(find.text('Last active'), findsOneWidget);
      expect(find.textContaining(heaviest.email), findsWidgets);
      expect(
        find.byKey(const ValueKey<String>('usage-profile-copy-email')),
        findsOneWidget,
      );
      // Today's ledger content is still there.
      expect(find.text('Copy student id'), findsOneWidget);
      expect(find.text('Scans'), findsWidgets);
      expect(find.text('Doubts'), findsWidgets);
      expect(find.textContaining('Usage · 14 days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the profile email copies to the clipboard',
        (WidgetTester tester) async {
      tall(tester);
      final List<String> copied = clipboardRecorder();
      final TeacherServices s = await services();
      final AdminUsageUser heaviest = heaviestPreviewUser();

      await tester.pumpWidget(console(s, tab: 3, key: 'usage-profile-copy'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('usage-top-0')));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey<String>('usage-profile-copy-email')));
      await tester.pumpAndSettle();

      expect(copied, contains(heaviest.email));
    });

    testWidgets('the range chips include 90 days', (WidgetTester tester) async {
      tall(tester);
      final TeacherServices s = await services();
      await tester.pumpWidget(console(s, tab: 3, key: 'usage-90d'));
      await tester.pumpAndSettle();

      expect(find.text('90d'), findsOneWidget);
      await tester.tap(find.text('90d'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Last 90 days'), findsOneWidget);
      expect(find.text('Heaviest users'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('both tabs lay out on a 360 px phone at 1.3× text',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final TeacherServices s = await services();

    await tester
        .pumpWidget(console(s, tab: 2, key: 'plans-narrow', textScale: 1.3));
    await tester.pumpAndSettle();
    expect(find.text('Riya Das'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester
        .pumpWidget(console(s, tab: 3, key: 'usage-narrow', textScale: 1.3));
    await tester.pumpAndSettle();
    expect(find.text('Heaviest users'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
