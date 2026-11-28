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
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _email.dispose();
    _passcode.dispose();
    super.dispose();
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
