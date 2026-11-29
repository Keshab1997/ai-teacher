import 'package:flutter/material.dart';

import '../services/teacher_services.dart';
import '../widgets/clay_icon.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';

/// Only study destinations belong in the primary navigation.
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialIndex = 0});
  final int initialIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialIndex.clamp(0, 2);

  void _goToTab(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListenableBuilder(
      listenable: services.preferences,
      builder: (context, _) => Scaffold(
        body: IndexedStack(
          index: _index,
          children: <Widget>[
            HomeScreen(onOpenTab: _goToTab),
            const HistoryScreen(),
            SettingsScreen(
              pulseController: services.pulseController,
              preferences: services.preferences,
              reviewController: services.reviewController,
              diagnosticsController: services.diagnosticsController,
              onboardingController: services.onboardingController,
              legalController: services.legalController,
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: _goToTab,
          destinations: <NavigationDestination>[
            NavigationDestination(
              icon: const ClayIcon('home', size: 32),
              selectedIcon: const ClayIcon('home', size: 36),
              label: services.strings.navHome,
            ),
            NavigationDestination(
              icon: const ClayIcon('books', size: 32),
              selectedIcon: const ClayIcon('books', size: 36),
              label: services.strings.navMyStudy,
            ),
            NavigationDestination(
              icon: const ClayIcon('settings', size: 32),
              selectedIcon: const ClayIcon('settings', size: 36),
              label: services.strings.navSettings,
            ),
          ],
        ),
      ),
    );
  }
}
