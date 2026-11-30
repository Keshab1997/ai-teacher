import 'dart:typed_data';

import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/settings_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/homework_store.dart';
import 'package:ai_teacher/services/local_study_database.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/study_memory_store.dart';
import 'package:ai_teacher/services/study_shelf_service.dart';
import 'package:ai_teacher/services/supabase_session.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_notify_kit/smart_notify_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

Future<
    ({
      TeacherServices services,
      FakeNotificationBackend notifyBackend,
      SmartNotifyController notifyController,
    })> _buildServices({
  required bool bangla,
  SupabaseSessionService? session,
  ScanStore? scans,
  HomeworkStore? homework,
  StudyMemoryStore? memory,
  StudyShelfService? shelf,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();

  final pulse = AppPulseController(
    source: MemoryPulseSource(const PulseConfig()),
    storage: InMemoryPulseStorage(),
    appVersion: '1.2.0',
    buildNumber: 12,
  );
  await pulse.init();

  final review = SmartReviewController(
    feedbackSink: MemoryFeedbackSink(),
    storage: InMemoryReviewStorage(),
    storeAdapter: FakeStoreReviewAdapter(),
    appName: 'AI Teacher',
    appVersion: '1.2.0',
    buildNumber: '12',
  );
  await review.init();

  final notifyBackend = FakeNotificationBackend();
  final notifyController = SmartNotifyController(
    backend: notifyBackend,
    clock: () => DateTime(2026, 11, 30, 10, 0),
  );
  await notifyController.init();
  addTearDown(notifyController.dispose);

  final resolvedScans = scans ?? ScanStore(prefs: prefs);
  final resolvedHomework = homework ?? HomeworkStore(prefs: prefs);
  final resolvedMemory = memory ?? StudyMemoryStore(prefs: prefs);
  final resolvedShelf = shelf ?? StudyShelfService.inMemory(prefs: prefs);
  if (scans == null) addTearDown(resolvedScans.dispose);
  if (homework == null) addTearDown(resolvedHomework.dispose);
  if (memory == null) addTearDown(resolvedMemory.dispose);
  if (shelf == null) addTearDown(resolvedShelf.dispose);

  final services = TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: bangla),
    entitlement: await EntitlementService.init(
      prefs: prefs,
      billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
    ),
    ai: AiTeacherService(),
    scans: resolvedScans,
    homework: resolvedHomework,
    memory: resolvedMemory,
    shelf: resolvedShelf,
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    supabase: session,
    pulseController: pulse,
    reviewController: review,
    notifyController: notifyController,
  );
  return (
    services: services,
    notifyBackend: notifyBackend,
    notifyController: notifyController,
  );
}

Widget _settingsApp(TeacherServices services) {
  return TeacherScope(
    services: services,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: SettingsScreen(
        pulseController: services.pulseController,
        preferences: services.preferences,
        reviewController: services.reviewController,
      ),
    ),
  );
}

