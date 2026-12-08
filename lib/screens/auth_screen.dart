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

  /// Password starts masked; the eye icon reveals it so a student can check
  /// what they typed before submitting.
  bool _obscurePassword = true;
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
        _info = TeacherScope.of(context).strings.infoVerified;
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
      _notify(TeacherScope.of(context).strings.errNotConfigured);
      return;
    }
    final String? url = await session.startOAuth('google');
    if (!mounted || url == null) return;
    final TeacherStrings strings = TeacherScope.of(context).strings;
    setState(() {
      _busy = true;
      _waitingGoogle = true;
      _error = null;
      _info = strings.infoGoogleWait;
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
        _error = strings.errBrowser;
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
        _error = strings.errGoogleTimeout;
        _info = null;
      });
    });
  }

  Future<void> _finishOAuth(Uri redirect) async {
    final SupabaseSessionService? session = _session;
    if (session == null || !_waitingGoogle) return;
    final bool ok = await session.completeOAuth(redirect);
    if (!mounted) return;
    final TeacherStrings strings = TeacherScope.of(context).strings;
    unawaited(_oauthSub?.cancel() ?? Future<void>.value());
    _oauthTimeout?.cancel();
    setState(() {
      _busy = false;
      _waitingGoogle = false;
      if (!ok) _error = session.lastError ?? strings.errGoogleFailed;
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

  /// The one place that decides whether the email form may be submitted.
  String? _formProblem() {
    final String email = _email.text.trim();
    if (!email.contains('@') || _password.text.length < 6) {
      return TeacherScope.of(context).strings.errInvalidForm;
    }
    return null;
  }

  /// Supabase/auth errors arrive in English. On a Bangla screen we swap the
  /// ones a student can actually act on for Bangla sentences; anything
  /// unrecognised is passed through with the server's wording kept intact.
  String _sessionMessage(String? raw, TeacherStrings strings) {
    final String message = (raw ?? '').trim();
    if (message.isEmpty) return strings.errGeneric;
    if (!strings.isBangla) return message;
    final String lower = message.toLowerCase();
    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid_credentials')) {
      return strings.errWrongPassword;
    }
    if (lower.contains('email not confirmed')) {
      return strings.errEmailNotConfirmed;
    }
    if (lower.contains('already registered') ||
        lower.contains('already been registered')) {
      return strings.errEmailTaken;
    }
    if (lower.contains('network') ||
        lower.contains('failed host lookup') ||
        lower.contains('socketexception') ||
        lower.contains('timeout')) {
      return strings.errNetwork;
    }
    if (lower.contains('rate limit') || lower.contains('too many')) {
      return strings.errRateLimit;
    }
    return message;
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
    final TeacherStrings strings = TeacherScope.of(context).strings;
    final String? formProblem = _formProblem();
    if (formProblem != null) {
      _notify(formProblem);
      return;
    }
    if (session == null) {
      setState(() => _error = strings.errNotConfigured);
      return;
    }
    final String email = _email.text.trim();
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
        _error = _sessionMessage(session.lastError, strings);
      }
    });
  }

  Future<void> _resetPassword() async {
    final SupabaseSessionService? session = _session;
    final TeacherStrings strings = TeacherScope.of(context).strings;
    final String email = _email.text.trim();
    if (session == null || !email.contains('@')) {
      setState(() => _error = TeacherScope.of(context).strings.errForgotEmail);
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
        _info = strings.infoResetSent.replaceAll('{email}', email);
      } else {
        _error = _sessionMessage(session.lastError, strings);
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
    final TeacherStrings strings = TeacherScope.of(context).strings;
    final SupabaseSessionService? session = _session;
    if (session != null && session.isConfigured && !session.isSignedIn) {
      await session.signInAnonymously();
    }
    if (!mounted) return;
    if (session != null && !session.isSignedIn) {
      // Guest sessions need the Anonymous provider; when it is off the student
      // can still browse the app, but AI needs an account.
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.infoGuestNoAi)),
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
        title: Text(titleCopy.isNotEmpty ? titleCopy : strings.loginTitle),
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
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              badge: bn ? 'দীপা সরকার · AI শিক্ষিকা' : 'DEEPA · AI TEACHER',
              badgeIcon: Icons.auto_awesome_rounded,
              title:
                  subtitleCopy.isNotEmpty ? subtitleCopy : strings.madamWaiting,
              subtitle: bn ? null : 'Snap a page, understand it fast',
              trailing: const _NamaskarAvatar(compact: true),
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
                    // ── Door 1: sign in — Google first, email below ───────
                    // The form is open by default: this is the sign-in page, so
                    // Google and the email fields are the first thing a student
                    // sees. The guest door sits below as a quiet outlined button.
                    _emailForm(
                      context,
                      services: services,
                      configured: configured,
                    ),
                    if (guestPossible) ...<Widget>[
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          const Expanded(child: Divider()),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Text(
                              strings.orContinueGuest,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed:
                            _busy ? null : () => unawaited(_continueAsGuest()),
                        icon: const Icon(Icons.explore_rounded, size: 18),
                        label: Text(strings.guestLink),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: cs.onSurface,
                          minimumSize: const Size.fromHeight(46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Center(
                        child: Text(
                          quotaSentence,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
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

  /// Google + the email/password block. Open by default — this is a sign-in
  /// page — with the guest door rendered below it by [build].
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
          obscureText: _obscurePassword,
          autofillHints: const <String>[AutofillHints.password],
          decoration: InputDecoration(
            labelText: services.strings.password,
            helperText: services.strings.passwordHelper,
            prefixIcon: const Icon(Icons.lock_outline_rounded, size: 20),
            suffixIcon: IconButton(
              tooltip: services.strings.showPassword,
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
              ),
            ),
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
  const _NamaskarAvatar({this.compact = false});

  static const double _size = 112;

  /// `true` = the small side avatar used on the sign-in page, so the form
  /// starts above the fold; `false` = the full greeting portrait.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final double size = compact ? 76 : _size;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.16),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.8),
          width: compact ? 2 : 2.5,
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
      child: MadamImage(
        pose: MadamPose.namaskar,
        width: size,
        height: size,
        fit: BoxFit.cover,
        alignment: const Alignment(0, -0.25),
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
