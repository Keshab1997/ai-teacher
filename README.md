# AI Teacher · `com.keshabstudios.aiteacher`

**Scan a textbook page — the AI madam reads it and explains it like a teacher.**
PDF import with page-wise study, voice doubts, premium via Google Play Billing,
Supabase backend.

<sub>বাংলা: বইয়ের পাতা স্ক্যান করুন → AI ম্যাডাম সহজ করে বুঝিয়ে দেবেন। PDF থেকে পৃষ্ঠা ধরে পড়া, ভয়েসে প্রশ্ন, প্রিমিয়াম Google Play Billing দিয়ে।</sub>

| Home | Explain | Premium |
|---|---|---|
| ![](docs/design/home.jpg) | ![](docs/design/explain.jpg) | ![](docs/design/premium.jpg) |

Full design board: [`docs/design/design_board.html`](docs/design/design_board.html)

---

## What it does

1. **Scan a page** — camera or gallery → on-device ML Kit OCR (`smart_ocr_ai_bridge`,
   ~90% fewer AI tokens) → blurry/Bengali pages automatically fall back to vision.
2. **Madam explains** — gist → numbered steps → worked maths → one exam tip, in
   বাংলা or English, and can read the answer aloud (TTS) in the right locale.
3. **PDF, page-wise** — pick a PDF, every page's text is extracted locally, study
   page by page. First 3 pages free, the rest with premium.
4. **Doubts by voice** — hold the mic, ask, get an answer in the same thread.
5. **My study** — saved pages and explanations, offline-first.
6. **Premium** — ₹99/month or ₹799/year through Google Play Billing; the
   entitlement is verified server-side (see [SECURITY.md](SECURITY.md)).
7. **Welcome video** — the madam greets students on first launch.

## Run

```bash
flutter pub get
flutter run \
  --dart-define=AI_EXPLAIN_ENDPOINT=https://<project>.supabase.co/functions/v1/explain \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon key>
```

Without `AI_EXPLAIN_ENDPOINT` the app uses the on-device kit backend
(`smart_ocr_ai_bridge` + `admin_api_key_manager` key pool) — fine for development,
but **ship with the Edge Function** so AI calls are gated server-side.

## Backend (Supabase)

```bash
# 1. schema + RLS + is_premium() + delete_own_account()
psql "$SUPABASE_DB_URL" -f supabase/migrations/0001_ai_teacher.sql

# 2. AI + purchase verification
supabase functions deploy explain
supabase functions deploy verify-purchase
supabase secrets set GEMINI_API_KEY=... GEMINI_MODEL=gemini-2.5-flash
supabase secrets set PLAY_SERVICE_ACCOUNT_JSON=... PLAY_PACKAGE_NAME=com.keshabstudios.aiteacher
```

## Supabase backend (live)

Project **AI Teacher** — ref `juiyiicxicjghbeoacff`, URL
`https://juiyiicxicjghbeoacff.supabase.co`. Schema (`profiles`,
`subscriptions`, `study_pages`, `ai_usage`, `app_config`, `promo_codes`),
admin RPCs and three Edge Functions (`explain`, `verify-purchase`,
`admin-config`) are deployed; the exact state and the short list of dashboard
switches still to flip live in [`docs/SUPABASE_SETUP.md`](docs/SUPABASE_SETUP.md).

`SupabaseSessionService` creates an **anonymous** Supabase session on first
launch and hands that JWT to the `explain` function, so the free meter and the
subscription check stay server-side — a patched APK cannot mint free AI calls.
Repo variables `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `AI_EXPLAIN_ENDPOINT` are
compiled into the APK by `manual-build.yml`.

## Admin console

Settings → **Admin** (also reachable from the Settings appbar icon in future
builds). Eight tabs, all in one place:

| Tab | What it holds |
|---|---|
| **Overview** | saved pages, scans/doubts today, plan state, key-pool health + a loud warning when *every* key is cooling down |
| **Students** | every profile with plan, pages, 30-day AI calls and tokens; search by name/class/id; grant 30 days, 1 year or revoke premium by hand |
| **Plans** | subscriptions from Play / promo / manual with expiry, active-vs-history filter, plan mix and one-tap revoke |
| **Usage** | server-side AI ledger: students, premium share, active users, tokens, per-day scans/doubts chart and the heaviest users (cost control) |
| **API keys** | the [`admin_api_key_manager`](https://github.com/Keshab1997/admin_api_key_manager) screens: add/edit/test/disable keys, provider groups & cooldowns, error logs, free-model explorer |
| **App config** | welcome video URL, EN/বাংলা notice banner, free scans/doubts per day, maintenance mode → `app_config` |
| **Promos** | generate `AIT-XXXX-XXXX` codes with their SHA-256 hashes, copy as `code,hash` |
| **Server** | what is configured (Firebase / Supabase / server-gated AI / Play products) and what is still missing |

### Which AI backend answers

`AiTeacherService` runs a chain: the **device key pool** (`admin_api_key_manager`,
the same engine QuizBaaz's AI Book Buddy uses) and the **`explain` Edge
Function**. `AI_BACKEND=auto|pool|server` pins the order; a failed backend falls
through to the next, but `premium_required` never does. Setup, the exact
Firestore document shape and the honest key-exposure tradeoff:
[`docs/KEY_POOL_SETUP.md`](docs/KEY_POOL_SETUP.md).

### How the key pool is wired

`admin_api_key_manager` is Firestore-backed, and booting it **binds the pool to
`smart_ocr_ai_bridge`**:

```dart
await Hive.initFlutter();
await KeyCache.init();
await ApiKeyManager.instance.initialize();
SmartOcrAiBridge.instance.bindApiKeyManager(ApiKeyManager.instance);
```

That binding is what lets the on-device scan → explain path call a model with key
rotation, per-key cooldowns and 429/401 handling. Add a key in the console and
every device picks it up within seconds. A key that keeps returning 401 is
auto-deactivated after 3 tries, so a leaked key stops burning quota by itself.

Firebase is **optional at build time** — the student app only needs Supabase:

```bash
flutter run \
  --dart-define=FIREBASE_API_KEY=... \
  --dart-define=FIREBASE_PROJECT_ID=... \
  --dart-define=FIREBASE_APP_ID=... \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=...
