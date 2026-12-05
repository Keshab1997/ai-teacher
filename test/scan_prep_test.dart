import 'dart:io' show zlib;
import 'dart:typed_data';

import 'package:ai_teacher/screens/chat_studio_screen.dart';
import 'package:ai_teacher/screens/scan_screen.dart';
import 'package:ai_teacher/services/teacher_services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_image_prep_kit/smart_image_prep_kit.dart';
import 'package:smart_permission_kit/smart_permission_kit.dart';

import 'page_study_test.dart' show PageTeacher, studyServices;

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
  final typeBytes = type.codeUnits;
  final body = <int>[...typeBytes, ...data];
  final header = ByteData(4)..setUint32(0, data.length);
  final crc = ByteData(4)..setUint32(0, _crc32(body));
  return <int>[
    ...header.buffer.asUint8List(),
    ...body,
    ...crc.buffer.asUint8List(),
  ];
}

/// Generates a real colorful RGB PNG so AI Fast vs Document B&W differ clearly.
Uint8List _makeTestPng(int width, int height) {
  final rawScanlines = BytesBuilder();
  for (var y = 0; y < height; y++) {
    rawScanlines.addByte(0); // filter type: None
    for (var x = 0; x < width; x++) {
      final isInk = (x % 7 < 2) && (y % 6 < 3);
      final r = isInk ? 20 : ((x * 6) % 256);
      final g = isInk ? 24 : ((y * 6) % 256);
      final b = isInk ? 40 : (((x + y) * 4) % 256);
      rawScanlines.addByte(r);
      rawScanlines.addByte(g);
      rawScanlines.addByte(b);
    }
  }

  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 2) // color type: RGB
    ..setUint8(10, 0) // compression
    ..setUint8(11, 0) // filter
    ..setUint8(12, 0); // interlace

  final out = BytesBuilder()
    ..add(const <int>[137, 80, 78, 71, 13, 10, 26, 10])
    ..add(_pngChunk('IHDR', ihdr.buffer.asUint8List()))
    ..add(_pngChunk('IDAT', zlib.encode(rawScanlines.toBytes())))
    ..add(_pngChunk('IEND', const <int>[]));
  return out.toBytes();
}

class _FakeScanPicker extends ImagePicker {
  _FakeScanPicker({this.bytes, this.error});

  final Uint8List? bytes;
  final Object? error;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    if (error != null) {
      throw error!;
    }
    if (bytes == null) return null;
    return XFile.fromData(bytes!, name: 'textbook.png', mimeType: 'image/png');
  }
}

