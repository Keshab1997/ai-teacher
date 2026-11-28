# AI Teacher — security & anti-patch notes

The app is premium (paid), so the question is not "can someone decompile the
APK" — they can — but **"what do they gain by patching it?"** The design goal is
that a patched client gains *nothing worth the effort*, because the value lives on
the server.

## What is already implemented

| Layer | Where | What it stops |
|---|---|---|
| **Server-side entitlement** | `public.subscriptions` + `public.is_premium()` (RLS, service-role writes only) | Flipping `isPremium` in the client. The `explain` function asks the database, not the app. |
| **Server-side free meter** | `public.ai_usage` + daily count inside `explain` | Resetting the local 3-scans/day counter, reinstalling, clearing app data. A patch that edits `EntitlementService` changes nothing: the function still returns `402 premium_required`. |
| **No LLM key in the APK** | `supabase/functions/explain` holds `GEMINI_API_KEY` | Extracting an API key out of the binary and using it directly. There is nothing to extract. |
| **Purchase verified with Google** | `supabase/functions/verify-purchase` (Play Developer API `subscriptionsv2`) | A fake "purchase success" callback. Entitlement is only written when Google says the token is active. |
| **Play Billing only** | `in_app_purchase` + `PlayBillingBackend` | Unofficial payment bypasses; also keeps the app compliant with Play's payments policy. |
| **Admin RPCs are server-guarded** | `is_admin()` + `admin-config` Edge Function (re-checks the JWT) | Using the admin console from a non-admin account, or writing `app_config` / subscriptions directly. |
| **Key pool is not in the APK** | Firestore `admin_api_keys` + per-key cooldowns and auto-deactivation after 3 auth failures | Extracting model keys from the binary; a leaked key stops working by itself. |
| **App Check (Play Integrity) on Firestore** | `FirebaseBootstrap._activateAppCheck` + console enforcement | Anyone reading the Firestore key pool from a rebuilt/foreign client — important because **this repository is public**. |
| **R8 / minify / shrinkResources** | `android/app/build.gradle.kts` release block | Trivial string-based patching, sloppy symbol names, dead code. |
| **Local cache is a cache** | `SmartPaywallController` prefs | Offline convenience only — the server re-checks on every AI call. |

## Ship-step checklist (do these before the Play upload)

1. **Play Integrity API** — call `IntegrityManager` on cold start and send the
   token to a `verify-integrity` function; refuse AI calls whose verdict says
   `MEETS_DEVICE_INTEGRITY == false` *and* whose app signature does not match the
   Play certificate. This is the one remaining strong signal we recommend adding
   before scale, and it needs a Play Console project number.
2. **Obfuscated builds** — CI should pass
   `flutter build appbundle --obfuscate --split-debug-info=build/symbols`.
   Keep the symbol files (needed to read crash stacks) out of git.
3. **Signature pinning** — add the release certificate SHA-256 to the
   `verify-integrity` function allow-list, so a re-signed rebuild is rejected
   server-side even if it gets installed.
4. **Rotate secrets** — `GEMINI_API_KEY` and `PLAY_SERVICE_ACCOUNT_JSON` live
   only in Supabase secrets; never in the repo, never in `--dart-define` for a
   release build.
5. **Rate-limit the function** — Supabase's default limits plus the
   `ai_usage` ledger already cap spend; add a per-IP cap if you see abuse.

## What we deliberately did *not* do

- No fake "root detection" theatre. Root checks are trivially bypassed and cost
  real users (custom ROMs, some Xiaomi builds) access to the app.
- No client-side licence key embedded in Dart. Anything in the APK is public.
- No `dart-define` LLM key path in release builds — `AI_EXPLAIN_ENDPOINT` is a
  URL, not a secret.

## Public repository

`Keshab1997/ai-teacher` is public, which is a deliberate trade: free/unlimited
Actions minutes and no hidden client behaviour. What that changes:

- The **client** code is readable by everyone — assume any "secret" you put in
  Dart is public. That is why the LLM key is server-side and the key pool is
  App-Check-gated.
- `google-services.json`, `firebase_defines.json`, `key.properties`, `*.jks` and
  every token stay out of git (`.gitignore` + `tool/preflight.py` secret guard).
- The Firebase **API key** is a client identifier by design; it is still kept in
  Actions secrets rather than committed, and the committed example file carries a
  placeholder.
- Competitors can copy the UI. The moat is the content/prompt quality and the
  server, not the widget tree.

## Reporting

Found something? `support@example.com` (replace before publishing).
