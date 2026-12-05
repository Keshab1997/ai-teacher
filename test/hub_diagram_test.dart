import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/chat_studio/hub_chat_engine.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/chat_studio/hub_diagram_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/admin_service.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/app_preferences.dart';
import 'package:ai_teacher/services/entitlement_service.dart';
import 'package:ai_teacher/services/hub_diagram_library.dart';
import 'package:ai_teacher/services/hub_svg_sanitizer.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/remote_config_service.dart';
import 'package:ai_teacher/services/scan_store.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:ai_teacher/theme/app_theme.dart';
import 'package:ai_teacher/widgets/hub_diagram_card.dart';
import 'package:app_pulse_kit/app_pulse_kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_crash_diagnostics_kit/smart_crash_diagnostics_kit.dart';
import 'package:smart_legal_consent_kit/smart_legal_consent_kit.dart';
import 'package:smart_onboarding_kit/smart_onboarding_kit.dart';
import 'package:smart_paywall_pro_kit/smart_paywall_pro_kit.dart';
import 'package:smart_review_feedback/smart_review_feedback.dart';
import 'package:smart_voice_speech_kit/smart_voice_speech_kit.dart';

const String kFlowJson =
    '{"kind":"flow","title":"সালোকসংশ্লেষণ","inputs":[{"label":"জল","sub":"মাটি থেকে"},'
    '{"label":"কার্বন ডাই-অক্সাইড","sub":"বাতাস থেকে"}],'
    '"steps":[{"label":"ক্লোরোফিল","sub":"সূর্যালোক শোষণ করে"}],'
    '"outputs":[{"label":"গ্লুকোজ","sub":"খাদ্য"},{"label":"অক্সিজেন","sub":"বাতাসে যায়"}],'
    '"note":"সবুজ পাতায় খাদ্য তৈরির প্রক্রিয়া।"}';

const String kTreeJson =
    '{"kind":"tree","title":"উদ্ভিদের শ্রেণিবিন্যাস","root":{"label":"উদ্ভিদ","children":['
    '{"label":"ফুল হয় না","children":[{"label":"শৈবাল"},{"label":"মস"},{"label":"ফার্ন"}]},'
    '{"label":"ফুল হয়","children":[{"label":"একবীজপত্রী"},{"label":"দ্বিবীজপত্রী"}]}]}}';

HubDiagram _flow() => HubDiagram.parseJson(kFlowJson)!;
HubDiagram _tree() => HubDiagram.parseJson(kTreeJson)!;

Widget _host(Widget child, {double width = 400, double textScale = 1}) {
  return MaterialApp(
    theme: AppTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Center(
          child: SizedBox(width: width, child: child),
        ),
      ),
    ),
  );
}

/// A streamed reply the fake teacher returns; deltas are cut at sentence
/// ends so the test can watch the half-arrived picture block go by.
class _DiagramTeacher extends AiTeacherService {
  _DiagramTeacher(this.reply);

  final String reply;
  int streamCalls = 0;
  List<AiMessage>? lastStreamMessages;

  @override
  bool get isConfigured => true;

  @override
  Stream<AiStreamEvent> streamStudioMessages({
    required List<AiMessage> messages,
    required bool hasVisionImage,
    String action = 'doubt',
    String? studySessionId,
    bool ecoMode = false,
    bool autoTrimHistory = true,
    AiModelTier modelTier = AiModelTier.balanced,
  }) {
    streamCalls++;
    lastStreamMessages = messages;
    final controller = StreamController<AiStreamEvent>();
    // Two deltas: the first stops inside the fenced block (streaming state).
    final cut = reply.indexOf('"steps"');
    final first = cut > 0 ? reply.substring(0, cut) : reply;
    controller.add(AiStreamEvent(
      type: AiStreamEventType.delta,
      delta: first,
      accumulatedText: first,
    ));
    controller.add(AiStreamEvent(
      type: AiStreamEventType.delta,
      delta: reply.substring(first.length),
      accumulatedText: reply,
    ));
    controller.add(AiStreamEvent(
      type: AiStreamEventType.done,
      accumulatedText: reply,
      provider: 'google',
      model: 'gemini-test',
    ));
    unawaited(controller.close());
    return controller.stream;
  }
}

Future<TeacherServices> _services(AiTeacherService ai) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final prefs = await SharedPreferences.getInstance();
  final pulse = AppPulseController(
    source: MemoryPulseSource(const PulseConfig()),
    storage: InMemoryPulseStorage(),
    appVersion: '1.0.0',
    buildNumber: 1,
  );
  await pulse.init();
  final review = SmartReviewController(
    feedbackSink: MemoryFeedbackSink(),
    storage: InMemoryReviewStorage(),
    storeAdapter: FakeStoreReviewAdapter(),
    appName: 'AI Teacher',
    appVersion: '1.0.0',
    buildNumber: '1',
  );
  await review.init();
  final entitlement = await EntitlementService.init(
    prefs: prefs,
    billingBackend: FakeBillingBackend(shouldPurchaseSucceed: true),
  );
  return TeacherServices(
    preferences: AppPreferences.inMemory(isBangla: true),
    entitlement: entitlement,
    ai: ai,
    scans: ScanStore(prefs: prefs),
    pdf: PdfImportService(),
    voice: await SmartVoiceController.init(prefs: prefs),
    admin: await AdminService.init(prefs: prefs),
    remoteConfig: await RemoteConfigService.init(prefs: prefs),
    pulseController: pulse,
    reviewController: review,
    diagnosticsController: await CrashDiagnosticsController.init(
      appName: 'AI Teacher',
      installErrorHooks: false,
    ),
    onboardingController: OnboardingController(),
    legalController: await LegalConsentController.create(),
  );
}

Widget _app(TeacherServices services) {
  return TeacherScope(
    services: services,
    child: MaterialApp(
      theme: AppTheme.light(),
      home: const ChatStudioScreen(),
    ),
  );
}

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(
    find.byKey(const ValueKey<String>('studio-composer-input')),
    text,
  );
  await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
  await tester.pumpAndSettle();
}

