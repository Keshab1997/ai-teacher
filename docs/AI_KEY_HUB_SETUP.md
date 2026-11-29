# AI Key Hub setup for AI Teacher

AI Teacher now sends page images and OCR text to the central AI Key Hub. Provider
API keys stay in the Hub; the Flutter app only needs a revocable per-app token.
Manage provider keys, failover, provider allowlists, app quotas, kill switches and
usage in the [AI Key Hub dashboard](https://ai-key-hub-pi.vercel.app).

## 1. Register AI Teacher in the Hub

1. Open the dashboard and sign in as an authorized admin.
2. Add provider API keys under **API Keys** and test them there.
3. Under **Connected Apps**, register an app with id `ai-teacher`.
4. Set a daily request quota and restrict allowed providers/models as needed.
5. Copy the generated app token once; rotate it from the dashboard if it is
   exposed.

The app id and token authenticate AI Teacher to the Hub. They are not provider
API keys. The token is still embedded in a client build and can be extracted by
a determined user; rely on Hub quotas, provider restrictions and the kill switch,
not token secrecy. Never commit a real token.

## 2. Configure builds

The defaults are `AI_HUB_URL=https://ai-key-hub-pi.vercel.app` and
`AI_HUB_APP_ID=ai-teacher`. Supply the app token as a build-time define:

```bash
flutter run \
  --dart-define=AI_HUB_APP_ID=ai-teacher \
  --dart-define=AI_HUB_TOKEN='<revocable app token>' \
  --dart-define=SUPABASE_URL='https://<app-project>.supabase.co' \
  --dart-define=SUPABASE_ANON_KEY='<public anon key>'
```

Never commit a real token. Use an ignored local define file for personal builds.
For the manual Android build, configure the repository Actions variable described
below; it is compiled into the APK/AAB and must be a fresh, revocable app token.

When `AI_HUB_TOKEN` is absent, the Hub backend is skipped. `AI_BACKEND=auto`
tries the Hub first and can fall back to the legacy `AI_EXPLAIN_ENDPOINT` when the
Hub is unavailable; `AI_BACKEND=hub` makes the standard explanation path Hub-only;
and `AI_BACKEND=server` uses only the legacy Edge Function. Hub quota exhaustion
or an app kill switch is terminal and is not bypassed by the fallback.

The scan-to-answer conversation uses `smart_ai_chat_kit` for chat state and
message bubbles, but sends every turn directly to AI Key Hub so the scanned
image/page text and conversation history stay together. This chat path does not
fall back to the legacy Edge Function, even when `AI_BACKEND=auto` or `server` is
selected. Existing app-side scan/doubt entitlement checks remain in front of the
chat; Hub app quotas and kill switches also apply.

For **Manual Android Build**, add a fresh token as a repository Actions variable
named `AI_HUB_TOKEN` (Settings → Secrets and variables → Actions → Variables →
New repository variable). The reusable builder accepts compile-time defines
through `with:` but cannot read the caller's `secrets` context there. The
workflow passes this value as `--dart-define`, so it is extractable from the
APK/AAB. Use only a revocable Hub app token—never a provider key—and rely on
Hub quotas and revocation. Do not reuse a token that was shared in chat.

The private Dart client package also needs a separate GitHub read token during
CI dependency resolution. Create a fine-grained PAT limited to the `ai_key_hub`
repository with **Contents: Read-only**, then save it in this repository as the
Actions secret `AI_HUB_GIT_READ_TOKEN`. The CI, manual-build and widget-test
callers forward it to Flutter Builder, which uses it only for `flutter pub get`
and deletes its temporary credential file afterward. It is not passed to the
app build or embedded in the APK/AAB.

## 3. Where to manage keys

In the AI Teacher admin console, open **API keys** → **Open AI Key Hub dashboard**. Add provider keys only in the Hub dashboard. The old in-app
Firestore/Supabase key editors and `admin_api_key_manager` are removed from the
runtime app; existing Firebase/Supabase pool data and migration history are not
automatically deleted by this client migration.

The Hub usage dashboard is the source of truth for provider key health and Hub
quotas. Calls answered by Hub are also mirrored into AI Teacher's Supabase usage
ledger when that backend is configured.
