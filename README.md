# AI Teacher · `com.keshabstudios.aiteacher`

**Scan a textbook page — the AI madam reads it and explains it like a teacher.**
PDF import with page-wise study, voice doubts, Homework & local MCQ grading,
private Deepa Memory, premium via Google Play Billing, and a Supabase backend.

<sub>বাংলা: বইয়ের পাতা স্ক্যান করুন → AI ম্যাডাম সহজ করে বুঝিয়ে দেবেন। PDF থেকে পৃষ্ঠা ধরে পড়া, ভয়েসে প্রশ্ন, Homework ও local MCQ, ব্যক্তিগত Deepa Memory, আর Google Play Billing প্রিমিয়াম।</sub>

| Home | Explain | Premium |
|---|---|---|
| ![](docs/design/home.jpg) | ![](docs/design/explain.jpg) | ![](docs/design/premium.jpg) |

Full design board: [`docs/design/design_board.html`](docs/design/design_board.html)

---

## Hosted Pages (GitHub Pages)

Published automatically from `site/` via `.github/workflows/publish-landing.yml`:

- **Landing hub:** https://keshab1997.github.io/ai-teacher/
- **Privacy Policy (বাংলা + English):** https://keshab1997.github.io/ai-teacher/privacy/
- **Account & Data Deletion Guide (Play Store Data Safety):** https://keshab1997.github.io/ai-teacher/delete-account/
- **Email Verification & Deep Link:** https://keshab1997.github.io/ai-teacher/verify/
- **Web Preview (`main`):** https://keshab1997.github.io/ai-teacher/preview/main/

---

## What it does

1. **Scan a page** — camera or gallery → authenticated Supabase `teacher-ai`
   proxy → AI Key Hub vision-aware routing → the madam explains the page in
   বাংলা or English.
2. **Madam explains** — gist → numbered steps → worked maths → one exam tip, in
   বাংলা or English, and reads answers aloud (local TTS) in the right locale.
3. **PDF, page-wise** — pick a PDF, extract page text locally, and study page by
   page. Original photos and PDF files stay on device.
4. **Doubts by voice** — tap/hold the mic for on-demand speech-to-text, ask, and
   get an answer in the same thread.
5. **Local-first study stores (`deepa_study_v1`)** — owner-scoped Hive storage
   synced privately to Supabase under RLS when cloud-configured:
   - **Saved lessons (`0012`)** — explicitly saved page snapshots & turns.
   - **Homework & local MCQ grading (`0013`–`0014`)** — written practice and
     5-question MCQ packs graded 100% locally without consuming AI quota.
   - **Private Deepa Memory (`0015`)** — automatic compact study summaries under
     Profile → Deepa Memory; ordinary chats never auto-inject past memories
     unless the student explicitly asks inside Deepa Memory.
6. **Student profile & IST attendance (`0011`, `0016`)** — optional class, board,
   language, and subjects tailor explanations; one IST-day app-visit row is
   recorded while online (never sent to AI); server roles are locked down.
7. **Premium & server-owned quota (`0017`–`0018`)** — ₹99/month or ₹799/year
   through Google Play Billing with server-side `verify-purchase` receipt
   verification and SHA-256 token-hash binding (`play_purchase_claims`). Every AI
   call is gated by the server-owned `teacher_ai_requests` ledger; verified
   admins have unlimited app-level quota.
8. **Privacy, diagnostics & account deletion (`0019`)** — local-only crash
   ring-buffer (`smart_crash_diagnostics_kit`), AI output flag reports
   (`smart_legal_consent_kit`), password-encrypted offline JSON backups
   (`local_vault_backup`), and separate **Keep cache & sign out**, **Remove
   cache**, and permanent **Delete account** (`delete_own_account()`) flows.
