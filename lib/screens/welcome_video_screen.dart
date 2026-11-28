import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../app_config.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';

/// First-launch welcome from the madam. Streams [AppConfig.welcomeVideoUrl]
/// when it is configured; otherwise shows the poster frame with a note, so the
/// app never looks broken while the video is still being produced.
class WelcomeVideoScreen extends StatefulWidget {
  const WelcomeVideoScreen({super.key});

  @override
  State<WelcomeVideoScreen> createState() => _WelcomeVideoScreenState();
}

class _WelcomeVideoScreenState extends State<WelcomeVideoScreen> {
  VideoPlayerController? _controller;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    if (AppConfig.welcomeVideoUrl.trim().isNotEmpty) {
      unawaited(_load(AppConfig.welcomeVideoUrl));
    }
  }

  Future<void> _load(String url) async {
    final controller = VideoPlayerController.networkUrl(Uri.parse(url));
    try {
      await controller.initialize();
      await controller.setLooping(false);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
      await controller.play();
    } catch (_) {
      await controller.dispose();
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final strings = services.strings;
    final controller = _controller;
    final bool hasVideo = controller != null && controller.value.isInitialized;

    return Scaffold(
      backgroundColor: AppColors.indigoDeep,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text(strings.welcomeVideo),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Expanded(
              child: Center(
                child: hasVideo
                    ? AspectRatio(
                        aspectRatio: controller.value.aspectRatio,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            VideoPlayer(controller),
                            if (!controller.value.isPlaying)
                              IconButton.filled(
                                iconSize: 42,
                                onPressed: () => unawaited(controller.play()),
                                icon: const Icon(Icons.play_arrow_rounded),
                              ),
                          ],
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: const MadamImage(
                                pose: MadamPose.wave,
                                fit: BoxFit.cover,
                                alignment: Alignment.topCenter,
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              _failed
                                  ? strings.aiUnavailable
                                  : strings.videoSoon,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Text(
                services.isBangla
                    ? 'স্বাগতম! আমি তোমার AI ম্যাডাম। বইয়ের পাতা তুলে দাও, বাকিটা আমি দেখছি।'
                    : 'Welcome! I am your AI Madam. Show me a textbook page and I will take it from there.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  height: 1.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