void main() {
  test('SmartImagePreprocessor produces distinct JPEG output for B&W mode', () {
    final rawPng = _makeTestPng(40, 40);
    final fast = SmartImagePreprocessor.prepareBytes(
      rawPng,
      preset: ImagePrepPreset.forMode(ImagePrepMode.aiFast),
    );
    final bw = SmartImagePreprocessor.prepareBytes(
      rawPng,
      preset: ImagePrepPreset.forMode(ImagePrepMode.documentBw),
    );

    expect(fast.width, 40);
    expect(fast.height, 40);
    expect(bw.width, 40);
    expect(bw.height, 40);
    expect(listEquals(fast.bytes, rawPng), isFalse);
    expect(listEquals(fast.bytes, bw.bytes), isFalse);
  });

  testWidgets(
    'ScanScreen preprocesses real PNG, switches to B&W, and forwards processed bytes on Explain',
    (WidgetTester tester) async {
      final rawPng = _makeTestPng(40, 40);
      final expectedFast = SmartImagePreprocessor.prepareBytes(
        rawPng,
        preset: ImagePrepPreset.forMode(ImagePrepMode.aiFast),
      );
      final expectedBw = SmartImagePreprocessor.prepareBytes(
        rawPng,
        preset: ImagePrepPreset.forMode(ImagePrepMode.documentBw),
      );

      final ai = PageTeacher();
      final services = await studyServices(ai);
      final picker = _FakeScanPicker(bytes: rawPng);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: ScanScreen(picker: picker)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ImagePrepModeSelector), findsNothing);
      expect(find.byType(ImagePrepStatsBadge), findsNothing);

      final galleryBtn = find.text(services.strings.gallery);
      await tester.scrollUntilVisible(
        galleryBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(galleryBtn);
      await tester.tap(galleryBtn);
      await tester.pumpAndSettle();

      expect(find.byType(ImagePrepModeSelector), findsOneWidget);
      expect(find.byType(ImagePrepStatsBadge), findsOneWidget);
      final initialBadge = tester.widget<ImagePrepStatsBadge>(
        find.byType(ImagePrepStatsBadge),
      );
      expect(listEquals(initialBadge.result.bytes, expectedFast.bytes), isTrue);
      expect(ai.inspections, 0);
      expect(services.entitlement.scansUsedToday, 0);

      final bwLabel = find.text(const ImagePrepStrings().modeDocumentBwLabel);
      await tester.ensureVisible(bwLabel);
      await tester.tap(bwLabel);
      await tester.pumpAndSettle();

      final bwBadge = tester.widget<ImagePrepStatsBadge>(
        find.byType(ImagePrepStatsBadge),
      );
      expect(listEquals(bwBadge.result.bytes, expectedBw.bytes), isTrue);
      expect(listEquals(bwBadge.result.bytes, expectedFast.bytes), isFalse);
      expect(ai.inspections, 0);
      expect(services.entitlement.scansUsedToday, 0);

      final explainBtn = find.byKey(const ValueKey<String>('scan-study-photo'));
      await tester.tap(explainBtn);
      await tester.pumpAndSettle();

      expect(find.byType(ChatStudioScreen), findsOneWidget);
      expect(ai.inspections, 0);
      expect(services.entitlement.scansUsedToday, 1);
      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pumpAndSettle();
      expect(listEquals(ai.images.single, expectedBw.bytes), isTrue);
    },
  );

  testWidgets(
    'ScanScreen falls back cleanly on synthetic non-image bytes without crashing',
    (WidgetTester tester) async {
      final synthetic = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
      final ai = PageTeacher();
      final services = await studyServices(ai);
      final picker = _FakeScanPicker(bytes: synthetic);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: ScanScreen(picker: picker)),
        ),
      );
      await tester.pumpAndSettle();

      final galleryBtn = find.text(services.strings.gallery);
      await tester.scrollUntilVisible(
        galleryBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(galleryBtn);
      await tester.tap(galleryBtn);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(ImagePrepModeSelector), findsOneWidget);
      expect(find.byType(ImagePrepStatsBadge), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('scan-preview-fallback')),
        findsOneWidget,
      );

      final hqLabel = find.text(const ImagePrepStrings().modeHighQualityLabel);
      await tester.ensureVisible(hqLabel);
      await tester.tap(hqLabel);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(ai.inspections, 0);

      await tester.tap(find.byKey(const ValueKey<String>('scan-study-photo')));
      await tester.pumpAndSettle();
      expect(find.byType(ChatStudioScreen), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick-explain-page')));
      await tester.pumpAndSettle();
      expect(listEquals(ai.images.single, synthetic), isTrue);
    },
  );

  testWidgets(
    'denied PlatformException opens PermissionSettingsRecoverySheet in English and Bangla',
    (WidgetTester tester) async {
      final services = await studyServices(PageTeacher());
      final deniedCameraPicker = _FakeScanPicker(
        error: PlatformException(code: 'camera_access_denied'),
      );

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: ScanScreen(picker: deniedCameraPicker)),
        ),
      );
      await tester.pumpAndSettle();

      final cameraBtn = find.text(services.strings.camera);
      await tester.scrollUntilVisible(
        cameraBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(cameraBtn);
      await tester.tap(cameraBtn);
      await tester.pumpAndSettle();

      expect(find.byType(PermissionSettingsRecoverySheet), findsOneWidget);
      expect(find.text('Camera permission is turned off'), findsOneWidget);
      expect(find.text('Open App Settings'), findsOneWidget);

      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.byType(PermissionSettingsRecoverySheet), findsNothing);
      expect(
        find.textContaining('Camera permission is turned off'),
        findsOneWidget,
      );

      // Now verify gallery denied / restricted recovery in Bangla.
      await services.preferences.setBangla(true);
      final deniedPhotoPicker = _FakeScanPicker(
        error: PlatformException(code: 'photo_access_restricted'),
      );
      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(home: ScanScreen(picker: deniedPhotoPicker)),
        ),
      );
      await tester.pumpAndSettle();

      final galleryBtn = find.text(services.strings.gallery);
      await tester.scrollUntilVisible(
        galleryBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(galleryBtn);
      await tester.tap(galleryBtn);
      await tester.pumpAndSettle();

      const bnPerm = PermissionStrings.bn();
      expect(find.byType(PermissionSettingsRecoverySheet), findsOneWidget);
      expect(
        find.text('ছবি ও গ্যালারি${bnPerm.recoveryHeadingSuffix}'),
        findsOneWidget,
      );
      expect(find.text(bnPerm.openSettingsLabel), findsOneWidget);
    },
  );

  testWidgets(
    'ScanScreen with prep selector and stats fits 360x740 at 1.3x text scale without overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final rawPng = _makeTestPng(40, 40);
      final services = await studyServices(PageTeacher());
      await services.preferences.setBangla(true);
      final picker = _FakeScanPicker(bytes: rawPng);

      await tester.pumpWidget(
        TeacherScope(
          services: services,
          child: MaterialApp(
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: ScanScreen(picker: picker),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final galleryBtn = find.text(services.strings.gallery);
      await tester.scrollUntilVisible(
        galleryBtn,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(galleryBtn);
      await tester.tap(galleryBtn);
      await tester.pumpAndSettle();

      expect(find.byType(ImagePrepModeSelector), findsOneWidget);
      expect(find.byType(ImagePrepStatsBadge), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
