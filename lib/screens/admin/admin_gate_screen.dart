import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/admin_service.dart';
import '../../services/teacher_services.dart';
import '../../services/teacher_strings.dart';
import '../../theme/app_theme.dart';
import 'admin_home_screen.dart';

/// Entry point for the admin console. Two honest paths:
/// * build-time dev credentials (`ADMIN_EMAILS` + `ADMIN_PASSCODE_SHA256`),
/// * the Supabase `is_admin()` check once a session exists.
/// Nothing here is security theatre: the server re-checks every admin request.
class AdminGateScreen extends StatefulWidget {
  const AdminGateScreen({super.key, this.onLocked});

  /// Handed to the console: when the console is the root route (`?admin=demo`),
  /// locking has nothing to pop, so the owner is told instead.
  final VoidCallback? onLocked;

  @override
  State<AdminGateScreen> createState() => _AdminGateScreenState();
}

class _AdminGateScreenState extends State<AdminGateScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _passcode = TextEditingController();
  final TextEditingController _sessionToken = TextEditingController();
  final TextEditingController _adminEmail = TextEditingController();
  final TextEditingController _adminPassword = TextEditingController();
  String? _error;
  String? _sessionError;
  String? _sessionInfo;
  bool _busy = false;
  bool _sessionBusy = false;

  /// Starts true: on open we quietly ask the server "is this session admin?"
  /// so a signed-in admin never has to type the password again.
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => unawaited(_enterWithExistingSession()));
  }

  /// The whole point: log in once, stay in.
  Future<void> _enterWithExistingSession() async {
    final services = TeacherScope.of(context);
    if (services.admin.isDemo) {
      // `?admin=demo` (web) or `ADMIN_DEMO=true`: straight into the preview.
      await _openConsole();
      return;
    }
    final session = services.supabase;
    if (session == null || !session.isSignedIn) {
      if (mounted) {
        setState(() {
          _checking = false;
          _adminEmail.text = session?.email ?? _adminEmail.text;
        });
      }
      return;
    }
    _adminEmail.text = session.email ?? _adminEmail.text;
    final result = await services.admin.verifyRemoteAccess(
      session.accessToken ?? '',
    );
    if (!mounted) return;
    if (!result.granted) {
      setState(() {
        _checking = false;
        _sessionError = result.reason;
      });
      return;
    }
    await _openConsole();
  }

  Future<void> _openConsole() {
    return Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
          builder: (BuildContext _) =>
              AdminHomeScreen(onLocked: widget.onLocked)),
    );
  }

  @override
  void dispose() {
    _email.dispose();
    _passcode.dispose();
    _sessionToken.dispose();
    _adminEmail.dispose();
    _adminPassword.dispose();
    super.dispose();
  }

  /// Email + password sign-in against Supabase, then the server's `is_admin()`
  /// check. This is the normal production way in: the app never decides who is
  /// an admin, it only asks.
  Future<void> _submitSignIn() async {
    final services = TeacherScope.of(context);
    final session = services.supabase;
    if (session == null) {
      setState(() => _sessionError = 'Supabase is not wired in this build.');
      return;
    }
    setState(() {
      _sessionBusy = true;
      _sessionError = null;
    });
    final bool ok = await session.signInWithPassword(
      email: _adminEmail.text,
      password: _adminPassword.text,
    );
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _sessionBusy = false;
        _sessionError = session.lastError ?? 'Sign-in failed.';
      });
      return;
    }
    final result = await services.admin.verifyRemoteAccess(
      session.accessToken ?? '',
    );
    if (!mounted) return;
    setState(() => _sessionBusy = false);
    if (!result.granted) {
      setState(() => _sessionError = result.reason);
      await session.signOut();
      return;
    }
    await _openConsole();
  }

  /// First-time setup: create the Supabase account for this email. If the
  /// project asks for email confirmation, the gate says so instead of failing
  /// with a generic error. `admin_emails` on the server decides the role.
  Future<void> _createAccount() async {
    final services = TeacherScope.of(context);
    final session = services.supabase;
    if (session == null) {
      setState(() => _sessionError = 'Supabase is not wired in this build.');
      return;
    }
    if (_adminEmail.text.trim().isEmpty || _adminPassword.text.length < 6) {
      setState(() =>
          _sessionError = 'Email and a password of 6+ characters, please.');
      return;
    }
    setState(() {
      _sessionBusy = true;
      _sessionError = null;
      _sessionInfo = null;
    });
    final bool ok = await session.signUpWithPassword(
      email: _adminEmail.text,
      password: _adminPassword.text,
    );
    if (!mounted) return;
    if (ok) {
      // No confirmation needed: go straight through the is_admin() check.
      await _submitSignIn();
      return;
    }
    setState(() {
      _sessionBusy = false;
      if (session.pendingConfirmation) {
        _sessionInfo = session.lastError;
      } else {
        _sessionError = session.lastError;
      }
    });
  }

  /// Production path: the JWT of a signed-in admin is checked against
  /// `public.is_admin()` by the server, then attached for the admin RPCs.
  Future<void> _submitSession() async {
    final services = TeacherScope.of(context);
    setState(() {
      _sessionBusy = true;
      _sessionError = null;
    });
    final result =
        await services.admin.verifyRemoteAccess(_sessionToken.text.trim());
    if (!mounted) return;
    setState(() => _sessionBusy = false);
    if (!result.granted) {
      setState(() => _sessionError = result.reason);
      return;
    }
    await _openConsole();
  }

  Future<void> _submit() async {
    final services = TeacherScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = services.admin.verifyDevAccess(
      email: _email.text,
      passcode: _passcode.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (!result.granted) {
      setState(() => _error = result.reason);
      return;
    }
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
          builder: (BuildContext _) => const AdminHomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bool bn = services.isBangla;
    final TeacherStrings strings = services.strings;
    final bool configured = AdminService.devAccessConfigured;
    final session = services.supabase;
    final bool signedIn = session?.isSignedIn ?? false;
    final String sessionEmail =
        session?.email?.isNotEmpty == true ? session!.email! : 'Signed in';

    if (_checking) {
      return Scaffold(
        appBar: AppBar(title: const Text('Admin')),
        body: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CircularProgressIndicator(),
              SizedBox(height: 14),
              Text('Checking your admin access…',
                  style: TextStyle(fontSize: 12.5, color: AppColors.inkSoft)),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Admin')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: AppColors.indigo.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.admin_panel_settings_rounded,
                    color: AppColors.indigo, size: 30),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    bn
                        ? 'এই অংশ শুধু অ্যাডমিনের জন্য — AI Key Hub, ফ্রি-টিয়ার সীমা, নোটিশ, প্রোমো কোড।'
                        : 'Admins only — AI Key Hub, free-tier meters, notices, promo codes.',
                    style: const TextStyle(fontSize: 12.5, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (!configured)
            const _NoDevAccessCard()
          else ...<Widget>[
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Admin email',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _passcode,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Passcode',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => unawaited(_submit()),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.coral, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : () => unawaited(_submit()),
              child: Text(strings.unlockAdmin),
            ),
          ],
          const SizedBox(height: 22),
          if (signedIn) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.mint.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const Icon(Icons.verified_user_rounded,
                          color: AppColors.mint),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          sessionEmail,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'You are signed in. The console opens without asking for the '
                    'password again — the server re-checks is_admin() every time.',
                    style: TextStyle(
                        fontSize: 11.5, height: 1.5, color: AppColors.inkSoft),
                  ),
                  if (_sessionError != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      _sessionError!,
                      style:
                          const TextStyle(color: AppColors.coral, fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _sessionBusy
                          ? null
                          : () => unawaited(_enterWithExistingSession()),
                      icon: const Icon(Icons.login_rounded),
                      label: Text(
                          _sessionBusy ? 'Checking…' : (strings.enterConsole)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () async {
                await TeacherScope.of(context).supabase?.signOut();
                if (!mounted) return;
                setState(() {
                  _sessionError = null;
                  _sessionInfo = null;
                });
              },
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Sign out of this account'),
            ),
          ] else ...<Widget>[
            const _SessionCard(
              title: 'Sign in as admin',
              body: 'Use the account whose profiles.role is admin. The server '
                  'checks is_admin() and then serves Students, Plans and Usage.',
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _adminEmail,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Admin email',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _adminPassword,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => unawaited(_submitSignIn()),
            ),
            if (_sessionError != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _sessionError!,
                style: const TextStyle(color: AppColors.coral, fontSize: 12.5),
              ),
            ],
            if (_sessionInfo != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _sessionInfo!,
                style: const TextStyle(color: AppColors.mint, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _sessionBusy ? null : () => unawaited(_submitSignIn()),
              child: Text(_sessionBusy ? 'Signing in…' : 'Sign in as admin'),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              children: <Widget>[
                TextButton(
                  onPressed:
                      _sessionBusy ? null : () => unawaited(_createAccount()),
                  child: const Text('First time? Create this account'),
                ),
                TextButton(
                  onPressed: _sessionBusy
                      ? null
                      : () => unawaited(TeacherScope.of(context)
                          .supabase
                          ?.sendPasswordReset(_adminEmail.text.trim())),
                  child: const Text('Forgot password?'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          if (AdminService.demoAvailable) ...<Widget>[
            _PreviewCard(
              onOpen: () {
                TeacherScope.of(context).admin.enableDemoMode();
                unawaited(_openConsole());
              },
            ),
            const SizedBox(height: 18),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Advanced (developer options)',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
            childrenPadding: const EdgeInsets.only(bottom: 8),
            children: <Widget>[
              if (!configured)
                const _NoDevAccessCard()
              else ...<Widget>[
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Dev admin email',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passcode,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Dev passcode',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => unawaited(_submit()),
                ),
                if (_error != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style:
                        const TextStyle(color: AppColors.coral, fontSize: 12.5),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.tonal(
                  onPressed: _busy ? null : () => unawaited(_submit()),
                  child: Text(strings.unlockDevPasscode),
                ),
                const SizedBox(height: 16),
                const _SessionCard(
                  title: 'Or paste an access token',
                  body: 'Already have a Supabase access token (JWT)? Paste it '
                      'here and the same is_admin() check runs.',
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sessionToken,
                  obscureText: true,
                  autocorrect: false,
                  maxLines: 1,
                  decoration: const InputDecoration(
                    labelText: 'Supabase access token',
                    hintText: 'eyJhbGciOi…',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => unawaited(_submitSession()),
                ),
                const SizedBox(height: 10),
                FilledButton.tonal(
                  onPressed:
                      _sessionBusy ? null : () => unawaited(_submitSession()),
                  child: Text(
                      _sessionBusy ? 'Checking…' : 'Unlock with session token'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 26),
          Text(
            bn
                ? 'প্রোডাকশনে অ্যাক্সেস Supabase-এর is_admin() দিয়ে যাচাই হয় (profiles.role = admin)। '
                    'ক্লায়েন্টে যা-ই patch হোক, অ্যাডমিন Edge Functions সার্ভারে আবার চেক করে।'
                : 'In production, access is verified by Supabase is_admin() (profiles.role = admin). '
                    'Admin Edge Functions re-check the claim server-side, so a patched client gains nothing.',
            style: const TextStyle(
                fontSize: 11.5, color: AppColors.inkSoft, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.indigo.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
          const SizedBox(height: 4),
          Text(
            body,
            style: const TextStyle(
                fontSize: 11, height: 1.5, color: AppColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.plum.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.plum.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Row(
            children: <Widget>[
              Icon(Icons.preview_outlined, color: AppColors.plum, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Preview the console with sample data',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Opens every tab — Students, Plans, Usage, Promos — filled with '
            'made-up students. Nothing is real and nothing leaves this device: '
            'no sign-in, no server, no live data.',
            style: TextStyle(
                fontSize: 11.5, height: 1.5, color: AppColors.inkSoft),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: onOpen,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('Open sample-data preview'),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoDevAccessCard extends StatelessWidget {
  const _NoDevAccessCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'No admin access in this build',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Either sign in with a Supabase admin account, or run a dev build with:',
            style: TextStyle(fontSize: 12.5, height: 1.5),
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Text(
              '--dart-define=ADMIN_EMAILS=you@example.com\n'
              '--dart-define=ADMIN_PASSCODE_SHA256=<sha256 of the passcode>',
              style:
                  TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.6),
            ),
          ),
        ],
      ),
    );
  }
}
