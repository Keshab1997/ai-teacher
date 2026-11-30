import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:ai_teacher/models/ai_language.dart';
import 'package:ai_teacher/models/page_understanding.dart';
import 'package:ai_teacher/screens/explain_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';

import 'ai_hub_backend_test.dart' show clientFor, hubSuccess;
import 'page_study_test.dart' show LocalImagePicker, PageTeacher, studyServices;

class ContextSpyTeacher extends PageTeacher {
  final List<String> prompts = <String>[];
  final List<bool> chatHadImage = <bool>[];

  @override
  Future<PageUnderstanding> inspectPage({
    Uint8List? imageBytes,
    String? pageText,
    required String language,
    String? studentContext,
    String? studySessionId,
  }) async {
    inspections++;
    if (imageBytes != null) {
      images.add(imageBytes);
    }
    return const PageUnderstanding(
      subject: 'Mathematics',
      topic: 'Quadratic Equations',
      confidence: 0.96,
      readable: true,
      extractedText:
          'Q1. x^2 - 5x + 6 = 0\nQ2. 2x^2 + 3x - 2 = 0\nQ3. Find roots of x^2 - 9 = 0',
    );
  }

  @override
  Future<String> chatAboutPage({
    required String prompt,
    required List<AiChatMessage> history,
    required String subject,
    required String language,
    String? studentContext,
    String? studySessionId,
    String? pageText,
    Uint8List? imageBytes,
  }) async {
    prompts.add(prompt);
    subjects.add(subject);
    texts.add(pageText);
    chatHadImage.add(imageBytes != null);
    return 'উত্তর: x = 3 বা x = -3 ($prompt)';
  }
}

int _crc32(List<int> data) {
  var crc = 0xFFFFFFFF;
  for (final byte in data) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc = crc >>> 1;
      }
    }
  }
  return crc ^ 0xFFFFFFFF;
}

List<int> _pngChunk(String type, List<int> data) {
  final body = <int>[...type.codeUnits, ...data];
  final header = ByteData(4)..setUint32(0, data.length);
  final crc = ByteData(4)..setUint32(0, _crc32(body));
  return <int>[
    ...header.buffer.asUint8List(),
    ...body,
    ...crc.buffer.asUint8List(),
  ];
}

Uint8List _makeLargePng(int width, int height) {
  final rawScanlines = BytesBuilder();
  for (var y = 0; y < height; y++) {
    rawScanlines.addByte(0);
    for (var x = 0; x < width; x++) {
      final r = (x * 17 + y * 3) & 0xFF;
      final g = (x * 5 + y * 29) & 0xFF;
      final b = ((x ^ y) * 13) & 0xFF;
      rawScanlines.addByte(r);
      rawScanlines.addByte(g);
      rawScanlines.addByte(b);
    }
  }
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 2)
    ..setUint8(10, 0)
    ..setUint8(11, 0)
    ..setUint8(12, 0);
  final out = BytesBuilder()
    ..add(const <int>[137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_pngChunk('IHDR', ihdr.buffer.asUint8List()))
    ..add(
      _pngChunk(
        'IDAT',
        ZLibCodec(level: 0).encode(rawScanlines.toBytes()),
      ),
    )
    ..add(_pngChunk('IEND', const <int>[]));
  return out.toBytes();
}