9. **Chat Studio quiz game & follow-ups** — "game খেলি" / the 🎮 chip turns one
   JSON-only `teacher-ai` call into a tappable 5-MCQ card (instant local
   grading, explanation after each answer, score card, play-again with
   reshuffled options, "practice my misses", branded WhatsApp score card).
   Every Madam reply gets one-tap follow-ups (simpler / example / exam tip /
   quiz). A quiz is never random: it is set on the topic you typed, else on
   Madam's explanation just above, else on the open document or the session
   subject — and in a fresh subject-less chat Madam first asks "কোন বিষয়ে
   খেলবে?" with subject chips (no credit until you pick). Long bubbles render
   in full (no "show more"); a ⤢ button opens the same text in a full-screen
   reader. Every finished explanation and every quiz result is logged locally
   with its time (listed as "auto log" in Chat Studio's Long-Term Memory
   sheet) and travels with the next prompt as a "recent activity" block, so
   Madam recalls what was discussed and when without a manual pin.
10. **"আজ কী পড়ব?" home plan** — a card on the home screen turns what is
   already on the device into a ~10-minute plan: retry the topic with the most
   quiz misses (last 14 days), revise the last explained lesson, or open a
   profile subject not touched this week; each tile opens Chat Studio with the
   request waiting in the composer (nothing is sent, no credit, until the
   student presses send). Below it: a seven-day activity row and the week's
   subjects / questions / accuracy. Streak and "today's goal ✓" come from the
   streak kit, so the card agrees with the 🔥 chip in the header.

## Run

```bash
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://<project>.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=<anon key>
```

AI Key Hub is the single provider gateway, reached **only** through the
authenticated Supabase `teacher-ai` proxy. No Hub token or provider API key
belongs in the app build. See [`docs/AI_KEY_HUB_SETUP.md`](docs/AI_KEY_HUB_SETUP.md)
and [`SECURITY.md`](SECURITY.md).

## Backend (Supabase)

```bash
# 1. Apply migrations 0001..0019 (core schema, admin console, profile/attendance,
#    saved conversations, homework/MCQ, Deepa Memory, role lockdown, teacher-ai
#    quota gate, Play purchase binding, account deletion boundary)
supabase db push

# 2. Deploy Edge Functions
supabase functions deploy teacher-ai --no-verify-jwt
supabase functions deploy verify-purchase --no-verify-jwt
supabase functions deploy admin-config
supabase functions deploy explain --no-verify-jwt   # retired HTTP 410 tombstone

# 3. Set server-only Edge Function secrets (never commit values)
supabase secrets set TEACHER_HUB_APP_ID=... TEACHER_HUB_TOKEN=...
supabase secrets set PLAY_SERVICE_ACCOUNT_JSON=... PLAY_PACKAGE_NAME=com.keshabstudios.aiteacher
```

## Supabase backend (live)

Project **AI Teacher** — ref `juiyiicxicjghbeoacff`, URL
`https://juiyiicxicjghbeoacff.supabase.co`.

- **Migrations:** `0001_ai_teacher.sql` through
  `0019_account_deletion_boundary.sql` applied.
- **Auth providers:** Google Sign-In (`external_google_enabled: true`) and
  Anonymous guest sign-ins (`external_anonymous_users_enabled: true`) enabled.
- **Edge Functions (4 deployed):**
  - `teacher-ai` — authenticated AI proxy (`verify_jwt=false` at gateway;
    validates bearer JWT via Auth `getUser`, reserves quota in
    `teacher_ai_requests`, forwards to AI Key Hub with server-only credentials).
  - `verify-purchase` — Google Play receipt verifier & `play_purchase_claims`
    account binder (`verify_jwt=false` at gateway; validates JWT via Auth).
  - `admin-config` — only writer of `app_config` (`verify_jwt=true`, re-checks
    `is_admin()`).
  - `explain` — **retired HTTP 410 tombstone** (no Auth, DB, or upstream calls;
    old clients receive an upgrade notice).
- **Secrets confirmed present:** `TEACHER_HUB_APP_ID`, `TEACHER_HUB_TOKEN`,
  `PLAY_SERVICE_ACCOUNT_JSON`, `PLAY_PACKAGE_NAME`.

