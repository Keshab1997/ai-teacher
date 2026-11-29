import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/oauth_links.dart';
import '../services/supabase_session.dart';
import '../services/teacher_services.dart';
import '../services/teacher_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/account_data_actions.dart';
import '../widgets/madam_art.dart';
import '../widgets/study_surfaces.dart';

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

  /// The email form starts folded: the one-tap guest button is the main door.
  bool _showEmailForm = false;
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
            email: email,
            password: _password.text,
          )
        : await session.signUpWithPassword(
            email: email,
            password: _password.text,
          );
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
        () => _error = 'Type your email first, then tap "Forgot password".',
      );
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
  String _quotaSentence({
    required TeacherStrings strings,
    required TeacherServices services,
  }) {
    final int scans = services.entitlement.freeScansPerDay;
    final int doubts = services.entitlement.freeDoubtsPerDay;
    final bool unlimitedScans = scans < 0;
    final bool unlimitedDoubts = doubts < 0;

    if (unlimitedScans && unlimitedDoubts) {
      return strings.quotaUnlimitedAll;
    }

    final String scansText = unlimitedScans
        ? strings.quotaUnlimitedScans
        : strings.pluralScans(scans);
    final String doubtsText = unlimitedDoubts
        ? strings.quotaUnlimitedDoubts
        : strings.pluralDoubts(doubts);

    if (scans == 0 && doubts == 0) {
      return strings.quotaNothingFree;
    }

    return strings.quotaBoth(scansText, doubtsText);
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
    await showAccountSignOut(context);
    if (mounted) setState(() => _password.clear());
  }

  @override
  Widget build(BuildContext context) {
    final services = TeacherScope.of(context);
    final bool bn = services.isBangla;
    final SupabaseSessionService? session = services.supabase;
    final bool configured = session?.isConfigured ?? false;
    final bool signedIn = (session?.email ?? '').isNotEmpty;
    final config = services.remoteConfig;
    final String titleCopy = config.authTitle;
    final String subtitleCopy = config.authSubtitle;
    final bool guestAllowed = config.guestLoginEnabled;
    final TeacherStrings strings = services.strings;
    final String quotaSentence =
        _quotaSentence(strings: strings, services: services);
    final bool guestPossible = guestAllowed;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(titleCopy.isNotEmpty ? titleCopy : strings.welcome),
        actions: <Widget>[
          if (widget.onFinished != null)
            TextButton(
              onPressed: _finish,
              child: Text(strings.later),
            ),
        ],
      ),
      body: StudyPageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: <Widget>[
            // ── Editorial Welcome Hero with Madam Namaskar ────────────────
            StudyHeroBanner(
              padding: const EdgeInsets.all(18),
              badge:
                  bn ? 'দীপা সরকার · AI শিক্ষিকা' : 'DEEPA SARKAR · AI TEACHER',
              badgeIcon: Icons.auto_awesome_rounded,
              title:
                  subtitleCopy.isNotEmpty ? subtitleCopy : strings.madamWaiting,
              subtitle: bn
                  ? 'বইয়ের পাতা তুলুন, বাংলায় বুঝে নিন'
                  : 'Snap a textbook page, understand it in seconds',
              bottom: const Center(
                child: _NamaskarAvatar(),
              ),
            ),
            const SizedBox(height: 16),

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
                  color: AppColors.marigoldDeep,
                  icon: Icons.cloud_off_rounded,
                  text: bn
                      ? 'এই বিল্ডে Supabase সেট করা নেই, তাই সাইন ইন কাজ করবে না। '
                          'গেস্ট হিসেবে অ্যাপ ব্যবহার করতে পারবেন।'
                      : 'Supabase is not configured in this build, so signing in '
                          'will not work. You can still use the app as a guest.',
                ),
                const SizedBox(height: 14),
              ],
              StudySurfaceCard(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // ── Door 1: one-tap guest entry ──────────────────────
                    if (guestPossible) ...<Widget>[
                      FilledButton.icon(
                        onPressed:
                            _busy ? null : () => unawaited(_continueAsGuest()),
                        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
                        label: Text(
                          strings.startNoLogin,
                          style: const TextStyle(fontSize: 15.5),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.indigo,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(54),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: Text(
                          quotaSentence,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // ── Door 2: existing account / Google & Email form ───
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () =>
                              setState(() => _showEmailForm = !_showEmailForm),
                      icon: Icon(
                        _showEmailForm
                            ? Icons.expand_less_rounded
                            : Icons.login_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _showEmailForm
                            ? strings.hideEmail
                            : strings.alreadyHaveAccount,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                    ),

                    AnimatedCrossFade(
                      firstChild:
                          const SizedBox(width: double.infinity, height: 0),
                      secondChild: _emailForm(
                        context,
                        services: services,
                        configured: configured,
                      ),
                      crossFadeState: (_showEmailForm || !guestPossible)
                          ? CrossFadeState.showSecond
                          : CrossFadeState.showFirst,
                      duration: const Duration(milliseconds: 180),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            _Note(
              color: AppColors.mint,
              icon: Icons.cloud_done_rounded,
              text: strings.accountKeepsData,
            ),
          ],
        ),
      ),
    );
  }

  /// The email/password block, kept out of the first screenful on purpose:
  /// most students start as a guest and only sign up when they want their work
  /// to follow them.
  Widget _emailForm(
    BuildContext context, {
    required TeacherServices services,
    required bool configured,
  }) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => unawaited(_googleSignIn()),
          icon: _waitingGoogle
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.g_mobiledata_rounded, size: 26),
          label: Text(services.strings.continueWithGoogle),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: <Widget>[
            const Expanded(child: Divider()),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                services.strings.orEmail,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            const Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const <String>[AutofillHints.email],
          decoration: InputDecoration(
            labelText: services.strings.email,
            prefixIcon: const Icon(Icons.alternate_email_rounded, size: 20),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _password,
          obscureText: true,
          autofillHints: const <String>[AutofillHints.password],
          decoration: InputDecoration(
            labelText: services.strings.password,
            helperText: services.strings.passwordHelper,
            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
          ),
          onSubmitted: (_) => unawaited(_submit()),
        ),
        if (_error != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _error!,
            style: TextStyle(
              color: cs.error,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (_info != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _info!,
            style: const TextStyle(
              color: AppColors.mint,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        const SizedBox(height: 14),
        FilledButton(
          onPressed: _busy ? null : () => unawaited(_submit()),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.indigo,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Text(
            _busy
                ? services.strings.pleaseWait
                : _mode == _Mode.signIn
                    ? services.strings.signInVerb
                    : services.strings.createAccount,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          children: <Widget>[
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                        _mode =
                            _mode == _Mode.signIn ? _Mode.signUp : _Mode.signIn;
                        _error = null;
                      }),
              child: Text(
                _mode == _Mode.signIn
                    ? services.strings.newAccount
                    : services.strings.signInLink,
                style: const TextStyle(fontSize: 12),
              ),
            ),
            TextButton(
              onPressed: _busy ? null : () => unawaited(_resetPassword()),
              child: Text(
                services.strings.forgotPassword,
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The greeting portrait, cropped to shoulders and masked into a circle.
class _NamaskarAvatar extends StatelessWidget {
  const _NamaskarAvatar();

  static const double _size = 112;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.8),
          width: 2.5,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: const MadamImage(
        pose: MadamPose.namaskar,
        width: _size,
        height: _size,
        fit: BoxFit.cover,
        alignment: Alignment(0, -0.25),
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
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return StudySurfaceCard(
      accentColor: AppColors.mint,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const StudyIconBadge(
                icon: Icons.verified_user_rounded,
                color: AppColors.mint,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      isAnonymous
                          ? TeacherScope.of(context).strings.guest
                          : email,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      bn
                          ? 'এই অ্যাকাউন্টেই আপনার পাতা, প্ল্যান আর ব্যবহার জমা হচ্ছে।'
                          : 'Your pages, plan and usage are being saved to this account.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: Text(TeacherScope.of(context).strings.signOut),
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
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return StudySurfaceCard(
      accentColor: color,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          StudyIconBadge(
            icon: icon,
            color: color,
            size: 36,
            iconSize: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.45,
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