void main() {
  test('PageUnderstanding parses extracted_text cleanly', () {
    final parsed = PageUnderstanding.parse(
      jsonEncode(<String, Object?>{
        'subject': 'Physical Science',
        'topic': "Ohm's Law",
        'confidence': 0.93,
        'readable': true,
        'extracted_text': 'V = IR, where R is resistance.',
      }),
    );
    expect(parsed.subject, 'Physical Science');
    expect(parsed.topic, "Ohm's Law");
    expect(parsed.extractedText, 'V = IR, where R is resistance.');
    expect(parsed.needsChoice, isFalse);
  });

  test(
    'AiTeacherService extracts image text once on vision, then routes chat to fast ai_teacher_text without re-uploading image',
    () async {
      final requests = <Map<String, dynamic>>[];
      var callIndex = 0;
      final service = AiTeacherService(
        backend: HubTeacherBackend(
          client: clientFor((http.Request req) async {
            requests.add(jsonDecode(req.body) as Map<String, dynamic>);
            callIndex++;
            if (callIndex == 1) {
              return hubSuccess(
                text: jsonEncode(<String, Object?>{
                  'subject': 'Mathematics',
                  'topic': 'Trigonometry',
                  'confidence': 0.95,
                  'readable': true,
                  'extracted_text': 'Q3. Prove sin^2(theta) + cos^2(theta) = 1',
                }),
              );
            }
            return hubSuccess(text: 'Here is step-by-step proof for Q3.');
          }),
        ),
      );

      final imageBytes = Uint8List.fromList(<int>[137, 80, 78, 71, 1, 2, 3]);
      final understanding = await service.inspectPage(
        imageBytes: imageBytes,
        language: 'bn',
        studySessionId: 'session-123',
      );

      expect(understanding.extractedText, contains('sin^2(theta)'));
      expect(requests.first['feature'], 'ai_teacher_page');

      // Student's 1st question passes extractedText AND imageBytes, yet
      // AiTeacherService skips image upload and routes to fast ai_teacher_text!
      final firstReply = await service.chatAboutPage(
        prompt: '৩ নম্বরটা বুঝিয়ে দাও',
        history: const <AiChatMessage>[],
        subject: understanding.subject,
        language: 'bn',
        studySessionId: 'session-123',
        pageText: understanding.extractedText,
        imageBytes: imageBytes,
      );
      expect(firstReply, contains('Q3'));
      expect(requests[1]['feature'], 'ai_teacher_text');
      final secondMessages = requests[1]['messages'] as List<dynamic>;
      expect(jsonEncode(secondMessages), isNot(contains('image_url')));
      expect(
        jsonEncode(secondMessages),
        contains('Q3. Prove sin^2(theta) + cos^2(theta) = 1'),
      );

      // Student's 2nd follow-up includes user history.
      await service.chatAboutPage(
        prompt: 'আরও সহজ করে বলো',
        history: <AiChatMessage>[
          AiChatMessage(
            id: 'u1',
            role: AiMessageRole.user,
            text: '৩ নম্বরটা বুঝিয়ে দাও',
            createdAt: DateTime(2026),
          ),
          AiChatMessage(
            id: 'a1',
            role: AiMessageRole.assistant,
            text: firstReply,
            createdAt: DateTime(2026),
          ),
        ],
        subject: understanding.subject,
        language: 'bn',
        studySessionId: 'session-123',
        pageText: understanding.extractedText,
      );
      expect(requests[2]['feature'], 'ai_teacher_text');
    },
  );

  testWidgets(
    'Ask-First ExplainScreen spends 0 chat calls upfront, reuses extracted text without image upload, and includes 1st turn in scan quota',
    (WidgetTester tester) async {
      final ai = ContextSpyTeacher();
      final services = await studyServices(ai);
      await services.preferences.setAiLanguage('bn');

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            home: ExplainScreen(
              subject: '',
              imageBytes: LocalImagePicker().bytes,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Context extracted via inspectPage ONLY — zero full-page explanation call!
      expect(ai.inspections, 1);
      expect(ai.prompts, isEmpty);
      expect(services.entitlement.doubtsUsedToday, 0);
      expect(
        find.byKey(const ValueKey('madam-context-ready-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('quick-explain-page')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('quick-summarise-page')),
        findsOneWidget,
      );

      // 2. Student asks specifically about Question 3 -> included in scan (0 doubts spent)
      //    and reuses extractedText without re-sending imageBytes!
      await tester.enterText(
        find.byType(TextField),
        '৩ নম্বর অঙ্কটা বুঝিয়ে দাও',
      );
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();

      expect(ai.prompts, <String>['৩ নম্বর অঙ্কটা বুঝিয়ে দাও']);
      expect(services.entitlement.doubtsUsedToday, 0);
      expect(ai.chatHadImage.single, isFalse);
      expect(ai.texts.single, contains('Q3. Find roots of x^2 - 9 = 0'));

      // 3. Student's 2nd follow-up consumes 1 doubt credit and stays text-only!
      await tester.enterText(
        find.byType(TextField),
        'এটার সূত্রটা আরেকবার বলো',
      );
      await tester.tap(find.byIcon(Icons.arrow_upward_rounded));
      await tester.pumpAndSettle();

      expect(ai.prompts, hasLength(2));
      expect(services.entitlement.doubtsUsedToday, 1);
      expect(ai.chatHadImage, <bool>[false, false]);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'All 13 supported AI languages provide a localized contextReadyGreeting',
    () {
      for (final lang in AiLanguages.supported) {
        final greeting = AiLanguages.contextReadyGreeting(
          languageCode: lang.code,
          subject: 'Science',
          topic: 'Photosynthesis',
        );
        expect(
          greeting.trim(),
          isNotEmpty,
          reason: 'Empty greeting for ${lang.code}',
        );
        expect(greeting, contains('Photosynthesis'));
      }
    },
  );

  test(
    'PdfImportService.compressPageImageForAi shrinks large PNG into fast AI JPEG',
    () {
      final largePng = _makeLargePng(320, 420);
      expect(largePng.lengthInBytes, greaterThan(64 * 1024));

      final compressed = PdfImportService.compressPageImageForAi(largePng);
      expect(compressed.lengthInBytes, lessThan(largePng.lengthInBytes));
    },
  );
}