```

Without those, the Admin → API keys tab explains what to add instead of crashing.
Step-by-step console instructions (registering the Android app, Firestore,
anonymous auth, `firestore.rules`, the admin custom claim):
**[docs/FIREBASE_SETUP.md](docs/FIREBASE_SETUP.md)**

### Admin access

Two paths, both server-checked:

1. **Production:** Supabase `public.is_admin()` (over `profiles.role = 'admin'`).
   Every admin RPC and Edge Function re-checks it, so a patched client can read
   nothing it is not entitled to. Promote the first admin once with:
   `update public.profiles set role = 'admin' where id = '<uuid>';`
2. **Dev builds:** `--dart-define=ADMIN_EMAILS=you@example.com`
   `--dart-define=ADMIN_PASSCODE_SHA256=<sha256 of passcode>`. Both must match;
   a release build that does not pass them simply has no admin entry.

3. **Server session:** an admin JWT pasted into Admin gate → *Unlock with
   server session*. The token is only used as a bearer for the admin RPCs; each
   call re-checks `is_admin()` server-side.

Admin surface added in `supabase/migrations/0002_admin.sql`: `profiles.role`,
`app_config`, `promo_codes`, `redeem_promo()`, `admin_stats()`,
`admin_list_users()`, `admin_set_subscription()` — all guarded by `is_admin()`.
`supabase/functions/admin-config` is the only writer of `app_config`.

The Students / Plans / Usage tabs read `supabase/migrations/0003_admin_console.sql`:
`admin_users_page()`, `admin_list_subscriptions()`, `admin_usage_daily()`,
`admin_usage_top_users()` and `admin_dashboard()` — every one of them
`security definer` with an `is_admin()` guard, so the ledger stays trustworthy
even if the APK is patched.

## Play Store checklist

- [ ] Play Console → Monetise → Subscriptions: `ai_teacher_premium_monthly`,
      `ai_teacher_premium_yearly` (same ids as `AppConfig`).
- [ ] Data safety: camera, microphone, "photos you select", account deletion URL.
- [ ] `PRIVACY_POLICY.md` published and linked in the listing.
- [ ] Upload keystore via repo secrets (`*.jks`, `key.properties` are gitignored).
- [ ] Ship-step hardening in [SECURITY.md](SECURITY.md) (Play Integrity, obfuscate).

## Code map

```
lib/
  main.dart                 bootstrap: kits, entitlement, services, onboarding
  app_config.dart           identity, plan ids, free meters, remote config URLs
  theme/app_theme.dart      cream / indigo / marigold / mint palette
  models/                   TeacherAnswer, ScanRecord
  services/
    ai_teacher_service.dart Edge (server-gated) + kit backends, prompts
    entitlement_service.dart Play entitlement + daily free meters
    billing_service.dart     Play Billing adapter
    pdf_import_service.dart  PDF → per-page text (pure Dart)
    scan_store.dart          saved pages, offline-first
    voice_service.dart       TTS + STT adapter for smart_voice_speech_kit
    teacher_services.dart    TeacherServices + TeacherScope
  screens/                  shell, home, scan, explain, pdf reader, history,
                            premium, welcome video, settings
supabase/                   SQL schema + explain / verify-purchase functions
docs/design/                the design board this UI was built from
```

## Checks

```bash
python3 tool/preflight.py                     # ~1 s, before every push
flutter test test/meter_test.dart             # premium + free-tier meters
flutter test test/widget_test.dart            # home → scanner flow, EN/বাংলা
python3 tool/local_screenshots.py --shot home  # offline UI screenshots
```

## Sign-in, admin and keys (what changed in 2026-11-28)

| Thing | How it works now |
| --- | --- |
| Students | **Google login** (Supabase OAuth + PKCE, deep link back into the app), email + password, password reset, or "continue as a guest" |
| Admin | Sign in once — the console re-opens straight away and re-checks `is_admin()` server-side on every request |
| API keys | Admin → **API key pool** writes `public.api_keys` (Supabase). Add a Gemini key and the next scan uses it; no rebuild, no server secret |

Guides: [`docs/GOOGLE_LOGIN_SETUP.md`](docs/GOOGLE_LOGIN_SETUP.md),
[`docs/KEY_POOL_SETUP.md`](docs/KEY_POOL_SETUP.md).

