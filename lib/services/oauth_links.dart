import 'package:app_links/app_links.dart';

import 'supabase_session.dart';

/// Wraps `app_links` so the OAuth code from the browser lands back in the app.
///
/// The Android manifest routes `com.keshabstudios.aiteacher://login-callback`
/// to the activity; this class turns the resulting URIs into a simple stream and
/// a one-shot "did we start from a link?" call for cold starts.
class OAuthLinks {
  OAuthLinks({AppLinks? links}) : _links = links ?? AppLinks();

  final AppLinks _links;

  /// True when this URI is the Supabase redirect we asked for.
  static bool isCallback(Uri uri) {
    if (uri.scheme == 'com.keshabstudios.aiteacher' &&
        uri.host == 'login-callback') {
      return true;
    }
    return uri.toString().startsWith(
          SupabaseSessionService.oauthRedirect,
        );
  }

  Future<Uri?> initial() async {
    try {
      final Uri? uri = await _links.getInitialLink();
      return uri != null && isCallback(uri) ? uri : null;
    } catch (_) {
      return null;
    }
  }

  Stream<Uri> stream() => _links.uriLinkStream.where(isCallback);
}
