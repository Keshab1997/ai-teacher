import 'package:ai_teacher/screens/admin/admin_console_widgets.dart';
import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/screens/admin/admin_users_screen.dart';
import 'package:ai_teacher/services/admin_console_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

/// Students tab on the sample-data preview: filter chips with live counts,
/// the sort menu, "Load more" paging, and the richer student sheet. The
/// preview's own answers (`AdminDemoConsole`) are the oracle for order and
/// counts, so the assertions hold if the sample data is ever reshuffled.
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
      buildNumber: 1,
    );
    final SmartReviewController review = SmartReviewController(
      feedbackSink: MemoryFeedbackSink(),
      storage: InMemoryReviewStorage(),
      storeAdapter: FakeStoreReviewAdapter(),
      appName: 'Test',
      appVersion: '1',
      buildNumber: '1',
    );
    final TeacherServices s = await TeacherServices.forShots(
      preferences: AppPreferences.inMemory(isBangla: false),
      pulseController: pulse,
      reviewController: review,
    );
    s.admin.enableDemoMode();
    return s;
  }

  /// A phone-tall viewport: the console lists are long and a ListView only
  /// builds what is on screen.
  void tall(WidgetTester tester, {double width = 390}) {
    tester.view.physicalSize = Size(width, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  /// The whole console, opened on the Students tab.
  Future<void> pumpConsole(
    WidgetTester tester,
    TeacherServices s, {
    required String tabKey,
    double width = 390,
    double textScale = 1.0,
  }) async {
    tall(tester, width: width);
    await tester.pumpWidget(
      TeacherScope(
        services: s,
        child: MaterialApp(
          theme: AppTheme.light(),
          builder: textScale == 1.0
              ? null
              : (BuildContext context, Widget? child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(textScale)),
                    child: child!,
                  ),
          home: AdminHomeScreen(
            key: ValueKey<String>(tabKey),
            initialTabIndex: 1,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The Students tab alone, with a small page so the twelve sample students
  /// actually paginate.
  Future<void> pumpPagedScreen(WidgetTester tester, TeacherServices s) async {
    tall(tester);
    await tester.pumpWidget(
      TeacherScope(
        services: s,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: AdminUsersScreen(
              key: ValueKey<String>('students-paged'),
              pageSize: 5,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The preview's own answer — the oracle for order and counts.
  Future<List<AdminUserRow>> demoUsers({
    String query = '',
    String sort = AdminUserSort.newest,
  }) =>
      AdminDemoConsole(latency: Duration.zero)
          .users(query: query, sort: sort, limit: 100);

  /// Ids of the rows on screen, top to bottom.
  List<String> visibleIds(WidgetTester tester) => tester
      .widgetList<AdminStudentIdChip>(find.byType(AdminStudentIdChip))
      .map((AdminStudentIdChip chip) => chip.fullId)
      .toList();

  List<String> idsOf(Iterable<AdminUserRow> users) =>
      users.map((AdminUserRow u) => u.id).toList();

  Finder rowOf(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(ListTile));

  /// Widget tests render text in Ahem (every glyph one em wide), so the chip
  /// row is much wider than on a phone and later chips start out clipped by
  /// the sideways scroller — bring the chip into view before tapping it.
  Future<void> tapChip(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// Captures `Clipboard.setData` — the platform channel has no handler in a
  /// widget test, so an unmocked copy would surface as a MissingPluginException.
  List<String> installClipboardRecorder(WidgetTester tester) {
    final List<String> copied = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (
      MethodCall call,
    ) async {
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

  group('Students tab — rows', () {
    testWidgets('every row shows the id chip next to the name', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(tester, s, tabKey: 'students-rows');
      final List<AdminUserRow> users = await demoUsers();
      expect(find.textContaining('Server session needed'), findsNothing);
      expect(find.byType(AdminStudentIdChip), findsNWidgets(users.length));
      for (final AdminUserRow u in users) {
        final Finder row = rowOf(u.label);
        expect(row, findsOneWidget, reason: 'no row for ${u.label}');
        final Finder chip = find.descendant(
          of: row,
          matching: find.byType(AdminStudentIdChip),
        );
        expect(chip, findsOneWidget, reason: '${u.label} has no id chip');
        expect(tester.widget<AdminStudentIdChip>(chip).fullId, u.id);
        expect(
          find.descendant(of: row, matching: find.text('ID ${u.studentId}')),
          findsOneWidget,
        );
        if (u.email.trim().isNotEmpty) {
          expect(
            find.descendant(of: row, matching: find.textContaining(u.email)),
            findsOneWidget,
          );
        }
      }
      // The sample's anchor student: name, id chip and email on one row.
      expect(find.text('Riya Das'), findsOneWidget);
      expect(find.text('ID 3F9C1E2A'), findsOneWidget);
      expect(find.textContaining('riya.das@example.com'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('without a console the tab asks for a server session', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      s.admin.lock();
      tall(tester);
      await tester.pumpWidget(
        TeacherScope(
          services: s,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: AdminUsersScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Server session needed'), findsOneWidget);
      expect(find.byType(AdminStudentIdChip), findsNothing);
    });
  });

  group('Students tab — filters', () {
    testWidgets(
      'chips count All / Premium / Free / New 7d and narrow the list',
      (WidgetTester tester) async {
        final TeacherServices s = await services();
        await pumpConsole(tester, s, tabKey: 'students-filters');
        final List<AdminUserRow> users = await demoUsers();
        final DateTime now = DateTime.now();
        final List<AdminUserRow> premium =
            users.where((AdminUserRow u) => u.isPremium).toList();
        final List<AdminUserRow> free =
            users.where((AdminUserRow u) => !u.isPremium).toList();
        final List<AdminUserRow> fresh = users
            .where(
              (AdminUserRow u) =>
                  u.createdAt != null &&
                  now.difference(u.createdAt!) < const Duration(days: 7),
            )
            .toList();
        // The sample data has some of each, so every branch below is exercised.
        expect(premium, isNotEmpty);
        expect(free, isNotEmpty);
        expect(fresh, isNotEmpty);
        expect(fresh.length, lessThan(users.length));

        expect(find.text('All · ${users.length}'), findsOneWidget);
        expect(find.text('Premium · ${premium.length}'), findsOneWidget);
        expect(find.text('Free · ${free.length}'), findsOneWidget);
        expect(find.text('New 7d · ${fresh.length}'), findsOneWidget);
        expect(visibleIds(tester), idsOf(users));

        await tapChip(tester, 'Premium · ${premium.length}');
        expect(visibleIds(tester), idsOf(premium));
        expect(find.text('PRO'), findsNWidgets(premium.length));

        await tapChip(tester, 'Free · ${free.length}');
        expect(visibleIds(tester), idsOf(free));
        expect(find.text('PRO'), findsNothing);

        await tapChip(tester, 'New 7d · ${fresh.length}');
        expect(visibleIds(tester), idsOf(fresh));

        await tapChip(tester, 'All · ${users.length}');
        expect(visibleIds(tester), idsOf(users));
      },
    );

    testWidgets('search narrows the counts; an empty filter says so', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(tester, s, tabKey: 'students-search');
      final List<AdminUserRow> tenth = await demoUsers(query: 'class 10');
      expect(tenth, isNotEmpty);
      expect(
        tenth.every((AdminUserRow u) => u.isPremium),
        isTrue,
        reason: 'both Class 10 students are premium, so Free empties the list',
      );

      await tester.enterText(find.byType(TextField), 'class 10');
      await tester.pump(const Duration(milliseconds: 450));
      // The blinking cursor schedules frames forever; drop it before settling.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      expect(find.text('All · ${tenth.length}'), findsOneWidget);
      expect(find.text('Premium · ${tenth.length}'), findsOneWidget);
      expect(find.text('Free · 0'), findsOneWidget);
      expect(visibleIds(tester), idsOf(tenth));

      await tapChip(tester, 'Free · 0');
      expect(find.byType(AdminStudentIdChip), findsNothing);
      expect(find.text('No free students'), findsOneWidget);

      await tester.tap(find.text('Show all'));
      await tester.pumpAndSettle();
      expect(visibleIds(tester), idsOf(tenth));
    });
  });

  group('Students tab — sort and paging', () {
    testWidgets('the sort menu re-orders through users(sort:): Name, Most AI', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(tester, s, tabKey: 'students-sort');
      final List<AdminUserRow> newest = await demoUsers();
      final List<AdminUserRow> byName = await demoUsers(
        sort: AdminUserSort.name,
      );
      final List<AdminUserRow> byAi = await demoUsers(
        sort: AdminUserSort.ai30d,
      );
      // The three orders differ, otherwise the checks below prove nothing.
      expect(idsOf(byName), isNot(orderedEquals(idsOf(newest))));
      expect(idsOf(byAi), isNot(orderedEquals(idsOf(newest))));
      expect(visibleIds(tester), idsOf(newest));

      expect(find.text('Newest'), findsOneWidget);
      await tester.tap(find.text('Newest'));
      await tester.pumpAndSettle();
      expect(
        find.text('Most AI (30d)'),
        findsOneWidget,
        reason: 'the sort menu should be open',
      );
      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      // The demo console only re-orders when it receives `p_sort`, and the
      // service only sends `p_sort` when the screen asked for something other
      // than the default — so an alphabetical list here is proof that the tab
      // passed `AdminUserSort.name` to `users(sort:)`.
      expect(visibleIds(tester), idsOf(byName));
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Newest'), findsNothing);

      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Most AI (30d)'));
      await tester.pumpAndSettle();
      expect(visibleIds(tester), idsOf(byAi));
      expect(find.text('Most AI (30d)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Load more" appends the next page and stops at the end', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpPagedScreen(tester, s);
      final List<AdminUserRow> users = await demoUsers();
      expect(
        users.length,
        greaterThan(10),
        reason: 'twelve sample students → three pages of five',
      );

      expect(visibleIds(tester), idsOf(users.take(5)));
      // Counts cover the rows loaded so far, so they grow with each page.
      expect(find.text('All · 5'), findsOneWidget);
      expect(find.text('Load more'), findsOneWidget);

      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(visibleIds(tester), idsOf(users.take(10)));
      expect(find.text('All · 10'), findsOneWidget);
      expect(find.text('Load more'), findsOneWidget);

      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();
      expect(visibleIds(tester), idsOf(users));
      expect(find.byType(AdminStudentIdChip), findsNWidgets(users.length));
      expect(find.text('All · ${users.length}'), findsOneWidget);
      // A short page means the server has nothing more.
      expect(find.text('Load more'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Students tab — sheet', () {
    testWidgets('shows email, role badge, board and copies id / email', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(tester, s, tabKey: 'students-sheet');
      final List<String> copied = installClipboardRecorder(tester);
      final AdminUserRow riya = (await demoUsers()).firstWhere(
        (AdminUserRow u) => u.displayName == 'Riya Das',
      );

      await tester.tap(find.text('Riya Das'));
      await tester.pumpAndSettle();
      expect(find.text(riya.email), findsOneWidget);
      expect(find.text(riya.id), findsOneWidget, reason: 'the full uuid');
      // The row behind the sheet keeps its chip too, so scope to the sheet.
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('ID 3F9C1E2A'),
        ),
        findsOneWidget,
      );
      expect(find.text('student'), findsOneWidget, reason: 'role badge');
      expect(find.text('WBBSE'), findsOneWidget, reason: 'board');
      expect(find.text('Class 9'), findsOneWidget);
      expect(find.text('Copy id'), findsOneWidget);
      expect(find.text('Copy email'), findsOneWidget);
      expect(find.text('Grant premium · 30 days'), findsOneWidget);

      await tester.tap(find.text('Copy email'));
      await tester.pumpAndSettle();
      expect(copied, <String>[riya.email]);
      expect(find.text('Email copied'), findsOneWidget);
      expect(find.text('Copy email'), findsNothing, reason: 'sheet closed');

      await tester.tap(find.text('Riya Das'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy id'));
      await tester.pumpAndSettle();
      expect(copied.last, riya.id);
      // SnackBars queue: let the first one expire so the second is shown.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Student id copied'), findsOneWidget);
      expect(find.text('Email copied'), findsNothing);
    });

    testWidgets('a custom expiry grants premium: days chips, then the list', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(tester, s, tabKey: 'students-grant');
      final List<AdminUserRow> users = await demoUsers();
      final AdminUserRow tanvir = users.firstWhere(
        (AdminUserRow u) => u.displayName == 'Tanvir Ahmed',
      );
      final int premiumBefore =
          users.where((AdminUserRow u) => u.isPremium).length;
      expect(tanvir.isPremium, isFalse);
      expect(tanvir.email, isEmpty);

      await tester.tap(find.text('Tanvir Ahmed'));
      await tester.pumpAndSettle();
      expect(find.text('No email on file'), findsOneWidget);
      expect(find.text('Copy email'), findsNothing);
      expect(find.text('Copy id'), findsOneWidget);
      expect(find.text('From today'), findsOneWidget);
      // Nothing to revoke on the free plan.
      final Finder revoke = find.ancestor(
        of: find.text('Revoke premium'),
        matching: find.byWidgetPredicate((Widget w) => w is OutlinedButton),
      );
      expect(tester.widget<OutlinedButton>(revoke).onPressed, isNull);

      for (final int days in <int>[7, 30, 90, 365]) {
        expect(find.text('$days days'), findsOneWidget);
      }
      await tester.tap(find.text('7 days'));
      await tester.pumpAndSettle();
      expect(find.text('Grant premium · 7 days'), findsOneWidget);

      await tester.tap(find.text('Grant premium · 7 days'));
      await tester.pumpAndSettle();
      final String until = formatDay(
        DateTime.now().add(const Duration(days: 7)),
      );
      expect(find.text('Tanvir Ahmed → premium until $until'), findsOneWidget);
      // Back on the list: the grant stuck and the counts moved.
      expect(find.text('Premium · ${premiumBefore + 1}'), findsOneWidget);
      expect(
        find.text('Free · ${users.length - premiumBefore - 1}'),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rowOf('Tanvir Ahmed'), matching: find.text('PRO')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('picking a date switches the grant to "until <date>"', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(tester, s, tabKey: 'students-date');
      final AdminUserRow riya = (await demoUsers()).firstWhere(
        (AdminUserRow u) => u.displayName == 'Riya Das',
      );
      expect(riya.expiresAt, isNotNull);

      await tester.tap(find.text('Riya Das'));
      await tester.pumpAndSettle();
      // Riya's plan still runs, so 30 days add to that — never to today.
      final DateTime plus30 = riya.expiresAt!.add(const Duration(days: 30));
      expect(find.text('Until ${formatDay(plus30)}'), findsOneWidget);
      expect(find.textContaining('days left'), findsOneWidget);

      await tester.tap(find.text('Pick date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final String day = formatDay(
        DateTime(plus30.year, plus30.month, plus30.day, 23, 59, 59),
      );
      expect(find.text('Custom date · $day'), findsOneWidget);
      expect(find.text('Grant premium · until $day'), findsOneWidget);
    });
  });

  group('Students tab — narrow', () {
    testWidgets('360 px wide at 1.3× text: list, sort menu and sheet lay out', (
      WidgetTester tester,
    ) async {
      final TeacherServices s = await services();
      await pumpConsole(
        tester,
        s,
        tabKey: 'students-narrow',
        width: 360,
        textScale: 1.3,
      );
      final List<AdminUserRow> users = await demoUsers();
      expect(find.byType(AdminStudentIdChip), findsNWidgets(users.length));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Newest'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Name'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final int free = users.where((AdminUserRow u) => !u.isPremium).length;
      await tapChip(tester, 'Free · $free');
      expect(tester.takeException(), isNull);
      await tapChip(tester, 'All · ${users.length}');
      expect(tester.takeException(), isNull);

      // The longest sample name, with the sheet open over it.
      await tester.tap(find.text('Priya Chatterjee'));
      await tester.pumpAndSettle();
      expect(find.text('Copy id'), findsOneWidget);
      expect(find.text('Grant premium · 30 days'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Students tab — bulk selection', () {
    /// Enter selection mode by long-pressing [label]'s row.
    Future<void> longPressRow(WidgetTester tester, String label) async {
      await tester.longPress(find.text(label));
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    /// After a bulk confirm: the run is one sequential write per student and
    /// the demo console answers each after 250 ms, with no frame scheduled in
    /// between — so `pumpAndSettle` alone would stop mid-run. Pump through
    /// the writes first, then settle on the reload + snackbar.
    Future<void> settleBulk(WidgetTester tester) async {
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
    }

    Finder inDialog(Finder what) =>
        find.descendant(of: find.byType(AlertDialog), matching: what);

    testWidgets(
      'long-press selects, tap toggles, All loaded / None, Done exits',
      (WidgetTester tester) async {
        final TeacherServices s = await services();
        await pumpConsole(tester, s, tabKey: 'students-bulk');
        final int loaded = (await demoUsers()).length;
        expect(find.byType(Checkbox), findsNothing);
        expect(find.text('Done'), findsNothing);

        await longPressRow(tester, 'Tanvir Ahmed');
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.text('All loaded'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);
        expect(find.text('Grant 30 days'), findsOneWidget);
        expect(find.text('Revoke premium'), findsOneWidget);
        expect(find.byType(Checkbox), findsNWidgets(loaded));
        // No sheet opened, and the filter chips gave way to the header.
        expect(find.text('Copy id'), findsNothing);
        expect(find.textContaining('Premium ·'), findsNothing);

        await tapText(tester, 'Riya Das');
        expect(find.text('2 selected'), findsOneWidget);
        // A second tap unticks.
        await tapText(tester, 'Riya Das');
        expect(find.text('1 selected'), findsOneWidget);
        await tapText(tester, 'Riya Das');
        expect(find.text('2 selected'), findsOneWidget);

        await tapText(tester, 'All loaded');
        expect(find.text('$loaded selected'), findsOneWidget);
        expect(find.text('None'), findsOneWidget);
        expect(find.text('All loaded'), findsNothing);

        await tapText(tester, 'None');
        expect(find.text('Select students'), findsOneWidget);
        expect(find.text('Grant 30 days'), findsNothing,
            reason: 'bar needs ≥1');

        await tapText(tester, 'Done');
        expect(find.text('Done'), findsNothing);
        expect(find.text('All loaded'), findsNothing);
        expect(find.byType(Checkbox), findsNothing);
        expect(find.textContaining('Premium ·'), findsOneWidget);

        // A row tap is back to opening the sheet.
        await tapText(tester, 'Riya Das');
        expect(find.text('Copy id'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Select icon → tick two → Grant 30 days confirms, PRO + snackbar follow',
      (WidgetTester tester) async {
        final TeacherServices s = await services();
        await pumpConsole(tester, s, tabKey: 'students-bulk-grant');
        final List<AdminUserRow> users = await demoUsers();
        final int premiumBefore =
            users.where((AdminUserRow u) => u.isPremium).length;
        final List<String> names = users
            .where((AdminUserRow u) => !u.isPremium)
            .take(2)
            .map((AdminUserRow u) => u.label)
            .toList();
        expect(names, hasLength(2));

        await tester.tap(find.byTooltip('Select'));
        await tester.pumpAndSettle();
        expect(find.text('Select students'), findsOneWidget);
        expect(find.text('Grant 30 days'), findsNothing);

        await tapText(tester, names[0]);
        await tapText(tester, names[1]);
        expect(find.text('2 selected'), findsOneWidget);

        await tapText(tester, 'Grant 30 days');
        expect(
          find.text('Grant 30 days of premium to 2 students?'),
          findsOneWidget,
        );
        expect(find.text('Cancel'), findsOneWidget);
        expect(find.text('Grant'), findsOneWidget);
        // Every ticked student is named, with the id chip beside the name.
        for (final String name in names) {
          expect(inDialog(find.text(name)), findsOneWidget);
        }
        expect(
          inDialog(find.byType(AdminStudentIdChip)),
          findsNWidgets(2),
        );

        await tester.tap(find.text('Grant'));
        await settleBulk(tester);
        expect(find.text('Premium granted to 2 students'), findsOneWidget);
        expect(
          find.text('Done'),
          findsNothing,
          reason: 'a finished run leaves selection mode',
        );
        expect(find.text('Premium · ${premiumBefore + 2}'), findsOneWidget);
        for (final String name in names) {
          expect(
            find.descendant(of: rowOf(name), matching: find.text('PRO')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Revoke premium from a long-pressed PRO student removes PRO; Cancel is a no-op',
      (WidgetTester tester) async {
        final TeacherServices s = await services();
        await pumpConsole(tester, s, tabKey: 'students-bulk-revoke');
        final List<AdminUserRow> users = await demoUsers();
        final int premiumBefore =
            users.where((AdminUserRow u) => u.isPremium).length;
        final AdminUserRow pro =
            users.firstWhere((AdminUserRow u) => u.isPremium);
        final String name = pro.label;

        await longPressRow(tester, name);
        expect(find.text('1 selected'), findsOneWidget);

        await tapText(tester, 'Revoke premium');
        expect(find.text('Revoke premium from 1 student?'), findsOneWidget);
        expect(inDialog(find.text(name)), findsOneWidget);
        expect(find.text('Revoke'), findsOneWidget);

        // Cancel changes nothing: the dialog closes, the selection stays.
        await tapText(tester, 'Cancel');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('1 selected'), findsOneWidget);
        expect(
          find.descendant(of: rowOf(name), matching: find.text('PRO')),
          findsOneWidget,
        );

        await tapText(tester, 'Revoke premium');
        await tester.tap(find.text('Revoke'));
        await settleBulk(tester);
        expect(find.text('Premium revoked from 1 student'), findsOneWidget);
        expect(
          find.descendant(of: rowOf(name), matching: find.text('PRO')),
          findsNothing,
        );
        expect(find.text('Premium · ${premiumBefore - 1}'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '360 px wide at 1.3× text: header, bottom bar and dialog lay out',
      (WidgetTester tester) async {
        final TeacherServices s = await services();
        await pumpConsole(
          tester,
          s,
          tabKey: 'students-bulk-narrow',
          width: 360,
          textScale: 1.3,
        );
        final int loaded = (await demoUsers()).length;

        await longPressRow(tester, 'Priya Chatterjee');
        expect(find.text('1 selected'), findsOneWidget);
        expect(find.text('All loaded'), findsOneWidget);
        expect(find.text('Done'), findsOneWidget);
        expect(find.text('Grant 30 days'), findsOneWidget);
        expect(find.text('Revoke premium'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tapText(tester, 'All loaded');
        expect(find.text('$loaded selected'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tapText(tester, 'Grant 30 days');
        expect(
          find.text('Grant 30 days of premium to $loaded students?'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tapText(tester, 'Cancel');
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
