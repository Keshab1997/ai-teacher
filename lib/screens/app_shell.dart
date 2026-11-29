import 'dart:async';

import 'package:flutter/material.dart';

import '../services/teacher_services.dart';
import '../widgets/clay_icon.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'settings_screen.dart';
import 'profile_screen.dart';
import '../services/student_profile_service.dart';
import '../services/supabase_session.dart';

/// Only study destinations belong in the primary navigation.
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.initialIndex = 0});
  final int initialIndex;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  late int _index = widget.initialIndex.clamp(0, 3);

  StudentProfileService? _profile;
  SupabaseSessionService? _session;
  String? _user;
  Timer? _timer;
  String _day = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final services = TeacherScope.of(context);
    if (_profile == services.studentProfile) return;
    _session?.removeListener(_accountChanged);
    _profile = services.studentProfile;
    _session = services.supabase;
    _user = _session?.userId;
    _session?.addListener(_accountChanged);
    // Avoid notifying inherited widgets in the middle of their build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          _day !=
              StudentProfileService.dayKey(StudentProfileService.indiaNow())) {
        _sync();
      }
    });
  }

  void _accountChanged() {
    if (_user == _session?.userId) return;
    setState(() {
      _user = _session?.userId;
      _index = 0;
    });
    scheduleMicrotask(() {
      if (mounted) _sync();
    });
  }

  void _sync() {
    _day = StudentProfileService.dayKey(StudentProfileService.indiaNow());
    unawaited(TeacherScope.of(context).entitlement.refreshServerGate());
    unawaited(_profile?.refresh());
    unawaited(TeacherScope.of(context).scans.refresh());
    unawaited(TeacherScope.of(context).homework.refresh());
    unawaited(TeacherScope.of(context).memory.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _sync();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _session?.removeListener(_accountChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _goToTab(int index) => setState(() => _index = index);

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    return ListenableBuilder(
      listenable: services.preferences,
      builder: (context, _) => Scaffold(
        body: IndexedStack(
          key: ValueKey('account-tabs:${_user ?? 'signed_out'}'),
          index: _index,
          children: <Widget>[
            HomeScreen(onOpenTab: _goToTab),
            const HistoryScreen(),
            const ProfileScreen(),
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
              icon: const ClayIcon('profile', size: 32),
              selectedIcon: const ClayIcon('profile', size: 36),
              label: services.isBangla ? 'প্রোফাইল' : 'Profile',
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
