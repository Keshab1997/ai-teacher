import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Which 3D render of the AI madam to show.
///
/// `namaskar` is the greeting pose: both palms together, the way a teacher
/// welcomes a student at the door. It is the first thing a new student sees, so
/// it is the default on the login screen and in the chat avatar.
enum MadamPose { hero, wave, keys, namaskar }

/// The app's 3D mascot. Falls back to a painted avatar if the asset is missing,
/// so tests and web previews never crash on a missing image.
class MadamImage extends StatelessWidget {
  const MadamImage({
    super.key,
    this.pose = MadamPose.hero,
    this.height,
    this.width,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.bottomCenter,
  });

  final MadamPose pose;
  final double? height;
  final double? width;
  final BoxFit fit;
  final Alignment alignment;

  static String assetFor(MadamPose pose) => switch (pose) {
        MadamPose.hero => 'assets/madam/madam_hero.png',
        MadamPose.wave => 'assets/madam/madam_wave.png',
        MadamPose.keys => 'assets/madam/madam_keys.png',
        MadamPose.namaskar => 'assets/madam/madam_namaskar.png',
      };

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetFor(pose),
      height: height,
      width: width,
      fit: fit,
      alignment: alignment,
      errorBuilder: (BuildContext context, Object error, StackTrace? stack) {
        return _MadamFallback(height: height, width: width);
      },
    );
  }
}

class _MadamFallback extends StatelessWidget {
  const _MadamFallback({this.height, this.width});

  final double? height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: width,
      constraints: const BoxConstraints(minHeight: 64, minWidth: 64),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: <Color>[AppColors.indigo, AppColors.plum],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(Icons.school_rounded, color: Colors.white, size: 32),
    );
  }
}

/// Round avatar of the madam used in chat bubbles.
class MadamAvatar extends StatelessWidget {
  const MadamAvatar({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppColors.mint.withValues(alpha: 0.18),
        border:
            Border.all(color: AppColors.mint.withValues(alpha: 0.5), width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: ClipOval(
        child: MadamImage(
          pose: MadamPose.namaskar,
          width: size,
          height: size,
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
        ),
      ),
    );
  }
}