Full checklist & smoke tests live in [`docs/SUPABASE_SETUP.md`](docs/SUPABASE_SETUP.md).

## Admin console

Settings → **Admin**. Eight tabs, all server-gated via `public.is_admin()`.
Full walkthrough (tabs, data layer, preview, backlog, worker plan):
[`docs/ADMIN_CONSOLE.md`](docs/ADMIN_CONSOLE.md).

**Look at it without an account** — the sample-data preview opens the whole
console on made-up students, with zero network calls:
<https://keshab1997.github.io/ai-teacher/preview/main/?admin=demo>
(or Settings → Admin → *Open sample-data preview*; offline:
`python3 tool/local_screenshots.py --shot admin,admin_students,admin_plans,admin_usage`).

Every student row shows the **name and the student id together**
(`ID 3F9C1E2A` = first eight hex digits of the profile UUID; long-press copies
the full id, and the search box accepts that prefix).

| Tab | What it holds |
|---|---|
| **Overview** | saved pages, scans/doubts today, plan state and proxy/Hub status |
| **Students** | every profile with plan, pages, 30-day AI calls and tokens; search by name/class/id; grant 30 days, 1 year or revoke premium by hand |
| **Plans** | subscriptions from Play / promo / manual with expiry, active-vs-history filter, plan mix and one-tap revoke |
| **Usage** | AI usage ledger: students, premium share, active users, tokens, per-day scans/doubts chart and heaviest users |
| **API keys** | opens the central AI Key Hub dashboard to manage provider keys, quotas, failover and usage |
| **App config** | welcome video URL, EN/বাংলা notice banner, free scans/doubts per day, maintenance/AI switches → `app_config` |
| **Promos** | generate `AIT-XXXX-XXXX` codes with their SHA-256 hashes, copy as `code,hash` |
| **Server** | what is configured (Supabase proxy / Play products / runtime config) and what is missing |

### Which AI backend answers

Production builds route **100% of AI requests** through the authenticated
Supabase `teacher-ai` Edge Function to AI Key Hub (`ServerAiTransport`).
`AI_HUB_TOKEN`, `AI_HUB_APP_ID`, `AI_BACKEND`, and `AI_EXPLAIN_ENDPOINT` never
select production AI routing, and the legacy `explain` route returns HTTP `410
legacy_endpoint_retired`. Hub app quotas and kill switches are enforced
centrally on the server. See [`docs/AI_KEY_HUB_SETUP.md`](docs/AI_KEY_HUB_SETUP.md)
and [`SECURITY.md`](SECURITY.md).

### Admin access

1. **Production:** Supabase `public.is_admin()` (over `profiles.role = 'admin'`).
   Every admin RPC and Edge Function re-checks it server-side. Client writes to
   `profiles.role` are blocked by migration `0016_profile_role_lockdown.sql`.
2. **Dev builds:** `--dart-define=ADMIN_EMAILS=...` and
   `--dart-define=ADMIN_PASSCODE_SHA256=...` (absent in release builds).
3. **Server session:** an admin JWT pasted into Admin gate → *Unlock with
   server session* (still checked by `is_admin()` on every server call).
4. **Sample-data preview:** `?admin=demo` on the web build or
   `--dart-define=ADMIN_DEMO=true` — opens the console on `AdminDemoData`,
   never contacts the server, shows a plum banner while active.

## Play Store checklist

