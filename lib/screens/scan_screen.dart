import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_image_prep_kit/smart_image_prep_kit.dart';
import 'package:smart_permission_kit/smart_permission_kit.dart';

import '../services/entitlement_service.dart';
import '../services/study_shelf_service.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/clay_icon.dart';
import '../widgets/madam_art.dart';
import '../widgets/premium_gate.dart';
import '../widgets/study_surfaces.dart';
import '../chat_studio/hub_chat_models.dart';
import 'chat_studio_screen.dart';

/// Local camera/gallery preview in Warm Study Studio style.
/// Only the explicit bottom study action starts AI.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, this.subject = '', this.picker});

  final String subject;
  final ImagePicker? picker;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  static const List<String> _defaultSubjects = <String>[
    'Science',
    'English',
    'Bengali',
    'History',
    'Geography',
  ];

  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  final TextEditingController _noteController = TextEditingController();

  Uint8List? _bytes;
  ImagePrepMode _prepMode = ImagePrepMode.aiFast;
  PreparedImageResult? _prepared;
  bool _busy = false;
  bool _sending = false;
  String? _error;
  String? _shelfImageId;
  late String _selectedSubject;

  @override
  void initState() {
    super.initState();
    _selectedSubject = widget.subject.trim();
  }

  @override
  void didUpdateWidget(covariant ScanScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject != widget.subject &&
        widget.subject.trim().isNotEmpty) {
      _selectedSubject = widget.subject.trim();
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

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
        _shelfImageId = null;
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
      final customTitle = _noteController.text.trim();
      // Persist the page photo on the local shelf so it can be revisited,
      // marked Studied, and re-explained without re-shooting. Reuse the
      // existing entry when the preview was loaded from the shelf.
      String? shelfId = _shelfImageId;
      if (shelfId == null || services.shelf.findScanImage(shelfId) == null) {
        final savedImg = await services.shelf.saveScanImage(
          outboundBytes,
          subject: _selectedSubject,
          title: customTitle,
        );
        if (!mounted) return;
        shelfId = savedImg.id;
        _shelfImageId = shelfId;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => ChatStudioScreen(
            // The same Deepa chat, opened on this page photo.
            initialSubject: _selectedSubject,
            sourcePage: HubSourcePage(
              imageBytes: outboundBytes,
              title: customTitle,
              shelfScanImageId: shelfId,
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _loadSavedScan(SavedScanImageEntry entry) async {
    if (_busy || _sending) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final services = TeacherScope.of(context);
      final loaded = await services.shelf.readScanImageBytes(entry);
      if (!mounted) return;
      if (loaded == null) {
        setState(() {
          _busy = false;
          _error = services.isBangla
              ? 'ছবি খোলা যায়নি। আবার চেষ্টা করো।'
              : 'Could not open the image. Please try again.';
        });
        return;
      }
      final prepared = _prepare(loaded, _prepMode);
      setState(() {
        _bytes = loaded;
        _prepared = prepared;
        _shelfImageId = entry.id;
        if (entry.subject.isNotEmpty) _selectedSubject = entry.subject;
        _busy = false;
      });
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

  Widget _savedPagesSection(TeacherServices services, bool bn) {
    return ListenableBuilder(
      listenable: services.shelf,
      builder: (BuildContext context, Widget? _) {
        final saved = services.shelf.scanImages;
        if (saved.isEmpty) return const SizedBox.shrink();
        return Column(
          key: const ValueKey<String>('scan-saved-pages'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                bn ? 'আগের তোলা বইের পাতা' : 'Saved textbook pages',
                style:
                    const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
            ),
            ...saved.map((SavedScanImageEntry entry) =>
                _savedScanCard(services, entry, bn)),
          ],
        );
      },
    );
  }

  Widget _savedScanCard(
      TeacherServices services, SavedScanImageEntry entry, bool bn) {
    final scheme = Theme.of(context).colorScheme;
    final label = entry.title.isNotEmpty
        ? entry.title
        : (entry.subject.isNotEmpty ? entry.subject : (bn ? 'পাতা' : 'Page'));
    final subtitle = <String>[
      if (entry.subject.isNotEmpty && entry.subject != entry.title)
        entry.subject,
      if (entry.topic.isNotEmpty) entry.topic,
      if (entry.studied) (bn ? 'পঢ়া \u2713' : 'Studied \u2713'),
    ].join(' \u00b7 ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: StudySurfaceCard(
        key: ValueKey<String>('saved-scan-${entry.id}'),
        onTap: () => unawaited(_loadSavedScan(entry)),
        padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 56,
                height: 56,
                child: FutureBuilder<Uint8List?>(
                  future: services.shelf.readScanImageBytes(entry),
                  builder:
                      (BuildContext context, AsyncSnapshot<Uint8List?> snap) {
                    final data = snap.data;
                    if (data != null) {
                      return Image.memory(
                        data,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) =>
                            const Icon(Icons.broken_image_outlined),
                      );
                    }
                    return const Icon(Icons.image_outlined);
                  },
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                  if (subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            IconButton(
              key: ValueKey<String>('scan-mark-studied-${entry.id}'),
              tooltip: bn ? 'পঢ়া' : 'Studied',
              onPressed: () =>
                  unawaited(services.shelf.toggleScanImageStudied(entry.id)),
              icon: Icon(
                entry.studied
                    ? Icons.check_circle_rounded
                    : Icons.circle_outlined,
                color: entry.studied ? AppColors.mint : scheme.onSurfaceVariant,
              ),
            ),
            IconButton(
              key: ValueKey<String>('scan-remove-saved-${entry.id}'),
              tooltip: bn ? 'মুেষেফেলো' : 'Remove',
              onPressed: () =>
                  unawaited(services.shelf.removeScanImage(entry.id)),
              icon: Icon(Icons.delete_outline_rounded,
                  color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  List<String> _subjectOptions() {
    final items = List<String>.from(_defaultSubjects);
    if (_selectedSubject.isNotEmpty && !items.contains(_selectedSubject)) {
      items.insert(0, _selectedSubject);
    }
    return items;
  }

  Widget _buildCaptureActions(
    BuildContext context, {
    required bool hasPhoto,
    required bool disabled,
  }) {
    final strings = TeacherScope.of(context).strings;
    final cameraBtn = FilledButton.icon(
      onPressed: disabled ? null : () => unawaited(_pick(ImageSource.camera)),
      icon: Icon(
        hasPhoto ? Icons.refresh_rounded : Icons.photo_camera_rounded,
      ),
      label: Text(hasPhoto ? strings.retake : strings.camera),
    );
    final galleryBtn = FilledButton.tonalIcon(
      onPressed: disabled ? null : () => unawaited(_pick(ImageSource.gallery)),
      icon: const Icon(Icons.photo_library_outlined),
      label: Text(strings.gallery),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stack = constraints.maxWidth < 290 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.35;
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              cameraBtn,
              const SizedBox(height: 10),
              galleryBtn,
            ],
          );
        }
        return Row(
          children: <Widget>[
            Expanded(child: cameraBtn),
            const SizedBox(width: 10),
            Expanded(child: galleryBtn),
          ],
        );
      },
    );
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
    final subjects = _subjectOptions();

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.scanTitle),
        actions: const <Widget>[
          Padding(
            padding: EdgeInsets.only(right: 18),
            child: ClayIcon('camera', size: 32),
          ),
        ],
      ),
      body: StudyPageBackground(
        child: SafeArea(
          top: false,
          child: Column(
            children: <Widget>[
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  children: <Widget>[
                    StudyHeroBanner(
                      badge: bn ? 'ছবি থেকে শেখা' : 'SNAP. ASK. UNDERSTAND.',
                      badgeIcon: Icons.document_scanner_rounded,
                      title: bn ? 'পাতার ছবি দাও' : 'Snap a book page',
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                      trailing: const MadamImage(
                        pose: MadamPose.wave,
                        width: 72,
                        height: 64,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (bytes == null)
                      _EmptyViewfinderCard(
                        bn: bn,
                        busy: _busy,
                        actions: _buildCaptureActions(
                          context,
                          hasPhoto: false,
                          disabled: disabled,
                        ),
                      )
                    else
                      StudySurfaceCard(
                        accentColor: AppColors.indigo,
                        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              alignment: WrapAlignment.spaceBetween,
                              children: <Widget>[
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    const StudyIconBadge(
                                      icon: Icons.auto_fix_high_rounded,
                                      color: AppColors.indigo,
                                      size: 32,
                                      iconSize: 17,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      bn ? 'পাতার প্রিভিউ' : 'Page preview',
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                if (_selectedSubject.isNotEmpty)
                                  SubjectAccentBadge(
                                    subject: _selectedSubject,
                                    compact: true,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Container(
                              decoration: BoxDecoration(
                                color: dark
                                    ? AppColors.darkElevated
                                    : AppColors.paperTint,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: dark
                                      ? AppColors.darkBorder
                                      : AppColors.borderWarm,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Image.memory(
                                previewBytes!,
                                key: const ValueKey<String>(
                                  'scan-page-preview',
                                ),
                                height: 176,
                                fit: BoxFit.contain,
                                gaplessPlayback: true,
                                errorBuilder: (_, __, ___) => Container(
                                  key: const ValueKey<String>(
                                    'scan-preview-fallback',
                                  ),
                                  height: 132,
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.all(16),
                                  color: colors.surfaceContainerHighest,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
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
                            if (_prepared != null) ...<Widget>[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: ImagePrepStatsBadge(
                                  result: _prepared!,
                                  strings: prepStrings,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Text(
                              bn
                                  ? 'লেখা স্পষ্ট দেখা যাচ্ছে? তাহলে শুরু করি।'
                                  : 'Is the text clear? Then we’re ready to begin.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                height: 1.45,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 12),
                            _buildCaptureActions(
                              context,
                              hasPhoto: true,
                              disabled: disabled,
                            ),
                          ],
                        ),
                      ),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: 12),
                      StudySurfaceCard(
                        accentColor: colors.error,
                        backgroundColor:
                            colors.errorContainer.withValues(alpha: 0.72),
                        padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.error_outline_rounded,
                              size: 18,
                              color: colors.onErrorContainer,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: colors.onErrorContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        _ScanStepPill(
                          number: '1',
                          label: bn ? 'ছবি দাও' : 'Add photo',
                          active: bytes == null,
                        ),
                        _ScanStepPill(
                          number: '2',
                          label: bn ? 'দেখে নাও' : 'Check page',
                          active: bytes != null,
                        ),
                        _ScanStepPill(
                          number: '3',
                          label: bn ? 'শিখতে শুরু' : 'Let’s learn',
                          active: false,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    StudySurfaceCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          StudySectionHeader(
                            title: bn
                                ? 'বিষয় ও প্রশ্ন (ঐচ্ছিক)'
                                : 'Subject & question note (optional)',
                            icon: Icons.school_outlined,
                            accentColor: AppColors.plum,
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: subjects.map((String subject) {
                              final selected = _selectedSubject == subject;
                              final style = StudySubjectStyle.of(
                                subject,
                                isDark: dark,
                              );
                              return FilterChip(
                                selected: selected,
                                label: Text(subject),
                                avatar: Icon(
                                  style.icon,
                                  size: 16,
                                  color: selected
                                      ? colors.onSecondaryContainer
                                      : style.accent,
                                ),
                                onSelected: (bool value) {
                                  setState(() {
                                    _selectedSubject = value ? subject : '';
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _noteController,
                            textInputAction: TextInputAction.done,
                            maxLines: 2,
                            minLines: 1,
                            decoration: InputDecoration(
                              hintText: bn
                                  ? 'অধ্যায় বা নির্দিষ্ট প্রশ্ন লিখতে পারো (যেমন: প্রশ্ন নং ৪)'
                                  : 'Add a chapter title or question (e.g. Q4 or Friction)',
                              prefixIcon: const Icon(Icons.edit_note_rounded),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _savedPagesSection(services, bn),
                    const SizedBox(height: 14),
                    StudySurfaceCard(
                      accentColor: AppColors.marigoldDeep,
                      backgroundColor: dark
                          ? AppColors.darkElevated
                          : const Color(0xFFFFF8E6),
                      padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const StudyIconBadge(
                            icon: Icons.wb_sunny_outlined,
                            color: AppColors.marigoldDeep,
                            size: 36,
                            iconSize: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  bn
                                      ? 'পরিষ্কার ছবির টিপস'
                                      : 'Tip for a clear scan',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  bn
                                      ? 'ভালো আলোয়, সোজা করে পাতার ছবি তুললে লেখা আর ডায়াগ্রাম সবচেয়ে ভালো বোঝা যায়।'
                                      : 'Good light and a straight photo help Deepa read diagrams, formulas and fine print cleanly.',
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.45,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: dark ? AppColors.darkSurface : AppColors.paper,
                  border: Border(
                    top: BorderSide(
                      color: dark ? AppColors.darkBorder : AppColors.borderWarm,
                    ),
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? 0.25 : 0.05),
                      blurRadius: 16,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.shield_outlined,
                          size: 14,
                          color: AppColors.mint,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            bn
                                ? 'তুমি বাটন না চাপা পর্যন্ত ছবি AI-কে পাঠানো হয় না।'
                                : 'Your photo stays local until you tap Explain.',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const ValueKey<String>('scan-study-photo'),
                      onPressed: bytes != null && !disabled
                          ? () => unawaited(_explain())
                          : null,
                      icon: _sending
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.auto_awesome_rounded),
                      label: Text(strings.explainThisPage),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScanStepPill extends StatelessWidget {
  const _ScanStepPill({
    required this.number,
    required this.label,
    required this.active,
  });

  final String number;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: active
            ? scheme.primary
            : (isDark ? AppColors.darkElevated : AppColors.paper),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active
              ? scheme.primary
              : (isDark ? AppColors.darkBorder : AppColors.borderWarm),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active
                  ? Colors.white.withValues(alpha: 0.22)
                  : scheme.primary.withValues(alpha: 0.14),
            ),
            alignment: Alignment.center,
            child: Text(
              number,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: active ? Colors.white : scheme.primary,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              color: active ? Colors.white : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyViewfinderCard extends StatelessWidget {
  const _EmptyViewfinderCard({
    required this.bn,
    required this.busy,
    required this.actions,
  });

  final bool bn;
  final bool busy;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    return StudySurfaceCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          CustomPaint(
            painter: _ViewfinderFramePainter(
              cornerColor: isDark ? AppColors.marigold : AppColors.indigo,
              dashColor: (isDark ? AppColors.darkBorder : AppColors.borderWarm)
                  .withValues(alpha: 0.9),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkElevated.withValues(alpha: 0.72)
                    : AppColors.paperTint.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (isDark ? AppColors.marigold : AppColors.indigo)
                          .withValues(alpha: 0.12),
                      border: Border.all(
                        color: (isDark ? AppColors.marigold : AppColors.indigo)
                            .withValues(alpha: 0.28),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: busy
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : const ClayIcon('camera', size: 38),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          bn
                              ? 'বই খোলো, ছবি তোলো'
                              : 'Open your book. Capture a page.',
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          bn
                              ? 'একটি পরিষ্কার ছবি দাও — দীপা সহজ করে বোঝাবেন।'
                              : 'Add a clear photo — Deepa will explain it simply.',
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          actions,
        ],
      ),
    );
  }
}

class _ViewfinderFramePainter extends CustomPainter {
  const _ViewfinderFramePainter({
    required this.cornerColor,
    required this.dashColor,
  });

  final Color cornerColor;
  final Color dashColor;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(1.5),
      const Radius.circular(18),
    );

    final dashPaint = Paint()
      ..color = dashColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      double distance = 0;
      const double dash = 7;
      const double gap = 5;
      while (distance < metric.length) {
        final next = (distance + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), dashPaint);
        distance += dash + gap;
      }
    }

    final cornerPaint = Paint()
      ..color = cornerColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    const double arm = 22;
    const double pad = 4;
    canvas.drawLine(
      const Offset(pad, pad + arm),
      const Offset(pad, pad),
      cornerPaint,
    );
    canvas.drawLine(
      const Offset(pad, pad),
      const Offset(pad + arm, pad),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(size.width - pad - arm, pad),
      Offset(size.width - pad, pad),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(size.width - pad, pad),
      Offset(size.width - pad, pad + arm),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(pad, size.height - pad - arm),
      Offset(pad, size.height - pad),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(pad, size.height - pad),
      Offset(pad + arm, size.height - pad),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(size.width - pad - arm, size.height - pad),
      Offset(size.width - pad, size.height - pad),
      cornerPaint,
    );
    canvas.drawLine(
      Offset(size.width - pad, size.height - pad - arm),
      Offset(size.width - pad, size.height - pad),
      cornerPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ViewfinderFramePainter oldDelegate) =>
      oldDelegate.cornerColor != cornerColor ||
      oldDelegate.dashColor != dashColor;
}
