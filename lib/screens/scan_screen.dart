import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/entitlement_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/premium_gate.dart';
import 'explain_screen.dart';

/// Camera / gallery entry. The page image is OCR'd on the device, then handed
/// to the explain screen which spends the meter and calls the AI.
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
  bool _busy = false;
  String? _error;

  Future<void> _pick(ImageSource source) async {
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
        setState(() => _busy = false);
        return;
      }
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  Future<void> _explain() async {
    final bytes = _bytes;
    if (bytes == null) return;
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
          imageBytes: bytes,
          subject: widget.subject,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final bytes = _bytes;

    return Scaffold(
      appBar: AppBar(title: Text(strings.scanTitle)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(
                      color: bytes == null
                          ? Colors.black.withValues(alpha: 0.08)
                          : Colors.transparent,
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  alignment: Alignment.center,
                  child: bytes == null
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            const Icon(Icons.document_scanner_rounded,
                                size: 64, color: AppColors.indigo),
                            const SizedBox(height: 12),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 28),
                              child: Text(
                                services.isBangla
                                    ? 'বইয়ের পাতা ফ্রেমের মধ্যে রাখুন, আলো যেন ভালো থাকে।'
                                    : 'Keep the page inside the frame, in good light.',
                                textAlign: TextAlign.center,
                                style:
                                    const TextStyle(color: AppColors.inkSoft),
                              ),
                            ),
                          ],
                        )
                      : Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(color: AppColors.coral, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              if (_busy)
                const Center(child: CircularProgressIndicator())
              else if (bytes == null)
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => unawaited(_pick(ImageSource.camera)),
                        icon: const Icon(Icons.photo_camera_rounded),
                        label: Text(strings.camera),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => unawaited(_pick(ImageSource.gallery)),
                        icon: const Icon(Icons.image_rounded),
                        label: Text(strings.gallery),
                      ),
                    ),
                  ],
                )
              else
                Column(
                  children: <Widget>[
                    FilledButton.icon(
                      onPressed: () => unawaited(_explain()),
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: Text(strings.explainThisPage),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                unawaited(_pick(ImageSource.camera)),
                            icon: const Icon(Icons.refresh_rounded),
                            label: Text(strings.retake),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                unawaited(_pick(ImageSource.gallery)),
                            icon: const Icon(Icons.image_rounded),
                            label: Text(strings.gallery),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              ListenableBuilder(
                listenable: services.entitlement,
                builder: (BuildContext _, Widget? __) {
                  if (services.entitlement.hasAiAccess) {
                    return const SizedBox.shrink();
                  }
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const PremiumLockBadge(),
                      const SizedBox(width: 8),
                      Text(
                        '${services.entitlement.scansLeftToday} ${strings.freeLeft}',
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.inkSoft),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
