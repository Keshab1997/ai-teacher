import 'dart:async';
import 'dart:math';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../app_config.dart';

/// Why a Supabase sign-in did not happen.
class SupabaseSessionException implements Exception {
  const SupabaseSessionException(this.code, this.message);

  /// Machine-readable code: `anonymous_disabled`, `invalid_credentials`,
  /// `not_configured`, `network`, `bad_response`…
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// A signed-in Supabase session (JWT + refresh token). Anonymous sessions are
/// first-class here: the app creates one on first launch so the `explain` Edge
/// Function knows *who* is spending the AI tokens, which is what makes the free
/// meter and the subscription check server-side and patch-proof.
class SupabaseSession {
  const SupabaseSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
    required this.userId,
    this.email,
    this.isAnonymous = false,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;
  final String userId;
  final String? email;
  final bool isAnonymous;

  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));

  Map<String, dynamic> toJson() => <String, dynamic>{
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'expires_at': expiresAt.toUtc().toIso8601String(),
        'user_id': userId,
        'email': email,
        'is_anonymous': isAnonymous,
      };

  static SupabaseSession? fromJson(Map<String, dynamic> json) {
    final String token = '${json['access_token'] ?? ''}';
    final String refresh = '${json['refresh_token'] ?? ''}';
    if (token.isEmpty || refresh.isEmpty) return null;
    final DateTime expires =
        DateTime.tryParse('${json['expires_at'] ?? ''}')?.toLocal() ??
            DateTime.now().add(const Duration(minutes: 50));
    final String? email = json['email'] as String?;
    return SupabaseSession(
      accessToken: token,
      refreshToken: refresh,
      expiresAt: expires,
      userId: '${json['user_id'] ?? ''}',
      email: email,
      isAnonymous: json['is_anonymous'] == true,
    );
  }
}

/// Signs in to Supabase (anonymously or with email + password), keeps the JWT
/// fresh and hands it to whoever needs it. Nothing here is a secret: the token
/// only proves *which* student is calling, the server decides what they may do.
class SupabaseSessionService extends ChangeNotifier {
  SupabaseSessionService({
    http.Client? client,
    String? supabaseUrl,
    String? anonKey,
    SharedPreferences? prefs,
  })  : _client = client ?? http.Client(),
        _url = (supabaseUrl ?? AppConfig.supabaseUrl).trim(),
        _anonKey = (anonKey ?? AppConfig.supabaseAnonKey).trim(),
        _prefs = prefs;

  static const String _prefsKey = 'ai_teacher_supabase_session_v1';

  final http.Client _client;
  final String _url;
  final String _anonKey;
  final SharedPreferences? _prefs;

  SupabaseSession? _session;
  bool _busy = false;
  bool _closingAccount = false;
  int _authEpoch = 0;
  bool get closingAccount => _closingAccount;
  static const _cleanupKey = 'ai_teacher_pending_account_cleanup_v1';
  static const _cleanupNoticeKey = 'ai_teacher_account_cleanup_recovered_v1';
  bool get cleanupRecoveryNotice => _prefs?.getBool(_cleanupNoticeKey) ?? false;
  Future<void> dismissCleanupNotice() async {
    await _prefs?.remove(_cleanupNoticeKey);
    notifyListeners();
  }

  String? get pendingCleanupOwner => _prefs?.getString(_cleanupKey);

  String? _lastError;
  bool _pendingConfirmation = false;

  SupabaseSession? get session => _session;
  String? get accessToken => _session?.accessToken;
  String? get userId => _session?.userId;
  String? get email => _session?.email;
  bool get isSignedIn => _session != null;
  bool get isAnonymous => _session?.isAnonymous ?? true;
  bool get isConfigured => _url.isNotEmpty && _anonKey.isNotEmpty;

  /// Project base URL (no trailing slash) — used by the key-pool client.
  String get supabaseUrl => _url;

  /// Public anon/publishable key. Safe to ship; RLS is what protects data.
  String get anonKey => _anonKey;
  bool get isBusy => _busy;
  String? get lastError => _lastError;

  /// True after a sign-up that still needs the email confirmation link.
  bool get pendingConfirmation => _pendingConfirmation;

