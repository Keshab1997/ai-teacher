import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:ai_teacher/chat_studio/hub_chat_engine.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/chat_studio/hub_diagram_models.dart';
import 'package:ai_teacher/chat_studio/hub_quiz_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/profile_screen.dart';
import 'package:ai_teacher/screens/syllabus_screen.dart';
import 'package:ai_teacher/services/syllabus_catalog.dart';
import 'package:ai_teacher/services/student_profile_service.dart';
import 'package:ai_teacher/services/hub_svg_sanitizer.dart';
import 'package:ai_teacher/services/subject_catalog.dart';
import 'package:ai_teacher/models/scan_record.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/screens/admin/admin_gate_screen.dart';
import 'package:ai_teacher/screens/admin/admin_home_screen.dart';
import 'package:ai_teacher/screens/auth_screen.dart';
import 'package:ai_teacher/screens/history_screen.dart';
import 'package:ai_teacher/screens/app_shell.dart';
import 'package:ai_teacher/screens/premium_screen.dart';
import 'package:ai_teacher/screens/settings_screen.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';

import 'shot_framework.dart';

final AppPulseController _shotPulse = AppPulseController(
  source: MemoryPulseSource(
    const PulseConfig(flags: <String, dynamic>{'show_welcome_card': true}),
  ),
  storage: InMemoryPulseStorage(),
  appVersion: '1.0.0',
  buildNumber: 1,
);

final SmartReviewController _shotReview = SmartReviewController(
  feedbackSink: MemoryFeedbackSink(),
  storage: InMemoryReviewStorage(),
  storeAdapter: FakeStoreReviewAdapter(),
  appName: 'AI Teacher',
  appVersion: '1.0.0',
  buildNumber: '1',
);

final AppPreferences _shotPrefs = AppPreferences.inMemory(
  themeMode: ThemeMode.light,
  isBangla: false,
);