- [x] `PRIVACY_POLICY.md` updated with full P0-05 data/retention/backup disclosures.
- [x] Branded bilingual GitHub Pages deployed under `site/` (`/privacy/`, `/delete-account/`, `/verify/`, `/`).
- [x] Production support email (`keshabsarkar2018@gmail.com`) configured across `lib/app_config.dart`, `PRIVACY_POLICY.md`, `SECURITY.md`, and `site/`.
- [ ] Play Console → App content: paste live `/privacy/` and `/delete-account/` URLs (`https://keshab1997.github.io/ai-teacher/privacy/` and `https://keshab1997.github.io/ai-teacher/delete-account/`).
- [ ] Play Console → Monetise → Subscriptions: activate `ai_teacher_premium_monthly`, `ai_teacher_premium_yearly` and run real-store license-tester acceptance (`docs/PLAY_BILLING_SETUP.md`).
- [ ] Play Console → Data safety: declare camera, microphone, selected photos, profile/study data, and account deletion URL.
- [ ] Complete deferred real-device account-deletion acceptance (`docs/ACCOUNT_DELETION.md`).
- [ ] Upload keystore via repo secrets (`*.jks`, `key.properties` are gitignored) and apply ship-step hardening in [`SECURITY.md`](SECURITY.md).

## Code map

```
lib/
  main.dart                 bootstrap: kits, entitlement, services, onboarding
  app_config.dart           identity, plan ids, free meters, remote config URLs
  theme/app_theme.dart      cream / indigo / marigold / mint palette
  models/                   TeacherAnswer, ScanRecord, HomeworkTask,
                            StudyMemory, PageUnderstanding, RemoteSettings
  services/
    server_ai_transport.dart  authenticated Supabase `teacher-ai` transport
    ai_teacher_service.dart   AI orchestration, prompts & study actions
    supabase_session.dart     OAuth/email/guest auth, refresh & account closure
    local_study_database.dart owner-scoped Hive (`deepa_study_v1`) store
    local_first_store.dart    offline-first sync + outbox + generation guards
    scan_store.dart           explicitly saved lessons (`study_pages`)
    homework_store.dart       homework & local MCQ grading (`homework_tasks`)
    study_memory_store.dart   automatic private Deepa Memory (`study_memories`)
    student_profile_service.dart learning profile & IST daily visit attendance
    entitlement_service.dart  server quota / Play lease / admin entitlement
    billing_service.dart      Google Play Billing & `verify-purchase` binding
    pdf_import_service.dart   PDF text extraction & page rendering
    voice_service.dart        TTS + STT adapter (`smart_voice_speech_kit`)
    teacher_services.dart     TeacherServices + TeacherScope DI
  screens/                  app shell, home, scan, explain, pdf reader, history,
                            homework, lesson reading, study memory, profile,
                            premium, auth, settings, admin/
  widgets/                  account_data_actions, lesson bubbles/rich text,
                            premium_gate, madam_art, app_error_view
site/                       GitHub Pages: index, privacy, delete-account, verify
supabase/                   migrations 0001..0019 + teacher-ai, verify-purchase,
                            admin-config & retired 410 explain functions
docs/                       setup runbooks, lifecycle docs & design board
```

## Checks

```bash
python3 tool/preflight.py                     # ~1 s, before every push
flutter test test/meter_test.dart             # premium + free-tier meters
flutter test test/widget_test.dart            # home → scanner flow, EN/বাংলা
python3 tool/local_screenshots.py --shot home # offline UI screenshots
```

## Sign-in, admin and keys

| Thing | How it works now |
| --- | --- |
| Students | **Google login** (`external_google_enabled: true`, OAuth + PKCE deep link), email + password, password reset, or authenticated guest (`external_anonymous_users_enabled: true`) |
| Admin | Sign in once — console re-opens and re-checks `is_admin()` server-side on every request |
| API keys | **AI Key Hub via `teacher-ai` only.** Provider keys and Hub credentials stay in server secrets — never in the client app or `api_keys` (dropped in `0010`) |

Guides: [`docs/SUPABASE_SETUP.md`](docs/SUPABASE_SETUP.md),
[`docs/GOOGLE_LOGIN_SETUP.md`](docs/GOOGLE_LOGIN_SETUP.md),
[`docs/AI_KEY_HUB_SETUP.md`](docs/AI_KEY_HUB_SETUP.md),
[`docs/PLAY_BILLING_SETUP.md`](docs/PLAY_BILLING_SETUP.md),
[`docs/ACCOUNT_DELETION.md`](docs/ACCOUNT_DELETION.md).
