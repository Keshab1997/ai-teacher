import 'package:flutter/material.dart';

/// Small AI-crafted clay illustrations, shared by study cards and navigation.
/// Labels live on the controls, so these decorative images are not read twice.
class ClayIcon extends StatelessWidget {
  const ClayIcon(this.name, {super.key, this.size = 32});

  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/branding/clay_$name.png',
        width: size,
        height: size,
        fit: BoxFit.contain,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => Icon(
          switch (name) {
            'pdf' => Icons.upload_file_rounded,
            'camera' => Icons.photo_camera_rounded,
            'home' => Icons.home_rounded,
            'profile' => Icons.person_rounded,
            'settings' => Icons.settings_rounded,
            _ => Icons.menu_book_rounded,
          },
          size: size,
        ),
      );
}