  static Future<SupabaseSessionService> init({
    SharedPreferences? prefs,
    http.Client? client,
    String? supabaseUrl,
    String? anonKey,
  }) async {
    final SharedPreferences resolved =
        prefs ?? await SharedPreferences.getInstance();
    final SupabaseSessionService service = SupabaseSessionService(
      prefs: resolved,
      client: client,
      supabaseUrl: supabaseUrl,
      anonKey: anonKey,
    );
    service._restore();
    return service;
  }

  void _restore() {
    final String? raw = _prefs?.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return;
    try {
      _session = SupabaseSession.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (error) {
      debugPrint('SupabaseSessionService: bad cached session ($error)');
    }
  }

  Future<void> _sessionWrites = Future<void>.value();
  Future<void> _persist() async {
    final current = _session;
    final epoch = _authEpoch;
    final write = _sessionWrites.then((_) async {
      if (epoch != _authEpoch || _prefs == null) return;
      final ok = current == null
          ? await _prefs.remove(_prefsKey)
          : await _prefs.setString(_prefsKey, jsonEncode(current.toJson()));
      if (!ok) throw StateError('Session storage update failed');
    });
    _sessionWrites = write.catchError((Object _) {});
    await write;
    notifyListeners();
  }

  Map<String, String> get _headers => <String, String>{
        'apikey': _anonKey,
        'Content-Type': 'application/json',
      };

  SupabaseSession _sessionFromJson(Map<String, dynamic> json) {
    final int expiresIn = int.tryParse('${json['expires_in'] ?? 3600}') ?? 3600;
    final Map<String, dynamic>? user = json['user'] as Map<String, dynamic>?;
    return SupabaseSession(
      accessToken: '${json['access_token'] ?? ''}',
      refreshToken: '${json['refresh_token'] ?? ''}',
      expiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
      userId: '${user?['id'] ?? ''}',
      email: user?['email'] as String?,
      isAnonymous: user?['is_anonymous'] == true ||
          (user?['email'] == null && user?['phone'] == null),
    );
  }

  SupabaseSessionException _errorFrom(http.Response response) {
    String code = 'http_${response.statusCode}';
    String message = response.body.trim();
    try {
      final dynamic decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) {
        code = '${decoded['error_code'] ?? decoded['error'] ?? code}';
        message =
            '${decoded['msg'] ?? decoded['error_description'] ?? decoded['message'] ?? message}';
      }
    } catch (_) {
      // keep the raw body as the message
    }
    if (code.contains('anonymous_provider_disabled')) {
      return const SupabaseSessionException(
        'anonymous_disabled',
        'Anonymous sign-ins are disabled in the Supabase project. Turn on '
            'Authentication → Sign In / Providers → Anonymous sign-ins.',
      );
    }
    if (code == 'invalid_grant' ||
        message.toLowerCase().contains('invalid login')) {
      return const SupabaseSessionException(
        'invalid_credentials',
        'Wrong email or password.',
      );
    }
    return SupabaseSessionException(code, message);
  }

