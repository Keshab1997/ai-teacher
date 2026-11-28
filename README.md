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