void main() {
  for (final bool bangla in <bool>[false, true]) {
    testWidgets(
      'SettingsScreen schedules and cancels daily reminder in ${bangla ? 'বাংলা' : 'English'}',
      (WidgetTester tester) async {
        final env = await _buildServices(bangla: bangla);
        await tester.pumpWidget(_settingsApp(env.services));
        await tester.pumpAndSettle();

        final tileFinder = find.byKey(const Key('settings-daily-reminder'));
        await tester.scrollUntilVisible(
          tileFinder,
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(tileFinder);
        await tester.pumpAndSettle();
        expect(tileFinder, findsOneWidget);
        expect(find.byType(ReminderSettingsTile), findsOneWidget);

        // Toggle ON -> permission explanation dialog -> confirm -> daily scheduled.
        final switchFinder = find.descendant(
          of: tileFinder,
          matching: find.byType(Switch),
        );
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        final strings =
            bangla ? const NotifyStrings.bn() : const NotifyStrings.en();
        expect(find.text(strings.allowButton), findsOneWidget);
        await tester.tap(find.text(strings.allowButton));
        await tester.pumpAndSettle();

        expect(env.notifyController.isEnabled, isTrue);
        expect(env.notifyBackend.permissionCalls, 1);
        expect(env.notifyBackend.scheduled, hasLength(1));
        final scheduled = env.notifyBackend.scheduled.single;
        expect(scheduled.repeatsDaily, isTrue);
        expect(
          scheduled.title,
          bangla
              ? 'দীপা ম্যাডামের পড়ার রিমাইন্ডার'
              : 'Study time with Deepa Madam',
        );
        expect(
          scheduled.body,
          bangla
              ? 'আজকের এক পাতা পড়া ও স্ট্রিক বজায় রাখো!'
              : 'Read one page today and keep your study streak alive!',
        );

        // Toggle OFF -> cancels scheduled notification.
        await tester.ensureVisible(switchFinder);
        await tester.pumpAndSettle();
        await tester.tap(switchFinder);
        await tester.pumpAndSettle();

        expect(env.notifyController.isEnabled, isFalse);
        expect(env.notifyBackend.scheduled, isEmpty);
        expect(
          env.notifyBackend.cancelledIds,
          contains(env.notifyController.defaultDailyId),
        );
      },
    );
  }

  testWidgets('Standalone SettingsScreen renders safely without TeacherScope',
      (WidgetTester tester) async {
    final pulse = AppPulseController(
      source: MemoryPulseSource(const PulseConfig()),
      storage: InMemoryPulseStorage(),
      appVersion: '1.2.0',
      buildNumber: 12,
    );
    await pulse.init();
    final review = SmartReviewController(
      feedbackSink: MemoryFeedbackSink(),
      storage: InMemoryReviewStorage(),
      storeAdapter: FakeStoreReviewAdapter(),
      appName: 'AI Teacher',
      appVersion: '1.2.0',
      buildNumber: '12',
    );
    await review.init();

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: SettingsScreen(
          pulseController: pulse,
          preferences: AppPreferences.inMemory(isBangla: false),
          reviewController: review,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.byKey(const Key('settings-daily-reminder')), findsNothing);
    expect(find.byKey(const ValueKey<String>('settings-sync-status')),
        findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'settings-sync-status and settings-sync-now reflect hasPending and refresh all stores',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    bool failCloud = true;
    final List<String> refreshedPaths = <String>[];

    final client = MockClient((http.Request request) async {
      if (failCloud) {
        return http.Response('offline', 503);
      }
      if (request.method == 'GET') {
        refreshedPaths.add(request.url.path);
        return http.Response('[]', 200);
      }
      return http.Response('', 204);
    });

    final session = SupabaseSessionService(
      supabaseUrl: 'https://example.supabase.co',
      anonKey: 'anon-key',
      client: client,
      prefs: prefs,
    )..adoptSession(
        SupabaseSession(
          accessToken: 'jwt',
          refreshToken: 'refresh',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          userId: 'student-sync',
          email: 'sync@example.com',
        ),
      );
    addTearDown(session.dispose);

    final scans = ScanStore(database: db, client: client);
    final homework = HomeworkStore(database: db, client: client);
    final memory = StudyMemoryStore(database: db, client: client);
    final shelf = StudyShelfService.inMemory(database: db);
    addTearDown(scans.dispose);
    addTearDown(homework.dispose);
    addTearDown(memory.dispose);
    addTearDown(shelf.dispose);

    final env = await _buildServices(
      bangla: false,
      session: session,
      scans: scans,
      homework: homework,
      memory: memory,
      shelf: shelf,
    );

    await shelf.saveBook(
      const ImportedPdf(
        fileName: 'Science_Class8.pdf',
        pageCount: 12,
        pages: <PdfPageText>[],
      ),
      subject: 'Science',
    );
    await shelf.saveScanImage(
      Uint8List.fromList(<int>[1, 2, 3, 4]),
      title: 'Leaf diagram',
      subject: 'Science',
      studied: true,
    );
    await scans.add(
      ScanRecord(
        id: ScanStore.newId(),
        title: 'Photosynthesis Notes',
        subject: 'Science',
        source: 'scan',
        extractedText: 'Plants use light.',
        explanation: 'Chlorophyll absorbs sunlight.',
        createdAtIso: '2026-11-30T08:00:00Z',
        pageNumber: 14,
      ),
    );
    await scans.sync();
    expect(env.services.hasUnsyncedAccountData, isTrue);

    await tester.pumpWidget(_settingsApp(env.services));
    await tester.pumpAndSettle();

    final statusFinder =
        find.byKey(const ValueKey<String>('settings-sync-status'));
    await tester.scrollUntilVisible(
      statusFinder,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(statusFinder);
    await tester.pumpAndSettle();

    expect(statusFinder, findsOneWidget);
    expect(find.textContaining('1 book · 1 page'), findsOneWidget);
    expect(find.text('Queued offline'), findsOneWidget);

    // Bring cloud back online and tap 1-tap Sync Now button.
    failCloud = false;
    final syncBtn = find.byKey(const ValueKey<String>('settings-sync-now'));
    await tester.ensureVisible(syncBtn);
    await tester.pumpAndSettle();
    await tester.tap(syncBtn);
    await tester.pumpAndSettle();

    expect(env.services.hasUnsyncedAccountData, isFalse);
    expect(find.text('All synced'), findsOneWidget);
    expect(refreshedPaths.length, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'HistoryScreen renders history-sync-pill and lesson-studied badges at 360x740 @ 1.3x বাংলা with zero overflow',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final db = LocalStudyDatabase(prefs: prefs);
    bool failCloud = true;
    final client = MockClient((http.Request request) async {
      if (failCloud) return http.Response('offline', 503);
      return http.Response(request.method == 'GET' ? '[]' : '', 200);
    });
    final session = SupabaseSessionService(
      supabaseUrl: 'https://example.supabase.co',
      anonKey: 'anon-key',
      client: client,
      prefs: prefs,
    )..adoptSession(
        SupabaseSession(
          accessToken: 'jwt',
          refreshToken: 'refresh',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          userId: 'student-hist',
          email: 'hist@example.com',
        ),
      );
    addTearDown(session.dispose);

    final scans = ScanStore(database: db, client: client);
    final homework = HomeworkStore(database: db, client: client);
    final memory = StudyMemoryStore(database: db, client: client);
    final shelf = StudyShelfService.inMemory(database: db);
    addTearDown(scans.dispose);
    addTearDown(homework.dispose);
    addTearDown(memory.dispose);
    addTearDown(shelf.dispose);

    final env = await _buildServices(
      bangla: true,
      session: session,
      scans: scans,
      homework: homework,
      memory: memory,
      shelf: shelf,
    );

    const recordA = ScanRecord(
      id: '11111111-1111-4111-8111-111111111111',
      title: 'অধ্যায় ২৪ আলোর প্রতিফলন ও প্রতিসরণ',
      subject: 'ভৌত বিজ্ঞান',
      source: 'pdf',
      extractedText: 'আলোর প্রতিফলনের সূত্র লেখো।',
      explanation: 'আপতন কোণ ও প্রতিফলন কোণ সমান।',
      createdAtIso: '2026-11-30T09:00:00Z',
      pageNumber: 24,
    );
    const recordB = ScanRecord(
      id: '22222222-2222-4222-8222-222222222222',
      title: 'সালোকসংশ্লেষ ও পাতার গঠন',
      subject: 'বিজ্ঞান',
      source: 'scan',
      extractedText: 'সূর্যের আলোয় উদ্ভিদ খাদ্য তৈরি করে।',
      explanation: 'ক্লোরোফিল সূর্যালোক শোষণ করে।',
      createdAtIso: '2026-11-29T10:00:00Z',
      pageNumber: 9,
    );

    await scans.add(recordA);
    await scans.add(recordB);
    await scans.sync();
    expect(scans.hasPending, isTrue);

    await tester.pumpWidget(
      TeacherScope(
        services: env.services,
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: child!,
          ),
          home: const HistoryScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Sync pill shows queued offline while pending.
    expect(
      find.byKey(const ValueKey<String>('history-sync-pill')),
      findsOneWidget,
    );
    expect(find.text('অফলাইন কিউতে অপেক্ষমাণ'), findsOneWidget);

    // Saved lessons show green Studied ✓ badge and page number badge.
    await tester.scrollUntilVisible(
      find.byKey(ValueKey<String>('lesson-studied-${recordA.id}')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey<String>('lesson-studied-${recordA.id}')),
      findsOneWidget,
    );
    expect(find.text('পড়া হয়েছে ✓'), findsWidgets);
    expect(find.text('পাতা 24'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(ValueKey<String>('lesson-studied-${recordB.id}')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey<String>('lesson-studied-${recordB.id}')),
      findsOneWidget,
    );
    expect(find.text('পাতা 9'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Once cloud sync succeeds, history-sync-pill flips to synced state.
    failCloud = false;
    await scans.sync();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('ক্লাউড সিঙ্কড'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
