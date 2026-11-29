import 'dart:async';

import 'package:flutter/material.dart';

import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'premium_screen.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';

/// Root navigator: home, my study, a raised scan button, premium and settings.
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

/// Where the Settings tab sits, given whether Premium is on screen.
///
/// Pulled out of `build` so the console's premium switch has an obvious, testable
/// contract: hiding Premium must move Settings with it, or the two disagree and
/// the wrong page renders behind the selected tab.
int settingsTabIndex({required bool premiumVisible}) => premiumVisible ? 3 : 2;

class _AppShellState extends State<AppShell> {
  late int _index = widget.initialIndex;

  void _goToTab(int tab) => setState(() => _index = tab);

  Future<void> _openScanner() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (BuildContext _) => const ScanScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bool bn = services.isBangla;
    // The admin console can hide the Premium tab, close the scanner and write a
    // notice without shipping a release, so the shell rebuilds with the remote
    // config rather than trusting the build it shipped with.
    return ListenableBuilder(
      listenable: services.remoteConfig,
      builder: (BuildContext context, Widget? _) => _buildShell(context, bn),
    );
  }

  Widget _buildShell(BuildContext context, bool bn) {
    final services = TeacherScope.of(context);
    final config = services.remoteConfig;
    final bool premiumVisible = config.premiumEnabled;
    final bool aiOn = config.aiEnabled;
    // The page list has to shrink with the nav bar, not just the bar: when an
    // admin hides Premium at runtime the Settings page moves from index 3 to 2,
    // and an IndexedStack that kept four children would show the paywall body
    // behind the Settings tab.
    final int settingsIndex = settingsTabIndex(premiumVisible: premiumVisible);
    final pages = <Widget>[
      HomeScreen(onOpenTab: _goToTab),
      const HistoryScreen(),
      if (premiumVisible) const PremiumScreen(embedded: true),
      SettingsScreen(
        pulseController: services.pulseController,
        preferences: services.preferences,
        reviewController: services.reviewController,
        diagnosticsController: services.diagnosticsController,
        onboardingController: services.onboardingController,
        legalController: services.legalController,
      ),
    ];

    return Scaffold(
      // A student standing on the Premium tab when an admin hides it would
      // otherwise keep an out-of-range index and see a blank body.
      body: IndexedStack(
        index: _index.clamp(0, pages.length - 1),
        children: pages,
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: SizedBox(
        width: 68,
        height: 68,
        child: FloatingActionButton(
          onPressed: aiOn ? () => unawaited(_openScanner()) : null,
          disabledElevation: 0,
          backgroundColor: aiOn ? AppColors.indigo : AppColors.inkSoft,
          foregroundColor: Colors.white,
          elevation: aiOn ? 6 : 0,
          shape: const CircleBorder(),
          tooltip:
              aiOn ? services.strings.scanPage : (bn ? 'AI বন্ধ' : 'AI paused'),
          child: const Icon(Icons.document_scanner_rounded, size: 30),
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        height: 72,
        padding: EdgeInsets.zero,
        color: Theme.of(context).colorScheme.surface,
        notchMargin: 8,
        shape: const CircularNotchedRectangle(),
        child: Row(
          children: <Widget>[
            _NavItem(
              icon: Icons.home_rounded,
              label: bn ? 'হোম' : 'Home',
              selected: _index == 0,
              onTap: () => _goToTab(0),
            ),
            _NavItem(
              icon: Icons.menu_book_rounded,
              label: bn ? 'আমার পড়া' : 'My study',
              selected: _index == 1,
              onTap: () => _goToTab(1),
            ),
            const SizedBox(width: 68),
            if (premiumVisible)
              _NavItem(
                icon: Icons.workspace_premium_rounded,
                label: bn ? 'প্রিমিয়াম' : 'Premium',
                selected: _index == 2,
                onTap: () => _goToTab(2),
              ),
            _NavItem(
              icon: Icons.settings_rounded,
              label: bn ? 'সেটিংস' : 'Settings',
              selected: _index == settingsIndex,
              onTap: () => _goToTab(settingsIndex),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final Color color = selected ? AppColors.indigo : colors.onSurfaceVariant;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