final ShotEnv env = ShotEnv(
  app: (Shot shot, Widget home) => TeacherScope(
    // A Bangla shot gets the Bangla preferences scope; everything else uses the
    // shared English one, so a shot never lies about the language it renders.
    services: (shot.name == 'home_returning' ||
            shot.name == 'profile_demo' ||
            shot.name == 'subject_picker' ||
            shot.name == 'syllabus_math' ||
            shot.name.startsWith('saved_'))
        ? _returningServices!
        // The gate itself renders on the plain scope (the demo scope would
        // walk straight through it); every console tab renders on sample data.
        : (shot.name == 'admin_gate'
            ? _services!
            : (shot.name.startsWith('admin')
                ? _servicesAdmin!
                : (shot.name.endsWith('_bangla') ? _servicesBn! : _services!))),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: shot.dark ? AppTheme.dark() : AppTheme.light(),
      // A phone picks Roboto for Latin and falls back to Noto Sans Bengali
      // for Bangla. The harness has no system font to pick from, so say so
      // here — otherwise every glyph comes from the test font: a solid box.
      builder: (context, child) => Theme(
        data: _shotTheme(Theme.of(context)),
        child: child ?? const SizedBox(),
      ),
      home: home,
    ),
  ),
  // Only a shot that declares preferences reseeds the store; the others keep
  // the default empty mock so no shot silently inherits another's session.
  seedPreferences: (values) async {
    if (values.isEmpty) return;
    // The shot runner is a test; the app itself never calls this.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues(values);
  },
  setUpAll: () async {
    await _loadShotFonts();
    await _shotPulse.init();
    await _shotReview.init();
    _services = await buildShotServices(
      prefs: _shotPrefs,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
    _returningServices = await TeacherServices.forShots(
      preferences: _shotPrefs,
      pulseController: _shotPulse,
      reviewController: _shotReview,
      scans: ScanStore(seeded: const <ScanRecord>[
        ScanRecord(
            id: 'demo-environment',
            title: 'Our Environment',
            subject: 'Science',
            source: 'pdf',
            extractedText: 'Plants use sunlight to make food.',
            explanation: 'Plants turn sunlight into food.',
            createdAtIso: '2026-11-29T12:00:00Z',
            pageNumber: 24,
            messages: <Map<String, String>>[
              <String, String>{
                'role': 'user',
                'text': 'Why do plants need sunlight?'
              },
              <String, String>{
                'role': 'assistant',
                'text':
                    'Plants use sunlight as energy to turn water and carbon dioxide into food. This process is called photosynthesis.'
              },
              <String, String>{
                'role': 'user',
                'text': 'Can you give me an easy example?'
              },
              <String, String>{
                'role': 'assistant',
                'text':
                    'Think of a leaf as a tiny kitchen. Sunlight powers that kitchen, helping the plant prepare its own food.'
              },
            ]),
        ScanRecord(
            id: 'demo-fractions',
            title: 'Understanding Fractions',
            subject: 'Maths',
            source: 'scan',
            extractedText: 'A fraction is a part of a whole.',
            explanation: 'Fractions describe equal parts.',
            createdAtIso: '2026-11-28T12:00:00Z',
            pageNumber: 12),
      ]),
    );
    // In-memory example student for the profile design preview, never synced.
    _returningServices!.studentProfile.profile = const StudentProfile(
        name: 'Riya Das',
        classLevel: '8',
        board: 'WBBSE',
        subjects: <String>['Mathematics', 'Science', 'Bengali', 'English']);
    final demoNow = StudentProfileService.indiaNow();
    _returningServices!.studentProfile.attendance = <String>{
      for (final day in <int>[
        1,
        3,
        5,
        7,
        9,
        12,
        14,
        17,
        19,
        21,
        24,
        26,
        demoNow.day
      ])
        if (day <= demoNow.day)
          StudentProfileService.dayKey(
              DateTime(demoNow.year, demoNow.month, day)),
    };
    _servicesBn = await buildShotServices(
      prefs: _shotPrefsBn,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
    // The admin console renders on sample data: no Supabase project, no admin
    // account, and every tab (Students, Plans, Usage, Promos) filled as it
    // would be in production.
    _servicesAdmin = await buildShotServices(
      prefs: _shotPrefs,
      pulseController: _shotPulse,
      reviewController: _shotReview,
    );
    _servicesAdmin!.admin.enableDemoMode();
    // Show the gate's "sample-data preview" card in the shot, as it appears
    // on the web build.
    // ignore: invalid_use_of_visible_for_testing_member
    AdminService.debugDemoAvailable = true;
  },
);

TeacherServices? _services;
TeacherServices? _servicesBn;
TeacherServices? _returningServices;
TeacherServices? _servicesAdmin;

/// The bundled WBBSE contents, parsed from the file the app ships.
SyllabusCatalog _bundledSyllabus() => SyllabusCatalog.parse(
    File(SyllabusCatalog.wbbseAssetPath).readAsStringSync());

final List<Shot> shots = <Shot>[
  Shot(
      name: 'subject_picker',
      dark: false,
      logicalSize: const Size(390, 1250),
      build: () => Scaffold(
          body: SafeArea(
              child: StudentProfileEditor(
                  service: _returningServices!.studentProfile, bn: false)))),
  // The 91 KB WBBSE asset never finishes loading through the test asset
  // channel under fake async (the 42 KB NCTB one did), so the shot hands
  // the screen the same bundled file parsed up front instead of leaving
  // the spinner on the photograph. The app itself loads it normally.
  Shot(
      name: 'syllabus_math',
      dark: false,
      logicalSize: const Size(390, 1250),
      build: () => SyllabusScreen(
          subject: 'Mathematics',
          classLevel: '৯',
          catalog: _bundledSyllabus())),
  Shot(
      name: 'syllabus_bangla',
      dark: false,
      logicalSize: const Size(390, 1250),
      build: () => SyllabusScreen(
          subject: 'গণিত', classLevel: '৯', catalog: _bundledSyllabus())),
  Shot(
      name: 'saved_lessons',
      dark: false,
      build: () => const AppShell(initialIndex: 1)),
  Shot(
      name: 'saved_lesson',
      dark: false,
      build: () =>
          SavedLessonScreen(record: _returningServices!.scans.records.first)),
  Shot(
      name: 'profile_demo',
      dark: false,
      logicalSize: const Size(390, 1440),
      build: () => const AppShell(initialIndex: 2)),
  Shot(
      name: 'profile',
      dark: false,
      build: () => const AppShell(initialIndex: 2)),
  Shot(name: 'home', dark: false, build: () => const AppShell()),
  Shot(name: 'home_returning', dark: false, build: () => const AppShell()),
  // Home with a returning student: the "আজ কী পড়ব?" card offers the
  // misses to retry and yesterday's lesson to revise, with the 7-day row.
  Shot(
    name: 'home_today_plan_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1': jsonEncode(_todayPlanShotSessions()),
    },
    build: () => const AppShell(),
  ),
  Shot(
    name: 'login',
    build: () => const AuthScreen(onFinished: null),
    logicalSize: const Size(360, 740),
    textScale: 1.3,
  ),
  Shot(
      name: 'login_bangla', build: () => _BanglaLoginShot(prefs: _shotPrefsBn)),
  Shot(name: 'premium', build: () => const PremiumScreen(embedded: true)),
  Shot(name: 'history', build: () => const HistoryScreen()),
  Shot(name: 'admin', build: () => const AdminHomeScreen()),
  Shot(
      name: 'admin_students',
      logicalSize: const Size(390, 1250),
      build: () => const AdminHomeScreen(initialTabIndex: 1)),
  Shot(
      name: 'admin_plans',
      logicalSize: const Size(390, 1250),
      build: () => const AdminHomeScreen(initialTabIndex: 2)),
  Shot(
      name: 'admin_usage',
      logicalSize: const Size(390, 1400),
      build: () => const AdminHomeScreen(initialTabIndex: 3)),
  Shot(
      name: 'admin_config',
      logicalSize: const Size(390, 1400),
      build: () => const AdminHomeScreen(initialTabIndex: 5)),
  Shot(
      name: 'admin_promos',
      logicalSize: const Size(390, 1100),
      build: () => const AdminHomeScreen(initialTabIndex: 6)),
  Shot(
      name: 'admin_audit',
      logicalSize: const Size(390, 1100),
      build: () => const AdminHomeScreen(initialTabIndex: 7)),
  Shot(
      name: 'admin_server',
      logicalSize: const Size(390, 1100),
      build: () => const AdminHomeScreen(initialTabIndex: 8)),
  Shot(name: 'admin_gate', build: () => const AdminGateScreen()),
  // Chat Studio mid-quiz: one question answered (feedback + explanation
  // visible), Bangla, light theme — the interactive MCQ card as a student
  // sees it after tapping an option.
  Shot(
    name: 'chat_quiz_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_quizShotSession().toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  // The same quiz finished: score card with play-again / practice-my-misses /
  // share, plus the follow-up chips under the newest reply.
  Shot(
    name: 'chat_quiz_result_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_quizShotSession(results: true).toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  // 🎮 in a fresh, subject-less chat: Madam asks which subject first, with
  // the student's subjects as chips — no random quiz, no credit spent yet.
  Shot(
    name: 'chat_quiz_subject_pick_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_quizSubjectPickShotSession().toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  // A fresh chat for a returning student: the empty state knows what was
  // last studied (three days ago) and offers to continue it, plus subject
  // starters and a few ideas — no developer bars, one slim context row.
  Shot(
    name: 'chat_home_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(_chatHomeShotSessions().map((s) => s.toJson()).toList()),
    },
    build: () => const ChatStudioScreen(),
  ),
  // "New chat" after a gap: Madam opens with a recall prompt for the last
  // lesson and two chips (quiz on it / explain again) — written locally.
  Shot(
    name: 'chat_revision_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_chatRevisionShotSession().toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  // Madam's answer with a picture: the photosynthesis flow she drew from
  // the JSON block (inputs → steps → outputs, note underneath), with the
  // 📊 chip among the follow-ups.
  Shot(
    name: 'chat_diagram_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_chatDiagramShotSession().toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  // A ready-made textbook drawing: the student asked about the plant cell
  // and Madam picked the bundled picture by id.
  Shot(
    name: 'chat_diagram_library_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_chatDiagramLibraryShotSession().toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  // Madam drew this one herself: the student asked for the eclipse and the
  // answer ended with a fenced svg block, sanitised and drawn in the card.
  Shot(
    name: 'chat_diagram_ai_svg_bangla',
    dark: false,
    preferences: <String, Object>{
      'ai_teacher_hub_sessions_v1':
          jsonEncode(<Object>[_chatDiagramSvgShotSession().toJson()]),
    },
    build: () => const ChatStudioScreen(),
  ),
  Shot(
    name: 'settings',
    build: () => SettingsScreen(
      pulseController: _shotPulse,
      preferences: _shotPrefs,
      reviewController: _shotReview,
    ),
  ),
];

/// In-memory services for offline screenshot rendering.
/// A saved session whose answer carries a flow diagram: what the student
/// sees after asking for the picture.
HubChatSession _chatDiagramShotSession() {
  final now = DateTime(2026, 12, 5, 10, 2);
  final asked = now.subtract(const Duration(minutes: 1));
  return HubChatSession(
    id: 'shot-diagram',
    title: 'সালোকসংশ্লেষণ',
    subject: 'Science',
    createdAt: asked,
    updatedAt: now,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'shot-diagram-q',
        role: HubTurnRole.user,
        content: 'সালোকসংশ্লেষণ কী? ছবি দিয়ে দেখাও।',
        createdAt: asked,
      ),
      HubChatTurn(
        id: 'shot-diagram-a',
        role: HubTurnRole.assistant,
        content:
            'সালোকসংশ্লেষণ হলো সবুজ উদ্ভিদের সূর্যালোকের সাহায্যে খাদ্য তৈরির '
            'প্রক্রিয়া। পাতার ক্লোরোফিল আলো শোষণ করে, আর জল ও কার্বন ডাই-অক্সাইড '
            'থেকে গ্লুকোজ বানায় — সাথে বেরিয়ে যায় অক্সিজেন।',
        createdAt: now,
        meta: const HubTurnMeta(model: 'gemini-test'),
        diagram: HubDiagram.parseJson(
                '{"kind":"flow","title":"সালোকসংশ্লেষণ প্রক্রিয়া",'
                '"inputs":[{"label":"জল (H₂O)","sub":"শিকড় থেকে আসে"},'
                '{"label":"কার্বন ডাই-অক্সাইড","sub":"বাতাস থেকে আসে"}],'
                '"steps":[{"label":"ক্লোরোপ্লাস্ট","sub":"পাতার সবুজ অংশ"},'
                '{"label":"ক্লোরোফিল + সূর্যালোক","sub":"আলোর শক্তি শোষণ"}],'
                '"outputs":[{"label":"গ্লুকোজ","sub":"উদ্ভিদের খাদ্য"},'
                '{"label":"অক্সিজেন (O₂)","sub":"বাতাসে ছাড়ে"}],'
                '"note":"সূর্যালোক থাকলেই সবুজ পাতায় খাদ্য তৈরি হয় — এটাই সালোকসংশ্লেষণ।"}') ??
            const HubDiagram(kind: HubDiagramKind.flow, title: 'সালোকসংশ্লেষণ'),
        replies: hubQuickReplies(bn: true, turnHasQuiz: false),
      ),
    ],
  );
}

/// The same question about the plant cell, answered with the bundled drawing.
HubChatSession _chatDiagramLibraryShotSession() {
  final now = DateTime(2026, 12, 5, 10, 6);
  final asked = now.subtract(const Duration(minutes: 1));
  return HubChatSession(
    id: 'shot-diagram-library',
    title: 'উদ্ভিদ কোষ',
    subject: 'Science',
    createdAt: asked,
    updatedAt: now,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'shot-diagram-lib-q',
        role: HubTurnRole.user,
        content: 'উদ্ভিদ কোষের গঠন বোঝাও',
        createdAt: asked,
      ),
      HubChatTurn(
        id: 'shot-diagram-lib-a',
        role: HubTurnRole.assistant,
        content: 'উদ্ভিদ কোষের চারপাশে মোটা কোষপ্রাচীর থাকে, ভেতরে কোষঝিল্লি। '
            'মাঝখানে বড় ভ্যাকুওল, আর সবুজ ক্লোরোপ্লাস্টেই সালোকসংশ্লেষণ হয়। '
            'ছবিতে অংশগুলো দেখে নাও।',
        createdAt: now,
        meta: const HubTurnMeta(model: 'gemini-test'),
        diagram: HubDiagram.parseJson('{"kind":"library","id":"plant_cell"}') ??
            const HubDiagram(
                kind: HubDiagramKind.library,
                title: 'উদ্ভিদ কোষের গঠন',
                libraryId: 'plant_cell'),
        replies: hubQuickReplies(bn: true, turnHasQuiz: false),
      ),
    ],
  );
}

/// What Madam sent for the eclipse question — a free SVG drawing, the kind
/// of figure none of the JSON shapes or ready-made pictures covers.
const String _eclipseSvg = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 420 240" width="420" height="240">
  <text x="8" y="22" font-family="NotoSansBengali, Roboto" font-size="13" font-weight="bold" fill="#263238">সূর্যগ্রহণ কেন হয়</text>
  <text x="412" y="22" font-family="NotoSansBengali, Roboto" font-size="8" text-anchor="end" fill="#90A4AE">চিত্রটি মাপ অনুযায়ী নয়</text>

  <!-- sun -->
  <circle cx="55" cy="120" r="34" fill="#FFB300" stroke="#F57F17" stroke-width="1.5"/>
  <text x="55" y="66" font-family="NotoSansBengali, Roboto" font-size="11" font-weight="bold" text-anchor="middle" fill="#263238">সূর্য</text>
  <text x="55" y="77" font-family="NotoSansBengali, Roboto" font-size="8.5" text-anchor="middle" fill="#607D8B">Sun</text>

  <!-- light rays -->
  <line x1="86" y1="96" x2="189" y2="111" stroke="#F9A825" stroke-width="1.2"/>
  <line x1="89" y1="120" x2="189" y2="120" stroke="#F9A825" stroke-width="1.2"/>
  <line x1="86" y1="144" x2="189" y2="129" stroke="#F9A825" stroke-width="1.2"/>

  <!-- penumbra, earth, umbra (umbra drawn over earth so the dark band shows) -->
  <polygon points="211,109 345,97 345,143 211,131" fill="#B0BEC5" opacity="0.55"/>
  <circle cx="350" cy="120" r="20" fill="#42A5F5" stroke="#1565C0" stroke-width="1.5"/>
  <polygon points="211,109 350,113 350,127 211,131" fill="#37474F" opacity="0.8"/>

  <!-- moon -->
  <circle cx="200" cy="120" r="11" fill="#78909C" stroke="#455A64" stroke-width="1.5"/>
  <text x="200" y="92" font-family="NotoSansBengali, Roboto" font-size="11" font-weight="bold" text-anchor="middle" fill="#263238">চাঁদ</text>
  <text x="200" y="103" font-family="NotoSansBengali, Roboto" font-size="8.5" text-anchor="middle" fill="#607D8B">Moon</text>

  <!-- earth label -->
  <text x="350" y="160" font-family="NotoSansBengali, Roboto" font-size="11" font-weight="bold" text-anchor="middle" fill="#263238">পৃথিবী</text>
  <text x="350" y="171" font-family="NotoSansBengali, Roboto" font-size="8.5" text-anchor="middle" fill="#607D8B">Earth</text>

  <!-- shadow labels -->
  <line x1="262" y1="160" x2="262" y2="121" stroke="#37474F" stroke-width="0.8"/>
  <text x="262" y="170" font-family="NotoSansBengali, Roboto" font-size="10.5" font-weight="bold" text-anchor="middle" fill="#263238">ছায়া</text>
  <text x="262" y="180" font-family="NotoSansBengali, Roboto" font-size="8.5" text-anchor="middle" fill="#607D8B">umbra — পূর্ণ সূর্যগ্রহণ দেখা যায়</text>
  <line x1="330" y1="194" x2="318" y2="141" stroke="#607D8B" stroke-width="0.8"/>
  <text x="330" y="204" font-family="NotoSansBengali, Roboto" font-size="10.5" font-weight="bold" text-anchor="middle" fill="#263238">অর্ধছায়া</text>
  <text x="330" y="214" font-family="NotoSansBengali, Roboto" font-size="8.5" text-anchor="middle" fill="#607D8B">penumbra — আংশিক সূর্যগ্রহণ</text>

  <text x="8" y="230" font-family="NotoSansBengali, Roboto" font-size="9.5" fill="#546E7A">চাঁদ সূর্য ও পৃথিবীর মাঝে এলে সূর্যের আলো আটকে পৃথিবীর ওপর ছায়া পড়ে — এটাই সূর্যগ্রহণ।</text>
</svg>
''';

/// The same exchange as it happens live: the answer ends with the svg block,
/// which the app sanitises and draws — exactly what extract() would store.
HubChatSession _chatDiagramSvgShotSession() {
  final now = DateTime(2026, 12, 5, 11, 2);
  final asked = now.subtract(const Duration(minutes: 1));
  final cleaned = HubSvgSanitizer.clean(_eclipseSvg)!;
  return HubChatSession(
    id: 'shot-diagram-svg',
    title: 'সূর্যগ্রহণ',
    subject: 'Science',
    createdAt: asked,
    updatedAt: now,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'shot-diagram-svg-q',
        role: HubTurnRole.user,
        content: 'সূর্যগ্রহণ কেন হয়? ছবি দিয়ে দেখাও',
        createdAt: asked,
      ),
      HubChatTurn(
        id: 'shot-diagram-svg-a',
        role: HubTurnRole.assistant,
        content: 'সূর্যগ্রহণ হয় যখন চাঁদ ঠিক সূর্য ও পৃথিবীর মাঝখানে চলে আসে। '
            'তখন চাঁদ সূর্যের আলো আটকে দেয়, আর পৃথিবীর ওপর তার ছায়া পড়ে। '
            'ছায়ার গাঢ় অংশ (ছায়া) থেকে পূর্ণ সূর্যগ্রহণ দেখা যায়, '
            'হালকা অংশ (অর্ধছায়া) থেকে আংশিক সূর্যগ্রহণ।',
        createdAt: now,
        meta: const HubTurnMeta(model: 'gemini-test'),
        diagram: HubDiagram(
          kind: HubDiagramKind.svg,
          title: 'সূর্যগ্রহণ কেন হয়',
          svg: cleaned.svg,
        ),
        replies: hubQuickReplies(bn: true, turnHasQuiz: false),
      ),
    ],
  );
}

/// The login screen in Bangla, which is the default for the home market and the
/// layout most likely to overflow: Bangla strings run longer than English.
class _BanglaLoginShot extends StatelessWidget {
  const _BanglaLoginShot({required this.prefs});

  final AppPreferences prefs;

  @override
  Widget build(BuildContext context) => AuthScreen(
        onFinished: null,
        key: ValueKey<String>('login-${prefs.isBangla}'),
      );
}

/// A Bangla copy of the shared preferences, so the Bangla shot really renders
/// Bangla instead of re-using the English scope.
final AppPreferences _shotPrefsBn = AppPreferences.inMemory(
  themeMode: ThemeMode.light,
  isBangla: true,
);

Future<TeacherServices> buildShotServices({
  required AppPreferences prefs,
  required AppPulseController pulseController,
  required SmartReviewController reviewController,
}) {
  return TeacherServices.forShots(
    preferences: prefs,
    pulseController: pulseController,
    reviewController: reviewController,
  );
}

const String _shotQuizJson = '{"questions":['
    '{"id":1,"prompt":"সালোকসংশ্লেষণের সময় উদ্ভিদ কোন গ্যাস শোষণ করে?","options":["অক্সিজেন","নাইট্রোজেন","কার্বন ডাই-অক্সাইড","হাইড্রোজেন"],"correct_index":2,"explanation":"সালোকসংশ্লেষণে পাতা বাতাস থেকে কার্বন ডাই-অক্সাইড নেয় এবং অক্সিজেন ছাড়ে।"},'
    '{"id":2,"prompt":"সালোকসংশ্লেষ কোথায় হয়?","options":["মাইটোকন্ড্রিয়া","ক্লোরোপ্লাস্ট","নিউক্লিয়াস","রাইবোসোম"],"correct_index":1,"explanation":"ক্লোরোপ্লাস্টে থাকা ক্লোরোফিল আলো শোষণ করে।"},'
    '{"id":3,"prompt":"সালোকসংশ্লেষণে কোন গ্যাস নির্গত হয়?","options":["কার্বন ডাই-অক্সাইড","নাইট্রোজেন","অক্সিজেন","হিলিয়াম"],"correct_index":2,"explanation":"গ্লুকোজ তৈরির পাশাপাশি অক্সিজেন উপজাত হিসেবে বের হয়।"},'
    '{"id":4,"prompt":"সালোকসংশ্লেষণের জন্য কোনটি অপরিহার্য?","options":["অন্ধকার","সূর্যালোক ও ক্লোরোফিল","শুধু মাটি","শুধু জল"],"correct_index":1,"explanation":"সূর্যালোক ও ক্লোরোফিল ছাড়া সালোকসংশ্লেষ হয় না।"},'
    '{"id":5,"prompt":"সালোকসংশ্লেষণের প্রধান উৎপাদন কী?","options":["প্রোটিন","গ্লুকোজ","চর্বি","ভিটামিন"],"correct_index":1,"explanation":"জল ও কার্বন ডাই-অক্সাইড থেকে গ্লুকোজ তৈরি হয়।"}'
    ']}';

/// A saved Chat Studio session frozen mid-quiz for the `chat_quiz_bangla` shot.
/// The app's theme says "no family" (the phone's default) plus a Bangla
/// fallback everywhere it writes a TextStyle. The harness has no default
/// font, so every style that names none gets Roboto here — text themes and
/// the component themes the app styles by hand (app bar, chips, buttons,
/// nav bar, dialogs). Styles that inherit from these pick it up too.
ThemeData _shotTheme(ThemeData base) {
  TextStyle? fonted(TextStyle? s) => s?.copyWith(
        fontFamily: 'Roboto',
        fontFamilyFallback: const <String>['NotoSansBengali'],
      );
  WidgetStateProperty<TextStyle?>? fontedProperty(
          WidgetStateProperty<TextStyle?>? p) =>
      p == null
          ? null
          : WidgetStateProperty.resolveWith<TextStyle?>(
              (states) => fonted(p.resolve(states)));
  TextTheme fonts(TextTheme t) => t.apply(
        fontFamily: 'Roboto',
        fontFamilyFallback: const <String>['NotoSansBengali'],
      );
  final chip = base.chipTheme;
  final nav = base.navigationBarTheme;
  final dialog = base.dialogTheme;
  return base.copyWith(
    textTheme: fonts(base.textTheme),
    primaryTextTheme: fonts(base.primaryTextTheme),
    appBarTheme: base.appBarTheme
        .copyWith(titleTextStyle: fonted(base.appBarTheme.titleTextStyle)),
    chipTheme: chip.copyWith(labelStyle: fonted(chip.labelStyle)),
    filledButtonTheme: FilledButtonThemeData(
      style: (base.filledButtonTheme.style ?? const ButtonStyle()).copyWith(
          textStyle: fontedProperty(base.filledButtonTheme.style?.textStyle)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: (base.outlinedButtonTheme.style ?? const ButtonStyle()).copyWith(
          textStyle: fontedProperty(base.outlinedButtonTheme.style?.textStyle)),
    ),
    navigationBarTheme: nav.copyWith(
      labelTextStyle: fontedProperty(nav.labelTextStyle),
    ),
    dialogTheme: dialog.copyWith(
      titleTextStyle: fonted(dialog.titleTextStyle),
      contentTextStyle: fonted(dialog.contentTextStyle),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
        contentTextStyle: fonted(base.snackBarTheme.contentTextStyle)),
  );
}

/// Real fonts for every shot, because the harness ships none: Roboto for
/// Latin (Android's default UI font, which the SDK ships next to
/// MaterialIcons — never a hard-coded install path) and the app's bundled
/// Noto Sans Bengali for Bangla. Both weights, so bold is bold rather than
/// smeared. A missing file stops the suite: a shot of boxes is worse than no
/// shot, it looks like a layout bug.
Future<void> _loadShotFonts() async {
  final sdk = _sdkRoot();
  final fonts = <(String, String)>[
    ('Roboto', '$sdk/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf'),
    ('Roboto', '$sdk/bin/cache/artifacts/material_fonts/Roboto-Medium.ttf'),
    ('Roboto', '$sdk/bin/cache/artifacts/material_fonts/Roboto-Bold.ttf'),
    (
      'NotoSansBengali',
      'assets/fonts/NotoSansBengali-Regular.ttf',
    ),
    (
      'NotoSansBengali',
      'assets/fonts/NotoSansBengali-Bold.ttf',
    ),
  ];
  for (final (family, path) in fonts) {
    final file = File(path);
    if (!file.existsSync()) {
      throw StateError(
        'shot fonts: "$family" points at $path, which does not exist. '
        'Fix _loadShotFonts in shot_registry.dart.',
      );
    }
    final loader = FontLoader(family)
      ..addFont(
          Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())));
    await loader.load();
  }
}

/// FLUTTER_ROOT when set; otherwise the SDK that runs this test — the test
/// process lives at <sdk>/bin/cache/dart-sdk/bin/dart, five parents up.
String _sdkRoot() {
  for (final root in <String>[
    Platform.environment['FLUTTER_ROOT'] ?? '',
    if (Platform.resolvedExecutable.isNotEmpty)
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path,
  ]) {
    if (root.isNotEmpty && Directory('$root/bin/cache').existsSync()) {
      return root;
    }
  }
  throw StateError(
    'shot fonts: Flutter SDK root not found (FLUTTER_ROOT unset and '
    '${Platform.resolvedExecutable} is not inside an SDK).',
  );
}

/// Two past chats for the home plan shot: a Physical Science lesson two days
/// ago and a Life Science quiz yesterday with two misses (nothing today, so
/// the goal line is still open). Dates are relative to the clock because the
/// card only looks back seven days - a fixed date would age out of the shot.
List<Map<String, dynamic>> _todayPlanShotSessions() {
  final now = DateTime.now();
  final lessonAt = DateTime(now.year, now.month, now.day, 19, 5)
      .subtract(const Duration(days: 2));
  final quizAt = DateTime(now.year, now.month, now.day, 7, 40)
      .subtract(const Duration(days: 1));
  var quiz = HubQuizState.parseAiResponse(
    _shotQuizJson,
    topic: 'সালোকসংশ্লেষ',
    subject: 'Life Science',
  );
  quiz = quiz
      .answer(2)
      .next()
      .answer(0)
      .next()
      .answer(1)
      .next()
      .answer(1)
      .next()
      .answer(1)
      .next();
  return <Map<String, dynamic>>[
    HubChatSession(
      id: 'shot-plan-1',
      title: 'সালোকসংশ্লেষ কুইজ',
      subject: 'Life Science',
      createdAt: quizAt,
      updatedAt: quizAt,
      messages: <HubChatTurn>[
        HubChatTurn(
          id: 'sp-u1',
          role: HubTurnRole.user,
          content: 'সালোকসংশ্লেষ নিয়ে গেম খেলি',
          createdAt: quizAt,
        ),
        HubChatTurn(
          id: 'sp-a1',
          role: HubTurnRole.assistant,
          content: hubQuizIntroText(5, bn: true),
          apiText: quiz.apiSummary(bn: true),
          createdAt: quizAt.add(const Duration(minutes: 1)),
          quiz: quiz,
        ),
      ],
    ).toJson(),
    HubChatSession(
      id: 'shot-plan-2',
      title: 'আলোর প্রতিফলন',
      subject: 'Physical Science',
      createdAt: lessonAt,
      updatedAt: lessonAt,
      messages: <HubChatTurn>[
        HubChatTurn(
          id: 'sp-u2',
          role: HubTurnRole.user,
          content: 'আলোর প্রতিফলন কী?',
          createdAt: lessonAt,
        ),
        HubChatTurn(
          id: 'sp-a2',
          role: HubTurnRole.assistant,
          content:
              'আলোর প্রতিফলন হলো কোনো তলে আলো পড়ে আগের মাধ্যমে ফিরে আসার ঘটনা। '
              'দর্পণ বা মসৃণ তলে আলো নিয়ম মেনে ফিরে আসে — আপতন কোণ যত, প্রতিফলন কোণও তত।',
          createdAt: lessonAt.add(const Duration(minutes: 1)),
          meta: const HubTurnMeta(model: 'gemini-3-flash-preview'),
        ),
      ],
    ).toJson(),
  ];
}

/// The newest session is still empty (a student who tapped "new chat" and
/// left); the one before it holds a Science lesson from three days ago, so
/// the empty state has something real to resume.
List<HubChatSession> _chatHomeShotSessions() {
  final now = DateTime(2026, 12, 5, 9, 10);
  final then = DateTime(2026, 12, 2, 16, 5);
  return <HubChatSession>[
    HubChatSession(
      id: 'shot-fresh',
      title: '',
      createdAt: now,
      updatedAt: now,
      messages: const <HubChatTurn>[],
    ),
    HubChatSession(
      id: 'shot-old-lesson',
      title: 'সালোকসংশ্লেষ কী?',
      subject: 'Science',
      createdAt: then,
      updatedAt: then,
      messages: <HubChatTurn>[
        HubChatTurn(
          id: 'shot-old-q',
          role: HubTurnRole.user,
          content: 'সালোকসংশ্লেষ কী?',
          createdAt: then,
        ),
        HubChatTurn(
          id: 'shot-old-a',
          role: HubTurnRole.assistant,
          content:
              'সালোকসংশ্লেষ হলো সবুজ উদ্ভিদের আলোর উপস্থিতিতে নিজেদের খাদ্য তৈরি করার প্রক্রিয়া।',
          createdAt: then.add(const Duration(minutes: 1)),
        ),
      ],
    ),
  ];
}

/// Exactly what `newChat()` writes when the last lesson is a few days old.
HubChatSession _chatRevisionShotSession() {
  final now = DateTime(2026, 12, 5, 9, 12);
  return HubChatSession(
    id: 'shot-revision',
    title: 'রিভিশন',
    subject: 'Science',
    createdAt: now,
    updatedAt: now,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'shot-revision-a',
        role: HubTurnRole.assistant,
        content: hubRevisionGreetingText(
          bn: true,
          question: 'সালোকসংশ্লেষ কী?',
          subject: 'বিজ্ঞান',
          daysAgo: 3,
        ),
        createdAt: now,
        replies: hubRevisionReplies(bn: true, topic: 'সালোকসংশ্লেষ কী?'),
      ),
    ],
  );
}

HubChatSession _quizSubjectPickShotSession() {
  final now = DateTime(2026, 12, 2, 14, 36);
  const subjects = <String>[
    'Bengali',
    'English',
    'Mathematics',
    'Physical Science',
    'Life Science',
    'History',
  ];
  return HubChatSession(
    id: 'shot-quiz-pick',
    title: 'কুইজ খেলব',
    createdAt: now,
    updatedAt: now,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'shot-ask',
        role: HubTurnRole.assistant,
        content: hubQuizSubjectQuestionText(bn: true),
        createdAt: now,
        replies: <HubQuickReply>[
          for (final s in subjects)
            HubQuickReply(
              label: SubjectCatalog.label(s, true),
              prompt: hubQuizSubjectPromptText(SubjectCatalog.label(s, true),
                  bn: true),
            ),
        ],
      ),
    ],
  );
}

HubChatSession _quizShotSession({bool results = false}) {
  final now = DateTime(2026, 12, 2, 14, 36);
  var quiz = HubQuizState.parseAiResponse(_shotQuizJson, topic: 'সালোকসংশ্লেষ');
  if (results) {
    // 2 right, 3 wrong: every result-card button has something to show.
    for (final pick in <int>[2, 0, 1, 3, 2]) {
      quiz = quiz.answer(pick).next();
    }
  } else {
    quiz = quiz.answer(2).next().answer(0);
  }
  return HubChatSession(
    id: 'shot-quiz',
    title: 'সালোকসংশ্লেষ কুইজ',
    subject: 'বিজ্ঞান',
    createdAt: now,
    updatedAt: now,
    messages: <HubChatTurn>[
      HubChatTurn(
        id: 'shot-q1',
        role: HubTurnRole.user,
        content: 'সালোকসংশ্লেষ নিয়ে গেম খেলি',
        createdAt: now,
      ),
      HubChatTurn(
        id: 'shot-a1',
        role: HubTurnRole.assistant,
        content: hubQuizIntroText(5, bn: true),
        apiText: quiz.apiSummary(bn: true),
        createdAt: now,
        meta: const HubTurnMeta(
          model: 'gemini-3-flash-preview',
          ttftMs: 2100,
          latencyMs: 3400,
          promptTokens: 640,
          completionTokens: 210,
        ),
        quiz: quiz,
      ),
    ],
  );
}