  Future<SupabaseSession> _postToken(
    String path,
    Map<String, dynamic> body,
  ) async {
    final epoch = _authEpoch;
    if (_closingAccount || pendingCleanupOwner != null) {
      throw const SupabaseSessionException(
          'account_busy', 'Account cleanup in progress.');
    }
    if (!isConfigured) {
      throw const SupabaseSessionException(
        'not_configured',
        'SUPABASE_URL and SUPABASE_ANON_KEY are missing from this build.',
      );
    }
    late final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$_url/auth/v1/$path'),
            headers: _headers,
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw SupabaseSessionException('network', 'Network error: $error');
    }
    if (response.statusCode >= 400) {
      throw _errorFrom(response);
    }
    final Map<String, dynamic> json =
        jsonDecode(response.body) as Map<String, dynamic>;
    final SupabaseSession session = _sessionFromJson(json);
    if (session.accessToken.isEmpty) {
      // Sign-up with email confirmation on: the account exists, but GoTrue
      // returns the user without a session until the link is clicked.
      if (json['user'] != null) {
        throw const SupabaseSessionException(
          'confirm_email',
          'Account created. Open the confirmation email and click the link, '
              'then sign in here.',
        );
      }
      throw const SupabaseSessionException(
        'bad_response',
        'Supabase returned no access token.',
      );
    }
    if (_closingAccount || epoch != _authEpoch) {
      throw const SupabaseSessionException(
          'account_changed', 'Account changed. Try again.');
    }
    _session = session;
    _lastError = null;
    await _persist();
    return session;
  }

  /// Signs in anonymously (the normal student path — no form, no friction).
  Future<bool> signInAnonymously() async {
    if (!isConfigured) return false;
    _busy = true;
    notifyListeners();
    try {
      await _postToken('signup', const <String, dynamic>{});
      _pendingConfirmation = false;
      return true;
    } on SupabaseSessionException catch (error) {
      _pendingConfirmation = false;
      _lastError = error.message;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Email + password: used by the admin console and by students who want their
  /// pages on more than one device.
  Future<bool> signInWithPassword({
    required String email,
    required String password,
  }) async {
    _busy = true;
    notifyListeners();
    try {
      await _postToken(
        'token?grant_type=password',
        <String, dynamic>{'email': email.trim(), 'password': password},
      );
      return true;
    } on SupabaseSessionException catch (error) {
      _lastError = error.message;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Creates a real account (used by the admin screen once).
  Future<bool> signUpWithPassword({
    required String email,
    required String password,
  }) async {
    _busy = true;
    notifyListeners();
    try {
      await _postToken(
        'signup',
        <String, dynamic>{'email': email.trim(), 'password': password},
      );
      _pendingConfirmation = false;
      return true;
    } on SupabaseSessionException catch (error) {
      _pendingConfirmation = error.code == 'confirm_email';
      _lastError = error.message;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Where the browser hands the OAuth code back to us. Must also be listed in
  /// Supabase → Authentication → URL configuration → Redirect URLs.
  static const String oauthRedirect =
      'com.keshabstudios.aiteacher://login-callback';

  String? _codeVerifier;

  /// True once [startGoogleSignIn] has opened the browser and we are waiting
  /// for the deep link with the auth code.
  bool get isWaitingForOAuth => _codeVerifier != null;

  /// Google / any OAuth provider, PKCE flow:
  ///   1. build verifier + S256 challenge,
  ///   2. open `<project>/auth/v1/authorize?provider=google…` in the browser,
  ///   3. Supabase redirects to [oauthRedirect] with `?code=…`,
  ///   4. [completeOAuth] swaps that code for a session.
  ///
  /// Step 1-2 run here; step 3 is the OS handing the link back to the app
  /// (`app_links`); step 4 is [completeOAuth]. Returns the URL that was opened
  /// so the caller can show it, or null when the build has no provider.
  Future<String?> startOAuth(String provider) async {
    if (_closingAccount || pendingCleanupOwner != null) return null;
    if (!isConfigured) {
      _lastError = 'SUPABASE_URL and SUPABASE_ANON_KEY are missing.';
      notifyListeners();
      return null;
    }
    final Random random = Random.secure();
    final String verifier = base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final String challenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    _codeVerifier = verifier;
    _lastError = null;
    notifyListeners();
    return '$_url/auth/v1/authorize'
        '?provider=$provider'
        '&redirect_to=${Uri.encodeComponent(oauthRedirect)}'
        '&code_challenge=$challenge'
        '&code_challenge_method=s256';
  }

  /// Exchanges the `code` from the redirect for a real session.
  Future<bool> completeOAuth(Uri redirect) async {
    if (_closingAccount || pendingCleanupOwner != null) return false;
    final epoch = _authEpoch;
    final String? code = redirect.queryParameters['code'];
    final String? verifier = _codeVerifier;
    final String? providerError =
        redirect.queryParameters['error_description'] ??
            redirect.queryParameters['error'];
    if (providerError != null && providerError.isNotEmpty) {
      _codeVerifier = null;
      _lastError = _friendlyOAuthError(providerError);
      notifyListeners();
      return false;
    }
    if (code == null || code.isEmpty || verifier == null) {
      _lastError = 'The sign-in link came back without a code. Try again.';
      notifyListeners();
      return false;
    }
    _busy = true;
    notifyListeners();
    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_url/auth/v1/token?grant_type=pkce'),
            headers: _headers,
            body: jsonEncode(<String, dynamic>{
              'auth_code': code,
              'code_verifier': verifier,
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (response.statusCode >= 400) {
        _lastError = _friendlyOAuthError(_errorFrom(response).message);
        _codeVerifier = null;
        return false;
      }
      _codeVerifier = null;
      if (_closingAccount || epoch != _authEpoch) return false;
      _session = _sessionFromJson(
        jsonDecode(response.body) as Map<String, dynamic>,
      );
      await _persist();
      return true;
    } catch (error) {
      _lastError = 'Network error: $error';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  static String _friendlyOAuthError(String raw) {
    if (raw.contains('provider is not enabled') ||
        raw.contains('Unsupported provider')) {
      return 'Google sign-in is not switched on for this project yet. Add the '
          'Google client ID + secret in Supabase → Authentication → Providers.';
    }
    return raw;
  }

  /// Signs in with tokens handed over by the email-verification page
  /// (`…://login-callback?verified=1&access_token=…&refresh_token=…`), so a
  /// student who just confirmed their mail is already signed in when the app
  /// opens. The user row is fetched once to learn the id and email.
  Future<bool> signInWithTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    if (accessToken.isEmpty ||
        !isConfigured ||
        _closingAccount ||
        pendingCleanupOwner != null) {
      return false;
    }
    final epoch = _authEpoch;
    _busy = true;
    notifyListeners();
    try {
      final http.Response response = await _client.get(
        Uri.parse('$_url/auth/v1/user'),
        headers: <String, String>{
          'apikey': _anonKey,
          'Authorization': 'Bearer $accessToken',
        },
      ).timeout(const Duration(seconds: 15));
      if (response.statusCode >= 400) {
        _lastError = _errorFrom(response).message;
        return false;
      }
      final Map<String, dynamic> user =
          jsonDecode(response.body) as Map<String, dynamic>;
      if (_closingAccount || epoch != _authEpoch) return false;
      _session = SupabaseSession(
        accessToken: accessToken,
        refreshToken: refreshToken.isEmpty ? accessToken : refreshToken,
        expiresAt: DateTime.now().add(const Duration(minutes: 55)),
        userId: '${user['id'] ?? ''}',
        email: user['email'] as String?,
        isAnonymous: user['is_anonymous'] == true,
      );
      await _persist();
      return true;
    } catch (error) {
      _lastError = 'Network error: $error';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Sends the "reset your password" mail (`/auth/v1/recover`). Always returns
  /// true-ish on the server side to avoid leaking which emails exist; we simply
  /// report whether the call went through.
  Future<bool> sendPasswordReset(String email) async {
    if (!isConfigured) {
      _lastError = 'SUPABASE_URL and SUPABASE_ANON_KEY are missing.';
      return false;
    }
    _busy = true;
    notifyListeners();
    try {
      final http.Response response = await _client
          .post(
            Uri.parse('$_url/auth/v1/recover'),
            headers: _headers,
            body: jsonEncode(<String, dynamic>{'email': email.trim()}),
          )
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 400) {
        _lastError = _errorFrom(response).message;
        return false;
      }
      return true;
    } catch (error) {
      _lastError = 'Network error: $error';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<bool> _refresh() async {
    final SupabaseSession? current = _session;
    final epoch = _authEpoch;
    if (current == null) return false;
    try {
      await _postToken(
        'token?grant_type=refresh_token',
        <String, dynamic>{'refresh_token': current.refreshToken},
      );
      return true;
    } on SupabaseSessionException catch (error) {
      _lastError = error.message;
      // A dead refresh token means the session is gone; start over next time.
      if (!_closingAccount &&
          epoch == _authEpoch &&
          (error.code == 'invalid_grant' || error.code == 'http_400')) {
        _session = null;
        await _persist();
      }
      return false;
    }
  }

  /// Makes sure there is a usable JWT before a server call. Returns `false` when
  /// the app has to run without one (no Supabase build, or anonymous disabled).
  Future<bool> ensureSession() async {
    if (_closingAccount || pendingCleanupOwner != null || !isConfigured) {
      return false;
    }
    final SupabaseSession? current = _session;
    if (current == null) return signInAnonymously();
    if (!current.isExpired) return true;
    final epoch = _authEpoch;
    if (await _refresh()) return true;
    if (_closingAccount || epoch != _authEpoch || pendingCleanupOwner != null) {
      return false;
    }
    // Refresh failed and the session was dropped → try a fresh anonymous one.
    return _session == null ? signInAnonymously() : false;
  }

  /// Test / screenshot helper: adopt a session without a network round-trip.
  @visibleForTesting
  void adoptSession(SupabaseSession session, {bool persist = false}) {
    _session = session;
    _lastError = null;
    if (persist) unawaited(_persist());
    notifyListeners();
  }

  /// Holds identity stable across server deletion and exact-owner local purge.
  /// No credentials or user ID from a form are accepted by the deletion RPC.
  Future<void> closeAccount(
      {required String expectedOwner,
      required bool deleteCloud,
      required Future<void> Function() pause,
      required Future<void> Function() purge,
      required void Function() resume}) async {
    if (_closingAccount || userId != expectedOwner || _busy) {
      throw StateError('Account changed or busy');
    }
    if (deleteCloud && (!await ensureSession() || userId != expectedOwner)) {
      throw StateError('Sign in again before continuing');
    }
    final jwt = accessToken!;
    _closingAccount = true;
    _authEpoch++;
    _codeVerifier = null;
    notifyListeners();
    bool closed = false;
    try {
      await pause();
      // Queue local cleanup before irreversible server work. A crash/unknown
      // response can require the user to retry cloud deletion after sign-in,
      // but must not resurrect this device's previously confirmed purge.
      if (_prefs != null &&
          !await _prefs.setString(_cleanupKey, expectedOwner)) {
        throw StateError('Local cleanup could not be queued');
      }
      if (deleteCloud) {
        final response = await _client
            .post(Uri.parse('$_url/rest/v1/rpc/delete_own_account'),
                headers: {
                  'apikey': _anonKey,
                  'Authorization': 'Bearer $jwt',
                  'Content-Type': 'application/json'
                },
                body: '{}')
            .timeout(const Duration(seconds: 25));
        if (response.statusCode != 200 && response.statusCode != 204) {
          throw StateError(
              'Account deletion was not confirmed. Sign in and retry.');
        }
      }
      closed = true;
      _session = null;
      _lastError = null;
      await _persist();
      await purge();
      await _prefs?.remove(_cleanupKey);
      if (!deleteCloud) {
        unawaited(_client.post(Uri.parse('$_url/auth/v1/logout'), headers: {
          'apikey': _anonKey,
          'Authorization': 'Bearer $jwt'
        }).catchError((Object _) => http.Response('', 200)));
      }
    } finally {
      if (closed && _session != null) {
        _session = null;
        await _persist();
      }
      _closingAccount = false;
      if (!closed) {
        await _prefs?.remove(_cleanupKey);
        resume();
      }
      notifyListeners();
    }
  }

  Future<void> finishPendingCleanup(
      Future<void> Function(String owner) purge) async {
    final owner = pendingCleanupOwner;
    if (owner == null || _closingAccount) return;
    _closingAccount = true;
    _authEpoch++;
    try {
      if (userId == owner) {
        _session = null;
        await _persist();
      }
      await purge(owner);
      if (_prefs != null && !await _prefs.setBool(_cleanupNoticeKey, true)) {
        throw StateError('Could not save cleanup status');
      }
      await _prefs?.remove(_cleanupKey);
    } finally {
      _closingAccount = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    if (_closingAccount) throw StateError('Account cleanup in progress');
    _authEpoch++;
    _codeVerifier = null;
    if (isConfigured && accessToken != null) {
      // Best effort: revoke server-side, ignore failures (offline is normal).
      unawaited(
        _client.post(
          Uri.parse('$_url/auth/v1/logout'),
          headers: <String, String>{
            'apikey': _anonKey,
            'Authorization': 'Bearer $accessToken',
          },
        ).catchError((Object _) => http.Response('', 200)),
      );
    }
    _session = null;
    _lastError = null;
    await _persist();
  }
}
