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
    final pages = <Widget>[
      HomeScreen(onOpenTab: _goToTab),
      const HistoryScreen(),
      const PremiumScreen(embedded: true),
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
      body: IndexedStack(index: _index, children: pages),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: SizedBox(
        width: 68,
        height: 68,
        child: FloatingActionButton(
          onPressed: () => unawaited(_openScanner()),
          backgroundColor: AppColors.indigo,
          foregroundColor: Colors.white,
          elevation: 6,
          shape: const CircleBorder(),
          tooltip: services.strings.scanPage,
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
            _NavItem(
              icon: Icons.workspace_premium_rounded,
              label: bn ? 'প্রিমিয়াম' : 'Premium',
              selected: _index == 2,
              onTap: () => _goToTab(2),
            ),
            _NavItem(
              icon: Icons.settings_rounded,
              label: bn ? 'সেটিংস' : 'Settings',
              selected: _index == 3,
              onTap: () => _goToTab(3),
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
