import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/oauth_links.dart';
import '../services/supabase_session.dart';
import '../services/teacher_services.dart';
import '../theme/app_theme.dart';
import '../widgets/madam_art.dart';

/// The student account page — sign in, sign up, reset a password, or stay a
/// guest.
///
/// Why accounts exist at all: the free-tier meter, the subscription row and the
/// `explain` function are all keyed to a Supabase user id. A guest still gets an
/// anonymous one (so the app works with zero friction); an account adds
/// cross-device history, a recoverable password and a Play purchase that follows
/// the student to a new phone.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.onFinished});

  /// Called after the student signs in, signs up or chooses "continue as guest".
  final VoidCallback? onFinished;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

enum _Mode { signIn, signUp }

class _AuthScreenState extends State<AuthScreen> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  _Mode _mode = _Mode.signIn;
  bool _busy = false;
  bool _waitingGoogle = false;
  String? _error;
  String? _info;
  StreamSubscription<Uri>? _oauthSub;
  Timer? _oauthTimeout;

  SupabaseSessionService? get _session => TeacherScope.of(context).supabase;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _listenForLinks());
  }

  /// One listener for every deep link the app can receive:
  /// `?code=` (Google/OAuth), `?verified=1&access_token=…` (email confirmation
  /// opened the app cold) and the plain `?verified=1` case.
  Future<void> _listenForLinks() async {
    final SupabaseSessionService? session = _session;
    if (session == null || !session.isConfigured) return;
    final OAuthLinks links = OAuthLinks();
    unawaited(_oauthSub?.cancel() ?? Future<void>.value());
    _oauthSub = links.stream().listen((Uri uri) => unawaited(_handleLink(uri)));
    final Uri? initial = await links.initial();
    if (initial != null) await _handleLink(initial);
  }

  Future<void> _handleLink(Uri uri) async {
    final SupabaseSessionService? session = _session;
    if (session == null || !mounted) return;
    final String? token = uri.queryParameters['access_token'];
    if (token != null && token.isNotEmpty) {
      final bool ok = await session.signInWithTokens(
        accessToken: token,
        refreshToken: uri.queryParameters['refresh_token'] ?? '',
      );
      if (!mounted) return;
      if (ok) {
        _finish();
      } else {
        setState(() => _error = session.lastError);
      }
      return;
    }
    if (uri.queryParameters['verified'] == '1' ||
        uri.queryParameters['recovery'] == '1') {
      setState(() {
        _info = 'Email verified ✅ — sign in below to start.';
        _busy = false;
        _waitingGoogle = false;
      });
      return;
    }
    if (uri.queryParameters['code'] != null) {
      await _finishOAuth(uri);
    }
  }

  @override
  void dispose() {
    unawaited(_oauthSub?.cancel() ?? Future<void>.value());
    _oauthTimeout?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Opens Google in the browser and waits for the `login-callback` deep link.
  /// One tap, no password to remember — the biggest drop-off saver for students.
  Future<void> _googleSignIn() async {
    final SupabaseSessionService? session = _session;
    if (session == null || !session.isConfigured) {
      _notify('Supabase is not configured in this build.');
      return;
    }
    final String? url = await session.startOAuth('google');
    if (!mounted || url == null) return;
    setState(() {
      _busy = true;
      _waitingGoogle = true;
      _error = null;
      _info = 'Finish the Google sign-in in your browser, then come back — '
          'this screen completes by itself.';
    });
    final bool opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _waitingGoogle = false;
        _error = 'Could not open a browser for Google sign-in.';
        _info = null;
      });
      return;
    }

    // The deep link listener set up in initState handles the redirect; here we
    // only need a timeout so the spinner cannot run forever.
    _oauthTimeout?.cancel();
    _oauthTimeout = Timer(const Duration(minutes: 3), () {
      if (!mounted || !_waitingGoogle) return;
      setState(() {
        _busy = false;
        _waitingGoogle = false;
        _error = 'Google sign-in timed out. Please try again.';
        _info = null;
      });
    });
  }

  Future<void> _finishOAuth(Uri redirect) async {
    final SupabaseSessionService? session = _session;
    if (session == null || !_waitingGoogle) return;
    final bool ok = await session.completeOAuth(redirect);
    if (!mounted) return;
    unawaited(_oauthSub?.cancel() ?? Future<void>.value());
    _oauthTimeout?.cancel();
    setState(() {
      _busy = false;
      _waitingGoogle = false;
      if (!ok) _error = session.lastError ?? 'Google sign-in failed.';
      _info = ok ? null : _info;
    });
    if (ok) _finish();
  }

  /// Small validation problems also pop a SnackBar, so the message is visible
  /// even when the field that caused it has scrolled out of view.
  void _notify(String message) {
    setState(() {
      _error = message;
      _info = null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _finish() {
    if (widget.onFinished != null) {
      widget.onFinished!();
    } else if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _submit() async {
    final SupabaseSessionService? session = _session;
    if (session == null) {
      setState(() => _error = 'Supabase is not configured in this build.');
      return;
    }
    final String email = _email.text.trim();
    if (!email.contains('@') || _password.text.length < 6) {
      _notify('Type a real email and a password of at least 6 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final bool ok = _mode == _Mode.signIn
        ? await session.signInWithPassword(
            email: email, password: _password.text)
        : await session.signUpWithPassword(
            email: email, password: _password.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _finish();
      return;
    }
    setState(() {
      if (session.pendingConfirmation) {
        _info = session.lastError;
        _mode = _Mode.signIn;
      } else {
        _error = session.lastError ?? 'Something went wrong. Please try again.';
      }
    });
  }

  Future<void> _resetPassword() async {
    final SupabaseSessionService? session = _session;
    final String email = _email.text.trim();
    if (session == null || !email.contains('@')) {
      setState(
          () => _error = 'Type your email first, then tap "Forgot password".');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final bool sent = await session.sendPasswordReset(email);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (sent) {
        _info = 'Reset link sent to $email. Open it, set a new password, then '
            'sign in here.';
      } else {
        _error = session.lastError ?? 'Could not send the reset mail.';
      }
    });
  }

  /// The free-quota sentence on the login screen, built from the live meters so
  /// it degrades honestly: unlimited, chained amounts, or no mention at all when
  /// an admin has closed the feature.
  String _quotaSentence({required bool bn, required TeacherServices services}) {
    final int scans = services.entitlement.freeScansPerDay;
    final int doubts = services.entitlement.freeDoubtsPerDay;
    final bool unlimitedScans = scans < 0;
    final bool unlimitedDoubts = doubts < 0;

    if (unlimitedScans && unlimitedDoubts) {
      return bn
          ? 'গেস্ট হিসেবেও সব স্ক্যান ও প্রশ্ন ফ্রি। পরে যখন খুশি অ্যাকাউন্ট খুলতে পারবেন।'
          : 'Guests get unlimited scans and questions for now. You can create an '
              'account whenever you like.';
    }

    final String scansText = unlimitedScans
        ? (bn ? 'আনলিমিটেড পাতা' : 'unlimited pages')
        : (bn ? '$scansটি পাতা/দিন' : '$scans pages/day');
    final String doubtsText = unlimitedDoubts
        ? (bn ? 'আনলিমিটেড প্রশ্ন' : 'unlimited questions')
        : (bn ? '$doubtsটি প্রশ্ন/দিন' : '$doubts questions/day');

    if (scans == 0 && doubts == 0) {
      return bn
          ? 'অ্যাকাউন্ট খুললে সব ফিচার পাবেন।'
          : 'Create an account to use the app.';
    }

    return bn
        ? 'গেস্ট হিসেবেও $scansText ও $doubtsText ফ্রি। পরে যখন খুশি অ্যাকাউন্ট খুলতে পারবেন।'
        : 'Guests also get $scansText and $doubtsText. You can create an account '
            'whenever you like.';
  }

  Future<void> _continueAsGuest() async {
    final SupabaseSessionService? session = _session;
    if (session != null && session.isConfigured && !session.isSignedIn) {
      await session.signInAnonymously();
    }
    if (!mounted) return;
    if (session != null && !session.isSignedIn) {
      // Guest sessions need the Anonymous provider; when it is off the student
      // can still browse the app, but AI needs an account.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Reading pages works, but the AI needs an account — tap Google or '
            'email to explain a page.',
          ),
        ),
      );
    }
    _finish();
  }

  Future<void> _signOut() async {
    await _session?.signOut();
    if (!mounted) return;
    setState(() {
      _password.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bool bn = services.isBangla;
    final SupabaseSessionService? session = services.supabase;
    final bool configured = session?.isConfigured ?? false;
    final bool signedIn = (session?.email ?? '').isNotEmpty;
    // Everything below is admin-controlled: the title/subtitle copy, whether
    // "continue as guest" exists at all, and the free-quota sentence, which used
    // to hardcode 3 and 2 and would have lied the moment a limit changed.
    final config = services.remoteConfig;
    final String titleCopy = config.authTitle;
    final String subtitleCopy = config.authSubtitle;
    final bool guestAllowed = config.guestLoginEnabled;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          titleCopy.isNotEmpty
              ? titleCopy
              : (bn ? 'আমার অ্যাকাউন্ট' : 'My account'),
        ),
        actions: <Widget>[
          if (widget.onFinished != null)
            TextButton(
              onPressed: _finish,
              child: Text(bn ? 'পরে' : 'Later'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: <Widget>[
          if (subtitleCopy.isNotEmpty) ...<Widget>[
            Text(
              subtitleCopy,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.5,
                color: AppColors.inkSoft,
              ),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: <Widget>[
              const MadamImage(pose: MadamPose.wave, height: 96, width: 96),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  bn
                      ? 'অ্যাকাউন্ট খুললে আপনার পড়া, প্ল্যান আর কেনা প্রিমিয়াম '
                          'সব ফোনেই থেকে যাবে — ফোন বদলালেও হারাবে না।'
                      : 'An account keeps your pages, your plan and your '
                          'purchase with you — even on a new phone.',
                  style: const TextStyle(
                      fontSize: 12.5, height: 1.5, color: AppColors.inkSoft),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (signedIn)
            _SignedInCard(
              email: session!.email!,
              isAnonymous: false,
              onSignOut: () => unawaited(_signOut()),
              bn: bn,
            )
          else ...<Widget>[
            if (!configured) ...<Widget>[
              _Note(
                color: AppColors.marigold,
                icon: Icons.cloud_off_rounded,
                text: bn
                    ? 'এই বিল্ডে Supabase সেট করা নেই, তাই সাইন ইন কাজ করবে না। '
                        'গেস্ট হিসেবে অ্যাপ ব্যবহার করতে পারবেন।'
                    : 'Supabase is not configured in this build, so signing in '
                        'will not work. You can still use the app as a guest.',
              ),
              const SizedBox(height: 16),
            ],
            OutlinedButton.icon(
              onPressed: _busy ? null : () => unawaited(_googleSignIn()),
              icon: _waitingGoogle
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.g_mobiledata_rounded, size: 28),
              label: Text(
                _waitingGoogle
                    ? (bn ? 'ব্রাউজারে সাইন ইন করুন…' : 'Waiting for Google…')
                    : (bn
                        ? 'Google দিয়ে চালিয়ে যান'
                        : 'Continue with Google'),
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                const Expanded(child: Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(bn ? 'অথবা ইমেল' : 'or use email',
                      style: const TextStyle(
                          fontSize: 11, color: AppColors.inkSoft)),
                ),
                const Expanded(child: Divider()),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<_Mode>(
              segments: <ButtonSegment<_Mode>>[
                ButtonSegment<_Mode>(
                  value: _Mode.signIn,
                  label: Text(bn ? 'সাইন ইন' : 'Sign in'),
                  icon: const Icon(Icons.login_rounded, size: 18),
                ),
                ButtonSegment<_Mode>(
                  value: _Mode.signUp,
                  label: Text(bn ? 'নতুন অ্যাকাউন্ট' : 'Sign up'),
                  icon: const Icon(Icons.person_add_alt_rounded, size: 18),
                ),
              ],
              selected: <_Mode>{_mode},
              onSelectionChanged: (Set<_Mode> next) {
                setState(() {
                  _mode = next.first;
                  _error = null;
                  _info = null;
                });
              },
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: bn ? 'ইমেল' : 'Email',
                prefixIcon: const Icon(Icons.mail_outline_rounded, size: 20),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: bn ? 'পাসওয়ার্ড' : 'Password',
                helperText: bn ? 'কমপক্ষে ৬ অক্ষর' : 'At least 6 characters',
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
                border: const OutlineInputBorder(),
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
            if (_info != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _info!,
                style: const TextStyle(color: AppColors.mint, fontSize: 12.5),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => unawaited(_submit()),
              child: Text(
                _busy
                    ? (bn ? 'একটু অপেক্ষা করুন…' : 'Please wait…')
                    : _mode == _Mode.signIn
                        ? (bn ? 'সাইন ইন করুন' : 'Sign in')
                        : (bn ? 'অ্যাকাউন্ট খুলুন' : 'Create account'),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: _busy ? null : () => unawaited(_resetPassword()),
                child: Text(bn ? 'পাসওয়ার্ড ভুলে গেছি' : 'Forgot password?'),
              ),
            ),
            if (guestAllowed) ...<Widget>[
              const Divider(height: 28),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => unawaited(_continueAsGuest()),
                icon: const Icon(Icons.person_outline_rounded),
                label: Text(
                  bn ? 'গেস্ট হিসেবে চালিয়ে যান' : 'Continue as guest',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _quotaSentence(bn: bn, services: services),
                style: const TextStyle(
                    fontSize: 11, height: 1.5, color: AppColors.inkSoft),
              ),
            ],
          ],
          const SizedBox(height: 20),
          _Note(
            color: AppColors.indigo,
            icon: Icons.security_rounded,
            text: bn
                ? 'পাসওয়ার্ড Supabase-এ এনক্রিপ্ট হয়ে যায়; অ্যাপ আপনার পাসওয়ার্ড '
                    'কোথাও সেভ করে না। প্ল্যান ও ব্যবহার সার্ভারে থাকায় APK patch '
                    'করেও ফ্রি এআই কল বানানো যায় না।'
                : 'Passwords are hashed by Supabase; the app never stores them. '
                    'Plans and usage live on the server, so a patched APK cannot '
                    'mint free AI calls.',
          ),
        ],
      ),
    );
  }
}

class _SignedInCard extends StatelessWidget {
  const _SignedInCard({
    required this.email,
    required this.isAnonymous,
    required this.onSignOut,
    required this.bn,
  });

  final String email;
  final bool isAnonymous;
  final VoidCallback onSignOut;
  final bool bn;

  @override
  Widget build(BuildContext context) {
    return Container(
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
              const Icon(Icons.verified_user_rounded, color: AppColors.mint),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isAnonymous ? (bn ? 'গেস্ট' : 'Guest') : email,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            bn
                ? 'এই অ্যাকাউন্টেই আপনার পাতা, প্ল্যান আর ব্যবহার জমা হচ্ছে।'
                : 'Your pages, plan and usage are being saved to this account.',
            style: const TextStyle(fontSize: 11.5, color: AppColors.inkSoft),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: Text(bn ? 'সাইন আউট' : 'Sign out'),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({
    required this.color,
    required this.icon,
    required this.text,
  });

  final Color color;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                  fontSize: 11.5, height: 1.5, color: AppColors.inkSoft),
            ),
          ),
        ],
      ),
    );
  }
}
