import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import 'package:ai_key_hub_client/ai_key_hub_client.dart';
import 'package:ai_teacher/models/ai_language.dart';
import 'package:ai_teacher/chat_studio/hub_chat_models.dart';
import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/services/ai_teacher_service.dart';
import 'package:ai_teacher/services/pdf_import_service.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:smart_ai_chat_kit/smart_ai_chat_kit.dart';

import 'ai_hub_backend_test.dart' show clientFor, hubSuccess;
import 'page_study_test.dart' show LocalImagePicker, PageTeacher, studyServices;
import 'support/studio_request.dart';

class ContextSpyTeacher extends PageTeacher {
  final List<String> prompts = <String>[];
  final List<bool> chatHadImage = <bool>[];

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
    return 'উত্তর: V = IR সূত্র থেকে পাই R = V / I ($prompt)';
  }

  /// The chat studio's path: the page rides along inside the request.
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
    final req = describeStudioRequest(messages);
    prompts.add(req.prompt);
    subjects.add(req.subject ?? '');
    texts.add(req.pageText);
    chatHadImage.add(hasVisionImage);
    return studioFakeStream(
        'উত্তর: V = IR সূত্র থেকে পাই R = V / I (${req.prompt})');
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
  test(
    'AiTeacherService routes text-backed pages to fast ai_teacher_text without uploading imageBytes',
    () async {
      final requests = <Map<String, dynamic>>[];
      final service = AiTeacherService(
        backend: HubTeacherBackend(
          client: clientFor((http.Request req) async {
            requests.add(jsonDecode(req.body) as Map<String, dynamic>);
            return hubSuccess(
              text: 'Here is the step-by-step explanation of Ohm’s Law.',
            );
          }),
        ),
      );

      final imageBytes = Uint8List.fromList(<int>[137, 80, 78, 71, 1, 2, 3]);
      final firstReply = await service.chatAboutPage(
        prompt: 'ওহমের সূত্র বুঝিয়ে দাও',
        history: const <AiChatMessage>[],
        subject: 'Physical Science',
        language: 'bn',
        studySessionId: 'session-123',
        pageText: 'Q1. State Ohm’s Law: V = IR',
        imageBytes: imageBytes,
      );
      expect(firstReply, contains('Ohm'));
      expect(requests[0]['feature'], 'ai_teacher_text');
      final firstMessages = requests[0]['messages'] as List<dynamic>;
      expect(jsonEncode(firstMessages), isNot(contains('image_url')));
      expect(jsonEncode(firstMessages), contains('V = IR'));

      await service.chatAboutPage(
        prompt: 'আরও সহজ করে বলো',
        history: <AiChatMessage>[
          AiChatMessage(
            id: 'u1',
            role: AiMessageRole.user,
            text: 'ওহমের সূত্র বুঝিয়ে দাও',
            createdAt: DateTime(2026),
          ),
          AiChatMessage(
            id: 'a1',
            role: AiMessageRole.assistant,
            text: firstReply,
            createdAt: DateTime(2026),
          ),
        ],
        subject: 'Physical Science',
        language: 'bn',
        studySessionId: 'session-123',
        pageText: 'Q1. State Ohm’s Law: V = IR',
      );
      expect(requests[1]['feature'], 'ai_teacher_text');
    },
  );

  testWidgets(
    'Ask-first page chat spends 0 AI calls upfront, skips image upload when pageText exists, and includes 1st turn in scan quota',
    (WidgetTester tester) async {
      final ai = ContextSpyTeacher();
      final services = await studyServices(ai);
      await services.preferences.setAiLanguage('bn');

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            home: ChatStudioScreen(
              initialSubject: 'Physical Science',
              sourcePage: HubSourcePage(
                pageText:
                    'Q1. State Ohm’s Law.\nQ2. Define electrical resistance.',
                imageBytes: LocalImagePicker().bytes,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Zero upfront AI calls!
      expect(ai.inspections, 0);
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

      // 1st question is included in scan quota (0 doubts spent) and uses text-only path!
      await tester.enterText(
        find.byKey(const ValueKey<String>('studio-composer-input')),
        '১ নম্বর প্রশ্নটা বুঝিয়ে দাও',
      );
      await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
      await tester.pumpAndSettle();

      expect(ai.prompts, <String>['১ নম্বর প্রশ্নটা বুঝিয়ে দাও']);
      expect(services.entitlement.doubtsUsedToday, 0);
      expect(ai.chatHadImage.single, isFalse);
      expect(ai.texts.single, contains('Define electrical resistance.'));

      // 2nd follow-up consumes 1 doubt credit and stays text-only!
      await tester.enterText(
        find.byKey(const ValueKey<String>('studio-composer-input')),
        'এটার সূত্রটা আরেকবার বলো',
      );
      await tester.tap(find.byKey(const ValueKey<String>('studio-send-btn')));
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