void main() {
  group('HubDiagram.fromJson', () {
    test('flow keeps inputs/steps/outputs, title and note', () {
      final d = _flow();
      expect(d.kind, HubDiagramKind.flow);
      expect(d.title, 'সালোকসংশ্লেষণ');
      expect(
          d.inputs.map((n) => n.label), <String>['জল', 'কার্বন ডাই-অক্সাইড']);
      expect(d.inputs[0].sub, 'মাটি থেকে');
      expect(d.steps.single.label, 'ক্লোরোফিল');
      expect(d.outputs.length, 2);
      expect(d.note, 'সবুজ পাতায় খাদ্য তৈরির প্রক্রিয়া।');
    });

    test('a flow missing any column, or an unknown kind, is not a picture', () {
      expect(
          HubDiagram.parseJson(
              '{"kind":"flow","inputs":[{"label":"a"}],"steps":[{"label":"b"}]}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"pie","title":"x"}'), isNull);
      expect(HubDiagram.parseJson('not json at all'), isNull);
      expect(HubDiagram.parseJson(''), isNull);
    });

    test('cycle needs two steps; alias kinds and "detail" as sub are accepted',
        () {
      expect(HubDiagram.parseJson('{"kind":"cycle","steps":[{"label":"এক"}]}'),
          isNull);
      final d = HubDiagram.parseJson(
          '{"kind":"cycle","title":"জলচক্র","steps":[{"label":"বাষ্পীভবন","detail":"সমুদ্র থেকে"},{"label":"বৃষ্টিপাত"}]}');
      expect(d, isNotNull);
      expect(d!.kind, HubDiagramKind.cycle);
      expect(d.steps, hasLength(2));
      expect(d.steps.first.sub, 'সমুদ্র থেকে');
      // Aliases the model tends to write.
      expect(
          HubDiagram.parseJson(kFlowJson.replaceAll('"flow"', '"process"'))
              ?.kind,
          HubDiagramKind.flow);
      expect(
          HubDiagram.parseJson(
                  '{"kind":"classification","title":"t","root":{"label":"a","children":[{"label":"b"}]}}')
              ?.kind,
          HubDiagramKind.tree);
      expect(HubDiagram.parseJson('{"kind":"bar_chart","title":"t","bars":[]}'),
          isNull);
    });

    test('nodes without a label are dropped; long labels are shortened', () {
      final d = HubDiagram.parseJson(
          '{"kind":"cycle","steps":[{"label":""},{"label":"  ${'x' * 100}  "},{"label":"ok"}]}');
      expect(d!.steps, hasLength(2));
      expect(d.steps[0].label.length, lessThanOrEqualTo(60));
      expect(d.steps[0].label, endsWith('…'));
    });

    test('tree: root with children, caps at 16 boxes / 4 levels', () {
      final d = _tree();
      expect(d.kind, HubDiagramKind.tree);
      expect(d.root!.label, 'উদ্ভিদ');
      expect(d.root!.count, 8);
      expect(d.root!.depth, 3);
      expect(
          HubDiagram.parseJson(
              '{"kind":"tree","root":{"label":"শুধু শিকড়","children":[]}}'),
          isNull);
      // 33 boxes → too big to be readable on a phone.
      final many = List<String>.generate(
          16, (i) => '{"label":"c$i","children":[{"label":"x$i"}]}');
      expect(
          HubDiagram.parseJson(
              '{"kind":"tree","root":{"label":"r","children":[${many.join(',')}]}}'),
          isNull);
      // 5 levels deep → too deep.
      expect(
          HubDiagram.parseJson(
              '{"kind":"tree","root":{"label":"1","children":[{"label":"2","children":[{"label":"3","children":[{"label":"4","children":[{"label":"5"}]}]}]}]}}'),
          isNull);
    });

    test('number line: Bangla digits, range checks, marks outside dropped', () {
      final d = HubDiagram.parseJson(
          '{"kind":"numberLine","title":"সংখ্যা রেখা","min":"-৫","max":"৫","marks":[{"value":"২","label":"২"},{"value":9},{"value":"x"},{"value":-3.5}]}');
      expect(d, isNotNull);
      expect(d!.min, -5);
      expect(d.max, 5);
      expect(d.marks.map((m) => m.value), <double>[2, -3.5]);
      expect(d.marks.first.label, '২');
      expect(HubDiagram.parseJson('{"kind":"numberLine","min":5,"max":5}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"numberLine","min":0,"max":100}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"numberLine","max":5}'), isNull);
    });

    test('bar chart: needs two bars, drops negatives, keeps unit', () {
      final d = HubDiagram.parseJson(
          '{"kind":"barChart","title":"বিক্রি","unit":"টাকা","bars":[{"name":"শনি","value":"১২০"},{"label":"রবি","value":150},{"label":"মন্দ","value":-5},{"label":"","value":1},{"label":"x"}]}');
      expect(d, isNotNull);
      expect(d!.bars.map((b) => '${b.label}=${b.value}'),
          <String>['শনি=120.0', 'রবি=150.0']);
      expect(d.unit, 'টাকা');
      expect(
          HubDiagram.parseJson(
              '{"kind":"barChart","bars":[{"label":"a","value":1}]}'),
          isNull);
    });

    test(
        'geometry: points upper-cased, unknown ends dropped, right angles '
        'and polygon validated', () {
      final d = HubDiagram.parseJson(
          '{"kind":"geometry","title":"ত্রিভুজ","points":{"a":[0,0],"b":[3,0],"C":[0,4],"d":[1]},"segments":[["a","b","৩ সেমি"],["b","C"],["a","Z"],["a"]],"rightAngles":[["a","b","C"],["a","b","q"],["a","b"]],"polygon":["a","b","C","q"]}');
      expect(d, isNotNull);
      expect(d!.points.keys, containsAll(<String>['A', 'B', 'C']));
      expect(d.points.containsKey('D'), isFalse);
      expect(d.segments, hasLength(2));
      expect(d.segments.first, <String>['A', 'B', '৩ সেমি']);
      expect(d.segments[1], <String>['B', 'C']);
      expect(d.rightAngles, <List<String>>[
        <String>['A', 'B', 'C']
      ]);
      expect(d.polygon, <String>['A', 'B', 'C']);
      expect(
          HubDiagram.parseJson(
              '{"kind":"geometry","points":{"A":[0,0]},"segments":[["A","A"]]}'),
          isNull);
      expect(
          HubDiagram.parseJson(
              '{"kind":"geometry","points":{"A":[0,0],"B":[1,1]}}'),
          isNull);
    });

    test('library: id spellings are normalised; unknown ids are refused', () {
      expect(
          HubDiagram.parseJson('{"kind":"library","id":"Plant Cell"}')!
              .libraryId,
          'plant_cell');
      expect(
          HubDiagram.parseJson('{"kind":"library","diagram":"human-heart"}')!
              .libraryId,
          'human_heart');
      expect(
          HubDiagram.parseJson('{"kind":"library","id":"photosynthesis"}')!
              .libraryId,
          'photosynthesis_leaf');
      expect(HubDiagram.parseJson('{"kind":"library","id":"rocket"}'), isNull);
      expect(HubDiagram.parseJson('{"kind":"library"}'), isNull);
    });

    test('parseJson tolerates prose around the object', () {
      final d = HubDiagram.parseJson('Sure! ```json\n$kFlowJson\n``` done.');
      expect(d, isNotNull);
      expect(d!.title, 'সালোকসংশ্লেষণ');
    });
  });

  group('HubDiagram.extract', () {
    test('fenced diagram block: text without it, picture from it', () {
      final r = HubDiagram.extract(
          'সালোকসংশ্লেষণ মানে সবুজ পাতায় খাদ্য তৈরি।\n\n```diagram\n$kFlowJson\n```\n\nমনে রাখো: সূর্যালোক লাগবে।');
      expect(r.text,
          'সালোকসংশ্লেষণ মানে সবুজ পাতায় খাদ্য তৈরি।\n\nমনে রাখো: সূর্যালোক লাগবে।');
      expect(r.diagram, isNotNull);
      expect(r.diagram!.kind, HubDiagramKind.flow);
    });

    test('half-arrived block while streaming is hidden, text kept', () {
      final r = HubDiagram.extract(
          'প্রথম লাইন।\n```diagram\n{"kind":"flow","title":"x","inputs":[{"label":"a"}');
      expect(r.text, 'প্রথম লাইন।');
      expect(r.diagram, isNull);
    });

    test('```json block counts only when it is a diagram; quiz JSON stays', () {
      const quiz =
          '```json\n{"questions":[{"id":1,"prompt":"?","options":["a","b","c","d"],"correct_index":0}]}\n```';
      final q = HubDiagram.extract('Here is your quiz:\n$quiz');
      expect(q.text, contains('"questions"'));
      expect(q.diagram, isNull);
      final d = HubDiagram.extract('Look:\n```json\n$kTreeJson\n```');
      expect(d.text, 'Look:');
      expect(d.diagram?.kind, HubDiagramKind.tree);
      // An untagged fence too.
      final u = HubDiagram.extract('Look:\n```\n$kTreeJson\n```');
      expect(u.diagram?.kind, HubDiagramKind.tree);
      expect(u.text, 'Look:');
    });

    test('bare object with a kind is taken even without any fence', () {
      final r = HubDiagram.extract(
          'চিত্র:\n{"kind":"cycle","title":"জলচক্র","steps":[{"label":"বাষ্প"},{"label":"বৃষ্টি"}]}\nএটাই চক্র।');
      expect(r.text.replaceAll(RegExp(r'\s+'), ' '), 'চিত্র: এটাই চক্র।');
      expect(r.diagram?.kind, HubDiagramKind.cycle);
    });

    test('an invalid diagram block is removed but no picture is made', () {
      final r = HubDiagram.extract(
          'উত্তর।\n```diagram\n{"kind":"flow","inputs":[{"label":"a"}]}\n```');
      expect(r.text, 'উত্তর।');
      expect(r.diagram, isNull);
    });

    test('ordinary replies (with code fences or braces) are left alone', () {
      const math = 'সূত্র: {a}^{2} + {b}^{2} = {c}^{2}\n```\nprint("hi")\n```';
      final r = HubDiagram.extract(math);
      expect(r.text, math);
      expect(r.diagram, isNull);
    });
  });

  group('storage', () {
    test('toJson → fromJson round-trips every kind', () {
      final all = <HubDiagram>[
        _flow(),
        _tree(),
        HubDiagram.parseJson(
            '{"kind":"cycle","title":"জলচক্র","steps":[{"label":"ক","sub":"s"},{"label":"খ"}]}')!,
        HubDiagram.parseJson(
            '{"kind":"numberLine","title":"রেখা","min":-5,"max":5,"marks":[{"value":-3,"label":"−৩"}]}')!,
        HubDiagram.parseJson(
            '{"kind":"barChart","title":"বিক্রি","unit":"টাকা","bars":[{"label":"শনি","value":120},{"label":"রবি","value":150}]}')!,
        HubDiagram.parseJson(
            '{"kind":"geometry","title":"ত্রিভুজ","points":{"A":[0,0],"B":[3,0],"C":[0,4]},"segments":[["A","B","৩"],["B","C"],["A","C","৪"]],"rightAngles":[["A","B","C"]],"polygon":["A","B","C"]}')!,
        HubDiagram.parseJson(
            '{"kind":"library","id":"plant_cell","note":"n"}')!,
      ];
      for (final d in all) {
        final json = jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>;
        final back = HubDiagram.fromJson(json);
        expect(back, isNotNull, reason: 'kind ${d.kind}');
        expect(back!.toJson(), d.toJson(), reason: 'kind ${d.kind}');
      }
      // Wire names are the ones the protocol promises the model.
      expect(jsonEncode(_flow().toJson()), contains('"kind":"flow"'));
      final g = all[5];
      expect(g.toJson().containsKey('right_angles'), isTrue);
      expect(all[6].toJson()['id'], 'plant_cell');
    });

    test('apiSummary describes each picture for later turns', () {
      expect(_flow().apiSummary(),
          'flow diagram "সালোকসংশ্লেষণ": জল + কার্বন ডাই-অক্সাইড → ক্লোরোফিল → গ্লুকোজ + অক্সিজেন');
      expect(_tree().apiSummary(),
          'tree diagram "উদ্ভিদের শ্রেণিবিন্যাস" rooted at "উদ্ভিদ" (8 boxes)');
      expect(
          HubDiagram.parseJson(
                  '{"kind":"numberLine","title":"রেখা","min":-5,"max":5,"marks":[{"value":2.5}]}')!
              .apiSummary(),
          'number line "রেখা" from -5 to 5, marks at 2.5');
      expect(
          HubDiagram.parseJson('{"kind":"library","id":"dna"}')!.apiSummary(),
          startsWith('picture "ডিএনএ-র গঠন"'));
    });

    test('HubChatTurn stores the diagram and survives old sessions', () {
      final now = DateTime(2026, 12, 2);
      final t = HubChatTurn(
        id: 'a1',
        role: HubTurnRole.assistant,
        content: 'উত্তর',
        createdAt: now,
        diagram: _flow(),
      );
      final json = t.toJson();
      expect(json['diagram'], isA<Map<String, dynamic>>());
      final back = HubChatTurn.fromJson(json);
      expect(back.diagram?.kind, HubDiagramKind.flow);
      expect(back.diagram!.title, 'সালোকসংশ্লেষণ');
      // A session saved before pictures existed.
      final old = HubChatTurn.fromJson(<String, dynamic>{
        ...json,
      }..remove('diagram'));
      expect(old.diagram, isNull);
      expect(old.content, 'উত্তর');
      // copyWith keeps the picture unless told to clear it.
      expect(t.copyWith(content: 'x').diagram, isNotNull);
      expect(t.copyWith(content: 'x', clearDiagram: true).diagram, isNull);
    });

    test(
        'the protocol tells the model every shape and every ready-made '
        'picture', () {
      final p = hubDiagramProtocolBlock();
      for (final k in HubDiagramKind.values) {
        expect(p, contains('"kind":"${k.name}"'));
      }
      for (final e in HubDiagramLibrary.all) {
        expect(p, contains('${e.id} (${e.titleBn}'));
      }
      expect(p, contains('never in a quiz reply'));
      expect(p, contains('ONE'));
      // Madam decides herself; the student never has to ask.
      expect(p, contains('never has to ask'));
      // Never "I cannot draw"; never text or LaTeX drawings; a tree is for
      // classification only, one name per box.
      expect(p, contains('NEVER write that you cannot draw'));
      expect(p, contains('NEVER draw with text'));
      expect(p, contains('no LaTeX'));
      expect(p, contains('never for positions, rays'));
      expect(
          p,
          contains(
              'ONE name, Bangla in "label" and the English word in "sub"'));
      expect(p, contains('background stays white'));
      // The geometry example must be a real right angle (at A, not B).
      expect(p, contains('"rightAngles":[["A","B","C"]]'));
    });
  });

  group('HubDiagramLibrary', () {
    test('16 unique ids, each with its SVG on disk', () {
      expect(HubDiagramLibrary.all, hasLength(52));
      expect(HubDiagramLibrary.all.map((e) => e.id).toSet().length, 52);
      for (final e in HubDiagramLibrary.all) {
        expect(File(e.asset).existsSync(), isTrue, reason: e.asset);
        expect(e.titleBn, isNotEmpty);
        expect(e.titleEn, isNotEmpty);
        expect(e.keywords, isNotEmpty);
      }
    });

    test('normaliseId accepts the spellings a model writes', () {
      expect(HubDiagramLibrary.normaliseId('Plant Cell'), 'plant_cell');
      expect(HubDiagramLibrary.normaliseId('PLANT-CELL'), 'plant_cell');
      expect(HubDiagramLibrary.normaliseId('human heart'), 'human_heart');
      expect(HubDiagramLibrary.normaliseId('  '), isNull);
      expect(HubDiagramLibrary.normaliseId('space_station'), isNull);
      for (final e in HubDiagramLibrary.all) {
        for (final a in e.aliases) {
          expect(HubDiagramLibrary.normaliseId(a), e.id);
        }
      }
    });

    test('match finds a picture from the student\'s own words', () {
      expect(
          HubDiagramLibrary.match('উদ্ভিদ কোষের গঠন বোঝাও')?.id, 'plant_cell');
      expect(HubDiagramLibrary.match('explain photosynthesis simply')?.id,
          'photosynthesis_leaf');
      expect(HubDiagramLibrary.match('আমার হৃদপিণ্ড কীভাবে কাজ করে?')?.id,
          'human_heart');
      // Physics, maths, geography — and the words that must NOT trigger one.
      expect(HubDiagramLibrary.match('দণ্ডক কীভাবে কাজ করে?')?.id, 'lever');
      expect(HubDiagramLibrary.match('convex lens image formation')?.id,
          'convex_lens');
      expect(HubDiagramLibrary.match('ত্রিভুজের প্রকার কতগুলো?')?.id,
          'triangle_types');
      expect(HubDiagramLibrary.match('বৃত্তের পরিধি কীভাবে বের করে?')?.id,
          'circle_parts');
      expect(HubDiagramLibrary.match('পিথাগোরাসের উপপাদ্য প্রমাণ')?.id,
          'pythagoras_theorem');
      expect(HubDiagramLibrary.match('আগ্নেয় পর্বত কেন হয়?')?.id, 'volcano');
      expect(HubDiagramLibrary.match('বায়ুমণ্ডলের স্তরগুলো লিখো')?.id,
          'atmosphere_layers');
      expect(HubDiagramLibrary.match('নদীর গতিপথ ব্যাখ্যা করো')?.id,
          'river_course');
      // 'আগ্নেয় শিলা' is the rock cycle's, even though the volcano also
      // lists 'আগ্নেয়'; and a near-miss word must not fire at all.
      expect(HubDiagramLibrary.match('আগ্নেয় শিলা কীভাবে তৈরি হয়?')?.id,
          'rock_cycle');
      expect(HubDiagramLibrary.match('আমি গ্রহণ করতে পারলাম না'), isNull);
      expect(HubDiagramLibrary.match('এই জিনিসটা বুঝিয়ে দাও'), isNull);
      expect(HubDiagramLibrary.match('general knowledge question'), isNull);
      expect(HubDiagramLibrary.match('দ্বিতীয় বিশ্বযুদ্ধ কবে হয়?'), isNull);
      expect(HubDiagramLibrary.match(''), isNull);
    });

    test(
        'matchAnswer: a picture for the reply itself, only on a specific '
        'word in a real explanation', () {
      const lesson = 'হৃদপিণ্ড আমাদের শরীরের পাম্পের মতো কাজ করে। এর চারটি '
          'প্রকোষ্ঠ আছে — ডান অলিন্দ, ডান নিলয়, বাম অলিন্দ ও বাম নিলয়। '
          'লোহিত রক্ত কণিকা অক্সিজেন বহন করে সারা শরীরে সরবরাহ করে।';
      expect(HubDiagramLibrary.matchAnswer(lesson)?.id, 'human_heart');
      expect(
          HubDiagramLibrary.matchAnswer('A long note about photosynthesis '
                  'in leaves: light energy is turned into chemical energy, '
                  'chlorophyll absorbs the light, carbon dioxide and water '
                  'give glucose, and oxygen leaves through the stomata. That '
                  'is the whole process, step by step, for the student.')
              ?.id,
          'photosynthesis_leaf');
      // Too short to be an explanation.
      expect(HubDiagramLibrary.matchAnswer('হৃদপিণ্ড পাম্পের মতো।'), isNull);
      // A passing mention of a generic word is not the topic.
      expect(
          HubDiagramLibrary.matchAnswer('নদীর পাড়ে অনেক মানুষ বাস করে, '
              'কিন্তু প্রশ্নটা ছিল মুঘল আমলের ইতিহাস নিয়ে। সম্রাট আকবরের '
              'শাসনব্যবস্থা, তার রাজস্ব সংস্কার এবং মনসবদারি প্রথা নিয়ে '
              'বিস্তারিত আলোচনা করা হচ্ছে, এখানে ভূগোলের কোনো ব্যাখ্যা '
              'নেই, তাই ছবিরও দরকার নেই।'),
          isNull);
      expect(HubDiagramLibrary.matchAnswer(''), isNull);
    });

    test('catalogLine lists id + both titles', () {
      final line = HubDiagramLibrary.catalogLine();
      expect(line, contains('plant_cell (উদ্ভিদ কোষের গঠন; Plant cell)'));
      expect(line.split(', '), hasLength(52));
    });
  });

  group('quick replies', () {
    test('the 📊 chip is offered after a reply and after a quiz card', () {
      for (final quiz in <bool>[false, true]) {
        final bn = hubQuickReplies(bn: true, turnHasQuiz: quiz);
        expect(bn.map((r) => r.label), contains('📊 ছবি দাও'));
        expect(bn.firstWhere((r) => r.label == '📊 ছবি দাও').prompt,
            contains('ডায়াগ্রাম'));
        final en = hubQuickReplies(bn: false, turnHasQuiz: quiz);
        expect(en.map((r) => r.label), contains('📊 Draw it'));
        // The quiz chip stays last when it is there at all.
        if (!quiz) {
          expect(isHubQuizIntent(bn.last.prompt), isTrue);
          expect(isHubQuizIntent(en.last.prompt), isTrue);
        }
      }
    });
  });

  group('HubDiagramCard', () {
    testWidgets('flow: title, note, body, zoom sheet', (tester) async {
      await tester.pumpWidget(_host(HubDiagramCard(
        diagram: _flow(),
        isBangla: true,
        onZoom: () => showHubDiagramSheet(
            tester.element(find.byType(HubDiagramCard)),
            diagram: _flow(),
            isBangla: true),
      )));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('hub-diagram-card')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hub-diagram-body')),
          findsOneWidget);
      expect(find.text('সালোকসংশ্লেষণ'), findsOneWidget);
      expect(find.text('সবুজ পাতায় খাদ্য তৈরির প্রক্রিয়া।'), findsOneWidget);
      for (final label in <String>[
        'জল',
        'কার্বন ডাই-অক্সাইড',
        'ক্লোরোফিল',
        'গ্লুকোজ',
        'অক্সিজেন'
      ]) {
        expect(find.text(label, findRichText: true), findsOneWidget);
      }
      expect(find.byType(InteractiveViewer), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('hub-diagram-zoom')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsOneWidget);
      expect(find.text('ছবি — চেপে ধরে বড় করো'), findsOneWidget);
      // The sheet's copy carries no action buttons of its own.
      expect(find.byKey(const ValueKey<String>('hub-diagram-zoom')),
          findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey<String>('hub-diagram-sheet-close')));
      await tester.pumpAndSettle();
      expect(find.byType(InteractiveViewer), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('library: the bundled SVG is drawn under its own title',
        (tester) async {
      await tester.pumpWidget(_host(HubDiagramCard(
        diagram: HubDiagram.parseJson('{"kind":"library","id":"plant_cell"}')!,
        isBangla: true,
        showActions: false,
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('উদ্ভিদ কোষের গঠন'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hub-diagram-svg-plant_cell')),
          findsOneWidget);
      expect(
          find.byKey(const ValueKey<String>('hub-diagram-zoom')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('every ready-made picture renders (SVG parses, no overflow)',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final diagrams = <HubDiagram>[
        for (final e in HubDiagramLibrary.all)
          HubDiagram(kind: HubDiagramKind.library, title: '', libraryId: e.id),
      ];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(
            children: <Widget>[
              for (final d in diagrams)
                SizedBox(
                  width: 420,
                  child: HubDiagramCard(
                      diagram: d, isBangla: true, showActions: false),
                ),
            ],
          ),
        ),
      ));
      // ListView builds lazily: scroll through so every card is laid out.
      for (var i = 0; i < diagrams.length; i++) {
        await tester.scrollUntilVisible(
          find.byKey(
              ValueKey<String>('hub-diagram-svg-${diagrams[i].libraryId}')),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
            find.byKey(
                ValueKey<String>('hub-diagram-svg-${diagrams[i].libraryId}')),
            findsOneWidget);
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('wide tree scrolls sideways; narrow tree does not',
        (tester) async {
      Finder horizontalScroll() => find.descendant(
            of: find.byKey(const ValueKey<String>('hub-diagram-body')),
            matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.horizontal),
          );
      await tester.pumpWidget(
          _host(HubDiagramCard(diagram: _tree(), isBangla: true), width: 220));
      await tester.pumpAndSettle();
      expect(horizontalScroll(), findsOneWidget);
      expect(find.text('উদ্ভিদ', findRichText: true), findsOneWidget);

      final narrow = HubDiagram.parseJson(
          '{"kind":"tree","root":{"label":"র","children":[{"label":"ক"}]}}')!;
      await tester.pumpWidget(
          _host(HubDiagramCard(diagram: narrow, isBangla: true), width: 360));
      await tester.pumpAndSettle();
      expect(horizontalScroll(), findsNothing);
      expect(find.text('ছবি দিয়ে বোঝানো'), findsOneWidget);
    });

    testWidgets(
        'number line, bar chart and geometry draw without overflow at '
        '320px and 1.3× text', (tester) async {
      final diagrams = <HubDiagram>[
        HubDiagram.parseJson(
            '{"kind":"numberLine","title":"পূর্ণসংখ্যার সংখ্যা রেখা","min":-5,"max":5,"marks":[{"value":-3,"label":"−৩"},{"value":2,"label":"২"},{"value":5,"label":"৫"}],"note":"ডান দিকে বড়, বাম দিকে ছোট।"}')!,
        HubDiagram.parseJson(
            '{"kind":"barChart","title":"এক সপ্তাহের বিক্রি","unit":"টাকা","bars":[{"label":"শনি","value":120},{"label":"রবি","value":150},{"label":"সোম","value":90},{"label":"মঙ্গল","value":200},{"label":"বুধ","value":170}],"note":"সবচেয়ে বেশি বিক্রি মঙ্গলবার — ২০০ টাকা।"}')!,
        HubDiagram.parseJson(
            '{"kind":"geometry","title":"সমকোণী ত্রিভুজ","points":{"A":[0,0],"B":[3,0],"C":[0,4]},"segments":[["A","B","৩ সেমি"],["B","C","৫ সেমি"],["A","C","৪ সেমি"]],"rightAngles":[["A","B","C"]],"polygon":["A","B","C"],"note":"৩² + ৪² = ২৫ = ৫²"}')!,
        HubDiagram.parseJson(
            '{"kind":"cycle","title":"জলচক্র","steps":[{"label":"বাষ্পীভবন","sub":"সমুদ্রের জল বাষ্প"},{"label":"ঘনীভবন","sub":"মেঘ তৈরি"},{"label":"বৃষ্টিপাত","sub":"বৃষ্টি"},{"label":"পৃষ্ঠপ্রবাহ","sub":"নদী দিয়ে সমুদ্রে"}]}')!,
        _flow(),
        _tree(),
      ];
      await tester.pumpWidget(_host(
        Column(
          children: <Widget>[
            for (final d in diagrams)
              HubDiagramCard(diagram: d, isBangla: true),
          ],
        ),
        width: 320,
        textScale: 1.3,
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('hub-diagram-card')),
          findsNWidgets(6));
      // Painter-drawn: the value labels are not Text widgets, so only the
      // widget-drawn boxes are looked for by text.
      expect(find.text('পৃষ্ঠপ্রবাহ', findRichText: true), findsOneWidget);
      expect(find.text('ডান দিকে বড়, বাম দিকে ছোট।'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'share sheet: PNG goes to the sender with a caption naming '
        'the picture; copy puts the caption on the clipboard', (tester) async {
      String? sharedCaption;
      int? sharedBytes;
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform, (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String;
        }
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.pumpWidget(_host(Builder(
        builder: (ctx) => TextButton(
          onPressed: () => showHubDiagramShareSheet(
            ctx,
            diagram: _flow(),
            isBangla: true,
            sender: (png, caption) async {
              sharedCaption = caption;
              sharedBytes = png.length;
            },
            capture: (_) async => Uint8List.fromList(<int>[1, 2, 3]),
          ),
          child: const Text('open'),
        ),
      )));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('hub-diagram-share-canvas')),
          findsOneWidget);
      expect(find.byType(HubDiagramCard), findsOneWidget);

      await tester
          .tap(find.byKey(const ValueKey<String>('hub-diagram-share-copy')));
      await tester.pumpAndSettle();
      expect(copied, contains('সালোকসংশ্লেষণ'));
      expect(copied, contains('AI Teacher'));
      expect(find.byKey(const ValueKey<String>('hub-diagram-share-canvas')),
          findsNothing);

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey<String>('hub-diagram-share-send')));
      await tester.pumpAndSettle();
      expect(sharedBytes, 3);
      expect(sharedCaption, contains('সালোকসংশ্লেষণ'));
      expect(find.byKey(const ValueKey<String>('hub-diagram-share-canvas')),
          findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('free SVG drawings', () {
    const kSvg = '<svg viewBox="0 0 420 240"><circle cx="50" cy="50" r="20" '
        'fill="#FFB300"/><text x="80" y="55" font-size="12">সূর্য</text>'
        '<script>x</script></svg>';

    test(
        'a fenced svg block: titled from the fence line, sanitised, '
        'gone from the text', () {
      final r = HubDiagram.extract(
          'চাঁদ মাঝখানে থাকলে ছায়া পড়ে।\n\n```svg সূর্যগ্রহণ কেন হয়\n$kSvg\n```\n');
      expect(r.text, 'চাঁদ মাঝখানে থাকলে ছায়া পড়ে।');
      expect(r.diagram?.kind, HubDiagramKind.svg);
      expect(r.diagram?.title, 'সূর্যগ্রহণ কেন হয়');
      expect(r.diagram?.svg,
          contains('<circle cx="50" cy="50" r="20" fill="#FFB300"/>'));
      expect(r.diagram?.svg, isNot(contains('<script')));
      expect(r.diagram?.apiSummary(), contains('সূর্য'));
      // Stored and re-read as the cleaned markup, not the model's.
      final back = HubDiagram.fromJson(r.diagram!.toJson());
      expect(back?.svg, r.diagram!.svg);
    });

    test('a fence without a title uses the svg title, else the card default',
        () {
      final plain = HubDiagram.extract('উত্তর\n```svg\n$kSvg\n```');
      expect(plain.diagram?.title, '');
      final titled = HubDiagram.extract(
          'উত্তর\n```svg\n<svg><title>ট্যাংক</title><rect width="5" '
          'height="5"/></svg>\n```');
      expect(titled.diagram?.title, 'ট্যাংক');
    });

    test('half-arrived svg fence while streaming is hidden, text kept', () {
      final r = HubDiagram.extract(
          'উত্তর।\n```svg শিরোনাম\n<svg viewBox="0 0 420 240"><rect width="10" '
          'height="10"/>');
      expect(r.text, 'উত্তর।');
      expect(r.diagram, isNull);
    });

    test('a diagram JSON block beats an svg block; both leave the text', () {
      final r = HubDiagram.extract(
          'উত্তর\n```svg\n$kSvg\n```\n```diagram\n$kFlowJson\n```');
      expect(r.diagram?.kind, HubDiagramKind.flow);
      expect(r.text, 'উত্তর');
    });

    test('an svg block with nothing drawable in it is dropped', () {
      final r = HubDiagram.extract(
          'উত্তর\n```svg\n<svg><style>.a{}</style></svg>\n```');
      expect(r.diagram, isNull);
      expect(r.text, 'উত্তর');
    });

    test('{"kind":"svg"} in a diagram block works the same way', () {
      final d = HubDiagram.parseJson(
          '{"kind":"svg","title":"ট্যাংক","svg":${jsonEncode(kSvg)}}');
      expect(d?.kind, HubDiagramKind.svg);
      expect(d?.svg, isNot(contains('<script')));
      expect(
          HubDiagram.parseJson('{"kind":"svg","svg":"<svg></svg>"}'), isNull);
      expect(HubDiagram.parseJson('{"kind":"svg"}'), isNull);
    });

    testWidgets('the card draws it under its title with zoom and share',
        (tester) async {
      final cleaned = HubSvgSanitizer.clean(kSvg)!;
      await tester.pumpWidget(_host(HubDiagramCard(
        diagram: HubDiagram(
            kind: HubDiagramKind.svg, title: 'সূর্যগ্রহণ', svg: cleaned.svg),
        isBangla: true,
        onZoom: () => showHubDiagramSheet(
            tester.element(find.byType(HubDiagramCard)),
            diagram: HubDiagram(
                kind: HubDiagramKind.svg,
                title: 'সূর্যগ্রহণ',
                svg: cleaned.svg),
            isBangla: true),
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('সূর্যগ্রহণ'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hub-diagram-svg-ai')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('hub-diagram-zoom')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(InteractiveViewer), findsOneWidget);
      await tester
          .tap(find.byKey(const ValueKey<String>('hub-diagram-sheet-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  });

  group('node labels', () {
    test('"সূর্য (Sun)" written as one label becomes label + second line', () {
      final n = HubDiagramNode.fromJson(<String, dynamic>{
        'label': 'সূর্য (Sun)',
      });
      expect(n.label, 'সূর্য');
      expect(n.sub, 'Sun');
      final en = HubDiagramNode.fromJson(<String, dynamic>{
        'label': 'Water (পানি)',
      });
      expect(en.label, 'Water');
      expect(en.sub, 'পানি');
      // A given "sub" wins; no brackets, nothing changes; a long bracketed
      // remark is part of the label.
      final keep = HubDiagramNode.fromJson(<String, dynamic>{
        'label': 'সূর্য (Sun)',
        'sub': 'the star',
      });
      expect(keep.label, 'সূর্য (Sun)');
      expect(keep.sub, 'the star');
      final plain = HubDiagramNode.fromJson(<String, dynamic>{
        'label': 'কোষপ্রাচীর',
      });
      expect(plain.label, 'কোষপ্রাচীর');
      expect(plain.sub, '');
      final long = HubDiagramNode.fromJson(<String, dynamic>{
        'label':
            'সালোকসংশ্লেষ (যে প্রক্রিয়ায় সবুজ পাতা সূর্যালোকে খাবার তৈরি করে)',
      });
      expect(long.sub, '');
      expect(long.label, startsWith('সালোকসংশ্লেষ ('));
      expect(
          HubDiagram.parseJson(
                  '{"kind":"flow","inputs":[{"label":"সূর্য (Sun)"}],"steps":[{"label":"পৃথিবী (Earth)"}],"outputs":[{"label":"চাঁদ (Moon)"}]}')!
              .inputs
              .first
              .sub,
          'Sun');
    });
  });

  group('line graph, pie chart, Venn, function graph', () {
    test('lineGraph: points in order, labelled point, axis titles', () {
      final d = HubDiagram.parseJson(
          '{"kind":"lineGraph","title":"দূরত্ব-সময় লেখচিত্র","xLabel":"সময় (ঘণ্টা)",'
          '"yLabel":"দূরত্ব (কিমি)","points":[[0,0],[1,40],[2,80,"বিরতি"],[3,80],'
          '["x","y"],[1]],"xMax":4,"yMax":100}')!;
      expect(d.kind, HubDiagramKind.lineGraph);
      expect(d.series, hasLength(4));
      expect(d.series[2].label, 'বিরতি');
      expect(d.series[3].label, '');
      expect(d.xLabel, 'সময় (ঘণ্টা)');
      expect(d.xMax, 4);
      expect(d.toJson()['points'], [
        [0.0, 0.0],
        [1.0, 40.0],
        [2.0, 80.0, 'বিরতি'],
        [3.0, 80.0]
      ]);
      expect(HubDiagram.fromJson(d.toJson())!.series[2].label, 'বিরতি');
      expect(d.apiSummary(), contains('(2, 80)'));
      expect(d.apiSummary(), contains('x = সময় (ঘণ্টা)'));
      // Fewer than two usable points is not a graph.
      expect(HubDiagram.parseJson('{"kind":"line_graph","points":[[1,2]]}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"lineGraph","points":[["a","b"]]}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"lineGraph"}'), isNull);
    });

    test('pieChart: 2-6 positive slices, percent in the summary', () {
      final d = HubDiagram.parseJson(
          '{"kind":"pieChart","title":"খরচের চিত্র","slices":[{"label":"খাবার",'
          '"value":45},{"label":"বাসা","value":30},{"name":"অন্যান্য","percent":25},'
          '{"label":"শূন্য","value":0},{"label":"নেগেটিভ","value":-2}]}')!;
      expect(d.kind, HubDiagramKind.pieChart);
      expect(d.slices.map((s) => s.label), ['খাবার', 'বাসা', 'অন্যান্য']);
      expect(d.apiSummary(), contains('খাবার 45%'));
      expect(d.apiSummary(), contains('অন্যান্য 25%'));
      expect(HubDiagram.fromJson(d.toJson())!.slices, hasLength(3));
      expect(
          HubDiagram.parseJson(
              '{"kind":"pie","slices":[{"label":"a","value":1}]}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"pieChart"}'), isNull);
    });

    test('venn: two titled sets, items alone and shared', () {
      final d = HubDiagram.parseJson(
          '{"kind":"venn","title":"উদ্ভিদ ও প্রাণী","left":{"title":"উদ্ভিদ",'
          '"items":["সালোকসংশ্লেষ","কোষপ্রাচীর","অতিরিক্ত","এক","দুই","তিন"]},'
          '"right":{"title":"প্রাণী","items":["চলাচল","গ্রাহক অঙ্গ"]},'
          '"both":["কোষ","শ্বাস","বৃদ্ধি","চতুর্থ"]}')!;
      expect(d.kind, HubDiagramKind.venn);
      expect(d.left!.title, 'উদ্ভিদ');
      expect(d.left!.items, hasLength(4));
      expect(d.right!.items, ['চলাচল', 'গ্রাহক অঙ্গ']);
      expect(d.both, hasLength(3));
      expect(
          HubDiagram.fromJson(d.toJson())!.left!.items.first, 'সালোকসংশ্লেষ');
      expect(d.apiSummary(), contains('উদ্ভিদ {সালোকসংশ্লেষ, কোষপ্রাচীর'));
      expect(d.apiSummary(), contains('both {কোষ, শ্বাস, বৃদ্ধি}'));
      expect(
          HubDiagram.parseJson(
              '{"kind":"venn","left":{"title":"a","items":[]},"right":{"items":[]}}'),
          isNull);
      expect(HubDiagram.parseJson('{"kind":"vennDiagram"}'), isNull);
    });

    test('graph: lines and parabolas, ranges bounded', () {
      final d = HubDiagram.parseJson(
          '{"kind":"graph","title":"লেখচিত্র","curves":[{"type":"line","m":2,'
          '"c":1,"label":"y = 2x + 1"},{"type":"parabola","a":1,"b":0,'
          '"c":-4,"label":"y = x^2 - 4"},{"type":"parabola","a":0}]}')!;
      expect(d.kind, HubDiagramKind.graph);
      expect(d.curves, hasLength(2));
      expect(d.curves[0].y(3), 7);
      expect(d.curves[1].y(2), 0);
      expect(d.xMin, -5);
      expect(d.xMax, 5);
      expect(d.apiSummary(), contains('y = 2x + 1'));
      expect(d.apiSummary(), contains('y = 1x^2 + 0x - 4'));
      final back = HubDiagram.fromJson(d.toJson())!;
      expect(back.curves[1].type, HubDiagramCurveType.parabola);
      expect(back.curves[1].label, 'y = x^2 - 4');
      // A curve with no m still draws (slope 1); nonsense ranges fall back.
      final plain = HubDiagram.parseJson(
          '{"kind":"graph","xMin":0,"xMax":100,"curves":[{"m":1}]}')!;
      expect(plain.curves.single.m, 1);
      expect(plain.xMax, 5);
      expect(HubDiagram.parseJson('{"kind":"graph","curves":[]}'), isNull);
      expect(HubDiagram.parseJson('{"kind":"parabola"}'), isNull);
    });

    testWidgets('the card draws each kind without overflow at 320 px, 1.3x',
        (tester) async {
      final diagrams = <HubDiagram>[
        HubDiagram.parseJson(
            '{"kind":"lineGraph","title":"দূরত্ব-সময় লেখচিত্র","xLabel":"সময় (ঘণ্টা)",'
            '"yLabel":"দূরত্ব (কিমি)","points":[[0,0],[1,40],[2,80,"বিরতি"],[3,80],[4,120]]}')!,
        HubDiagram.parseJson(
            '{"kind":"pieChart","title":"মাসিক খরচ","slices":[{"label":"খাবার","value":45},'
            '{"label":"বাসা ভাড়া","value":30},{"label":"পড়াশোনা","value":15},{"label":"অন্যান্য","value":10}]}')!,
        HubDiagram.parseJson(
            '{"kind":"venn","title":"উদ্ভিদ ও প্রাণী","left":{"title":"উদ্ভিদ",'
            '"items":["সালোকসংশ্লেষ","কোষপ্রাচীর"]},"right":{"title":"প্রাণী",'
            '"items":["চলাচল"]},"both":["কোষ","শ্বাস","বৃদ্ধি"]}')!,
        HubDiagram.parseJson(
            '{"kind":"graph","title":"লেখচিত্র","curves":[{"type":"line","m":2,"c":1,'
            '"label":"y = 2x + 1"},{"type":"parabola","a":1,"b":0,"c":-4,'
            '"label":"y = x^2 - 4"}]}')!,
      ];
      await tester.pumpWidget(_host(
        Column(
          children: <Widget>[
            for (final d in diagrams)
              HubDiagramCard(diagram: d, isBangla: true, showActions: false),
          ],
        ),
        width: 320,
        textScale: 1.3,
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(HubDiagramCard), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });
  });

  group('ChatStudioScreen', () {
    testWidgets(
        'a streamed reply with a picture block shows the picture, '
        'hides the JSON, and tells the model about it next turn',
        (WidgetTester tester) async {
      final ai = _DiagramTeacher(
          'সালোকসংশ্লেষণ হলো সবুজ পাতায় খাদ্য তৈরির প্রক্রিয়া।\n\n```diagram\n$kFlowJson\n```\n\nমনে রাখো: সূর্যালোক লাগবে।');
      final services = await _services(ai);
      await tester.pumpWidget(_app(services));
      await tester.pumpAndSettle();

      await _send(tester, 'সালোকসংশ্লেষণ কী?');
      expect(ai.streamCalls, 1);
      expect(find.byKey(const ValueKey<String>('hub-diagram-card')),
          findsOneWidget);
      expect(find.text('সালোকসংশ্লেষণ'), findsWidgets);
      expect(find.textContaining('"kind"'), findsNothing);
      expect(find.textContaining('```'), findsNothing);
      expect(find.text('মনে রাখো: সূর্যালোক লাগবে।'), findsOneWidget);
      expect(find.text('জল', findRichText: true), findsOneWidget);
      expect(find.text('📊 ছবি দাও'), findsOneWidget);

      // Next turn: the model is told a picture was shown, not handed the JSON.
      await _send(tester, 'আরও সহজ করো');
      expect(ai.streamCalls, 2);
      final history = ai.lastStreamMessages!
          .where((m) => m.role == 'assistant')
          .map((m) => m.content ?? '')
          .join('\n');
      expect(history, contains('[A picture was shown to the student:'));
      expect(history, contains('flow diagram "সালোকসংশ্লেষণ"'));
      expect(history, isNot(contains('"kind"')));
      // The system prompt carries the picture protocol.
      final system = ai.lastStreamMessages!
          .where((m) => m.role == 'system')
          .map((m) => m.content ?? '')
          .join('\n');
      expect(system, contains('PICTURES'));
      expect(system, contains('never has to ask'));

      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'no picture from the model, but the question names a '
        'ready-made one → that picture is shown', (WidgetTester tester) async {
      final ai =
          _DiagramTeacher('উদ্ভিদ কোষের গঠন বুঝতে হলে প্রথমে কোষপ্রাচীর দেখো।');
      final services = await _services(ai);
      await tester.pumpWidget(_app(services));
      await tester.pumpAndSettle();

      await _send(tester, 'উদ্ভিদ কোষের গঠন বোঝাও');
      expect(find.byKey(const ValueKey<String>('hub-diagram-card')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hub-diagram-svg-plant_cell')),
          findsOneWidget);
      expect(find.text('উদ্ভিদ কোষের গঠন'), findsOneWidget);
      expect(find.textContaining('[A picture was shown'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'the student asks for the picture of a ready-made topic and Madam '
        'sends boxes instead -> the ready-made drawing',
        (WidgetTester tester) async {
      const tree = 'সূর্যগ্রহণের চিত্র নিচে দিলাম।\n\n'
          '```diagram\n{"kind":"tree","title":"সূর্যগ্রহণ","root":{"label":"সূর্য (Sun) চাঁদ (Moon)",'
          '"children":[{"label":"ছায়া","sub":"shadow"}]}}\n```';
      final ai = _DiagramTeacher(tree);
      final services = await _services(ai);
      await tester.pumpWidget(_app(services));
      await tester.pumpAndSettle();

      await _send(tester, 'সূর্যগ্রহণের ছবি দাও');
      expect(find.byKey(const ValueKey<String>('hub-diagram-svg-eclipse')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hub-diagram-card')),
          findsOneWidget);
      expect(find.byKey(const ValueKey<String>('hub-diagram-svg-ai')),
          findsNothing);
      // Next turn the model is told which picture was shown.
      await _send(tester, 'আরও বোঝাও');
      final history = ai.lastStreamMessages!
          .where((m) => m.role == 'assistant')
          .map((m) => m.content ?? '')
          .join('\n');
      expect(history, contains('eclipse'));
      expect(history, isNot(contains('"kind"')));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'an ordinary question keeps the flow Madam drew even though a '
        'ready-made drawing exists', (WidgetTester tester) async {
      const flow = 'প্রক্রিয়াটি দুই ধাপে।\n\n'
          '```diagram\n{"kind":"flow","title":"সালোকসংশ্লেষণ","inputs":[{"label":"সূর্যালোক"}],'
          '"steps":[{"label":"জল","sub":"water"}],"outputs":[{"label":"গ্লুকোজ"}]}\n```';
      final ai = _DiagramTeacher(flow);
      final services = await _services(ai);
      await tester.pumpWidget(_app(services));
      await tester.pumpAndSettle();

      await _send(tester, 'সালোকসংশ্লেষণ কী?');
      expect(
          find.byKey(
              const ValueKey<String>('hub-diagram-svg-photosynthesis_leaf')),
          findsNothing);
      expect(find.text('গ্লুকোজ', findRichText: true), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an ordinary answer gets no picture and no placeholder',
        (WidgetTester tester) async {
      final ai = _DiagramTeacher('দ্বিতীয় বিশ্বযুদ্ধ ১৯৩৯ সালে শুরু হয়েছিল।');
      final services = await _services(ai);
      await tester.pumpWidget(_app(services));
      await tester.pumpAndSettle();
      await _send(tester, 'দ্বিতীয় বিশ্বযুদ্ধ কবে শুরু হয়?');
      expect(
          find.byKey(const ValueKey<String>('hub-diagram-card')), findsNothing);
      expect(find.text('দ্বিতীয় বিশ্বযুদ্ধ ১৯৩৯ সালে শুরু হয়েছিল।'),
          findsOneWidget);
    });
  });
}
