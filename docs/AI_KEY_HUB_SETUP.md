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

Keep the token out of source control. Use a local ignored define file for
personal builds. A production/manual-build workflow must explicitly forward the
Hub token from an approved Actions secret before its APK/AAB can use the Hub;
the workflow is intentionally not changed as part of this source-only migration.

When `AI_HUB_TOKEN` is absent, the Hub backend is skipped. `AI_BACKEND=auto`
tries the Hub first and can fall back to the legacy `AI_EXPLAIN_ENDPOINT` when the
Hub is unavailable; `AI_BACKEND=hub` makes the Hub the only backend; and
`AI_BACKEND=server` uses only the legacy Edge Function. Hub quota exhaustion or
an app kill switch is terminal and is not bypassed by the fallback.

## 3. Where to manage keys

In the AI Teacher admin console, open **API keys** → **Open AI Key Hub dashboard**. Add provider keys only in the Hub dashboard. The old in-app
Firestore/Supabase key editors and `admin_api_key_manager` are removed from the
runtime app; existing Firebase/Supabase pool data and migration history are not
automatically deleted by this client migration.

The Hub usage dashboard is the source of truth for provider key health and Hub
quotas. Calls answered by Hub are also mirrored into AI Teacher's Supabase usage
ledger when that backend is configured.
