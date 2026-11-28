import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/admin_service.dart';
import '../../services/teacher_services.dart';
import '../../theme/app_theme.dart';
import 'admin_home_screen.dart';

/// Entry point for the admin console. Two honest paths:
/// * build-time dev credentials (`ADMIN_EMAILS` + `ADMIN_PASSCODE_SHA256`),
/// * the Supabase `is_admin()` check once a session exists.
/// Nothing here is security theatre: the server re-checks every admin request.
class AdminGateScreen extends StatefulWidget {
  const AdminGateScreen({super.key});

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
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
          builder: (BuildContext _) => const AdminHomeScreen()),
    );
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
    await Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
          builder: (BuildContext _) => const AdminHomeScreen()),
    );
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
    final bool configured = AdminService.devAccessConfigured;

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
                        ? 'এই অংশ শুধু অ্যাডমিনের জন্য — API key pool, ফ্রি-টিয়ার সীমা, নোটিশ, প্রোমো কোড।'
                        : 'Admins only — API key pool, free-tier meters, notices, promo codes.',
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
              child: Text(bn ? 'আনলক করুন' : 'Unlock admin'),
            ),
          ],
          const SizedBox(height: 22),
          const _SessionCard(
            title: 'Admin sign-in (production)',
            body: 'Sign in with the Supabase account that has '
                'profiles.role = admin. The server checks is_admin() and then '
                'serves Students, Plans and Usage.',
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
          const SizedBox(height: 4),
          TextButton(
            onPressed: _sessionBusy ? null : () => unawaited(_createAccount()),
            child: const Text('First time? Create this account'),
          ),
          const SizedBox(height: 22),
          const _SessionCard(
            title: 'Or paste an access token',
            body:
                'Already have a Supabase access token (JWT)? Paste it here and '
                'the same is_admin() check runs.',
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
          if (_sessionError != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              _sessionError!,
              style: const TextStyle(color: AppColors.coral, fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 10),
          FilledButton.tonal(
            onPressed: _sessionBusy ? null : () => unawaited(_submitSession()),
            child: Text(_sessionBusy ? 'Checking…' : 'Unlock with session'),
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
