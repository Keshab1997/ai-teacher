import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_image_prep_kit/smart_image_prep_kit.dart';
import 'package:smart_permission_kit/smart_permission_kit.dart';

import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/premium_gate.dart';
import '../widgets/clay_icon.dart';
import 'explain_screen.dart';

/// Local camera/gallery preview. Only the explicit study action starts AI.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, this.subject = '', this.picker});

  final String subject;
  final ImagePicker? picker;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  Uint8List? _bytes;
  ImagePrepMode _prepMode = ImagePrepMode.aiFast;
  PreparedImageResult? _prepared;
  bool _busy = false;
  bool _sending = false;
  String? _error;

  PreparedImageResult? _prepare(Uint8List rawBytes, ImagePrepMode mode) {
    try {
      final result = SmartImagePreprocessor.prepareBytes(
        rawBytes,
        preset: ImagePrepPreset.forMode(mode),
      );
      // Avoid inflating tiny 1x1 placeholder images used in tests.
      if (result.width <= 1 && result.height <= 1) {
        return null;
      }
      return result;
    } catch (_) {
      return null;
    }
  }

  void _selectPrepMode(ImagePrepMode mode) {
    if (mode == _prepMode || _busy || _sending) return;
    final rawBytes = _bytes;
    final prepared = rawBytes == null ? null : _prepare(rawBytes, mode);
    setState(() {
      _prepMode = mode;
      _prepared = prepared;
    });
  }

  Future<void> _pick(ImageSource source) async {
    if (_busy || _sending) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await _picker.pickImage(
        source: source,
        imageQuality: 90,
        maxWidth: 1800,
      );
      if (file == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final bytes = await file.readAsBytes();
      final prepared = _prepare(bytes, _prepMode);
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _prepared = prepared;
        _busy = false;
      });
    } on PlatformException catch (error) {
      if (!mounted) return;
      final bn = TeacherScope.of(context).isBangla;
      final code = error.code.toLowerCase();
      final isPermissionBlocked =
          code.contains('denied') || code.contains('restricted');
      setState(() {
        _busy = false;
        _error = isPermissionBlocked
            ? (bn
                ? (source == ImageSource.camera
                    ? 'ক্যামেরা ব্যবহারের অনুমতি বন্ধ আছে। সেটিংস থেকে চালু করো।'
                    : 'গ্যালারি ব্যবহারের অনুমতি বন্ধ আছে। সেটিংস থেকে চালু করো।')
                : (source == ImageSource.camera
                    ? 'Camera permission is turned off. Enable it in App Settings.'
                    : 'Photos permission is turned off. Enable it in App Settings.'))
            : (bn
                ? 'ছবি খোলা যায়নি। আবার চেষ্টা করো।'
                : 'Could not open the image. Please try again.');
      });
      if (isPermissionBlocked) {
        await PermissionSettingsRecoverySheet.show(
          context,
          type: source == ImageSource.camera
              ? SmartPermissionType.camera
              : SmartPermissionType.photos,
          isBangla: bn,
          onOpenSettings: () async => false,
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = TeacherScope.of(context).isBangla
            ? 'ছবি খোলা যায়নি। আবার চেষ্টা করো।'
            : 'Could not open the image. Please try again.';
      });
    }
  }

  Future<void> _explain() async {
    final bytes = _bytes;
    if (bytes == null || _busy || _sending) return;
    final outboundBytes = _prepared?.bytes ?? bytes;
    setState(() => _sending = true);
    try {
      final services = TeacherScope.of(context);
      // Cost kill switch: an admin can close the AI from the console and this
      // stops spending before a single token is bought.
      if (!services.remoteConfig.aiEnabled) {
        await showAiPausedSheet(context);
        return;
      }
      final bool allowed =
          await services.entitlement.consume(MeteredFeature.scan);
      if (!mounted) return;
      if (!allowed) {
        await showUpgradeSheet(context);
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => ExplainScreen(
            imageBytes: outboundBytes,
            subject: widget.subject,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final bn = services.isBangla;
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bytes = _bytes;
    final previewBytes = _prepared?.bytes ?? bytes;
    final prepStrings =
        bn ? const ImagePrepStrings.bn() : const ImagePrepStrings();
    final disabled = _busy || _sending;
    return Scaffold(
      appBar: AppBar(title: Text(strings.scanTitle), actions: const [
        Padding(
            padding: EdgeInsets.only(right: 20),
            child: ClayIcon('camera', size: 34))
      ]),
      body: SafeArea(
          child: Column(children: [
        Expanded(
            child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 22),
                children: [
              Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(26),
                    gradient: const LinearGradient(
                        colors: [AppColors.indigoDeep, AppColors.indigo],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight)),
                child: Row(children: [
                  Expanded(
                      flex: 6,
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 22, 0, 22),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 9, vertical: 6),
                                    decoration: BoxDecoration(
                                        color: AppColors.marigold,
                                        borderRadius: BorderRadius.circular(8)),
                                    child: Text(
                                        bn
                                            ? 'ছবি থেকে শেখা'
                                            : 'SNAP. ASK. UNDERSTAND.',
                                        style: const TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.indigoDeep))),
                                const SizedBox(height: 12),
                                Text(
                                    bn
                                        ? 'একটি ছবি,\nঅনেক কিছু শেখা!'
                                        : 'A little photo.\nA lightbulb moment.',
                                    style: const TextStyle(
                                        fontSize: 23,
                                        fontWeight: FontWeight.w800,
                                        height: 1.18,
                                        letterSpacing: -.6,
                                        color: Colors.white)),
                                const SizedBox(height: 10),
                                Text(
                                    bn
                                        ? 'পাতাটি দেখাও, একসঙ্গে বুঝে নিই।'
                                        : 'Show me the page. We’ll figure it out together.',
                                    style: const TextStyle(
                                        fontSize: 11,
                                        height: 1.5,
                                        color: Color(0xFFDBDFFF))),
                              ]))),
                  Expanded(
                      flex: 4,
                      child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 12, 8, 12),
                          child: Image.asset('assets/madam/madam_wave.png',
                              height: 172, fit: BoxFit.contain))),
                ]),
              ),
              const SizedBox(height: 18),
              Wrap(spacing: 16, runSpacing: 10, children: [
                _ScanStep(
                    number: '1',
                    label: bn ? 'ছবি দাও' : 'Add photo',
                    active: bytes == null),
                _ScanStep(
                    number: '2',
                    label: bn ? 'দেখে নাও' : 'Check page',
                    active: bytes != null),
                _ScanStep(
                    number: '3',
                    label: bn ? 'শিখতে শুরু' : 'Let’s learn',
                    active: false),
              ]),
              const SizedBox(height: 22),
              Row(children: [
                Expanded(
                    child: Text(
                        bn
                            ? 'তোমার বইয়ের পাতাটি'
                            : 'Your page, ready to explore',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800))),
                if (bytes != null)
                  const Icon(Icons.check_circle_rounded,
                      color: AppColors.mint, size: 22)
              ]),
              const SizedBox(height: 10),
              Material(
                color: dark ? colors.surfaceContainerHigh : Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                    side: BorderSide(
                        color: AppColors.plum.withValues(alpha: .25))),
                clipBehavior: Clip.antiAlias,
                child: bytes == null
                    ? Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 24, vertical: 28),
                        child: Column(children: [
                          Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                  color: AppColors.plum.withValues(alpha: .1),
                                  borderRadius: BorderRadius.circular(24)),
                              child: const ClayIcon('camera', size: 62)),
                          const SizedBox(height: 16),
                          Text(
                              bn
                                  ? 'বই খোলো, ছবি তোলো'
                                  : 'Open your book. Capture a page.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          Text(
                              bn
                                  ? 'একটি পরিষ্কার ছবি দাও—বিষয় চিনে সহজ করে বোঝাবো।'
                                  : 'Add a clear photo. I’ll identify the subject and help you understand it.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 12,
                                  height: 1.5,
                                  color: colors.onSurfaceVariant)),
                        ]))
                    : Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.memory(
                                previewBytes!,
                                key: const ValueKey('scan-page-preview'),
                                height: 280,
                                fit: BoxFit.contain,
                                errorBuilder: (_, __, ___) => Container(
                                  key: const ValueKey('scan-preview-fallback'),
                                  height: 160,
                                  alignment: Alignment.center,
                                  color: colors.surfaceContainerHighest,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.image_outlined,
                                        size: 36,
                                        color: colors.onSurfaceVariant,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        bn
                                            ? 'ছবিটি তৈরি আছে — প্রিভিউ দেখানো যায়নি।'
                                            : 'Photo selected — preview unavailable.',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              bn ? 'ছবির মান ঠিক করো' : 'Page clarity mode',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 6),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ImagePrepModeSelector(
                                selected: _prepMode,
                                strings: prepStrings,
                                onChanged: _selectPrepMode,
                              ),
                            ),
                            if (_prepared != null) ...[
                              const SizedBox(height: 10),
                              ImagePrepStatsBadge(
                                result: _prepared!,
                                strings: prepStrings,
                              ),
                            ],
                            const SizedBox(height: 10),
                            Text(
                              bn
                                  ? 'লেখা স্পষ্ট দেখা যাচ্ছে? তাহলে শুরু করি।'
                                  : 'Is the text clear? Then we’re ready to begin.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: disabled
                            ? null
                            : () => unawaited(_pick(ImageSource.camera)),
                        icon: Icon(bytes == null
                            ? Icons.photo_camera_rounded
                            : Icons.refresh_rounded),
                        label: Text(
                            bytes == null ? strings.camera : strings.retake))),
                const SizedBox(width: 12),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: disabled
                            ? null
                            : () => unawaited(_pick(ImageSource.gallery)),
                        icon: const Icon(Icons.image_rounded),
                        label: Text(strings.gallery))),
              ]),
              if (_busy)
                const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: LinearProgressIndicator()),
              if (_error != null)
                Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_error!,
                        style: TextStyle(fontSize: 12, color: colors.error))),
              const SizedBox(height: 18),
              Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: AppColors.marigold.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(18)),
                  child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.wb_sunny_outlined,
                            size: 21, color: AppColors.inkSoft),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Text(
                                bn
                                    ? 'একবারে একটি পাতা • ভালো আলো • পুরো লেখাটি ফ্রেমে রাখো'
                                    : 'One page at a time • Good light • Keep all the text inside the frame',
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: colors.onSurface))),
                      ])),
            ])),
        Material(
          elevation: 12,
          shadowColor: AppColors.indigo.withValues(alpha: .12),
          color: dark ? colors.surfaceContainer : colors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
          child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Icon(Icons.shield_outlined,
                          size: 14, color: colors.primary),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(
                              bn
                                  ? 'বাটন চাপলেই শুধু ছবিটি AI-কে পাঠানো হবে'
                                  : 'Your photo is shared only when you tap Explain.',
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 1.4,
                                  color: colors.onSurfaceVariant)))
                    ]),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                        key: const ValueKey('scan-study-photo'),
                        onPressed: bytes == null || disabled
                            ? null
                            : () => unawaited(_explain()),
                        icon: _sending
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.auto_awesome_rounded),
                        label: Text(_sending
                            ? (bn ? 'পড়া শুরু হচ্ছে…' : 'Starting your lesson…')
                            : bytes == null
                                ? (bn
                                    ? 'আগে পাতার ছবি দাও'
                                    : 'Add a page photo first')
                                : strings.explainThisPage)),
                    ListenableBuilder(
                        listenable: services.entitlement,
                        builder: (_, __) => services.entitlement.hasAiAccess
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Text(
                                    '${services.entitlement.scansLeftToday} ${strings.freeLeft}',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: colors.onSurfaceVariant)))),
                  ])),
        ),
      ])),
    );
  }
}

class _ScanStep extends StatelessWidget {
  const _ScanStep(
      {required this.number, required this.label, required this.active});
  final String number;
  final String label;
  final bool active;
  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: active
                    ? AppColors.indigo
                    : AppColors.plum.withValues(alpha: .13),
                shape: BoxShape.circle),
            child: Text(number,
                style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: active
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurfaceVariant))),
        const SizedBox(width: 5),
        Text(label,
            style: TextStyle(
                fontSize: 10,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500)),
      ]);
}
