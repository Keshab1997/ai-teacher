# p0-05-privacy-pages-docs — Worker C

**Repository:** `Keshab1997/ai-teacher`
**Goal:** Complete **P0-05** privacy/retention/backup disclosures, publish branded bilingual (বাংলা + English) GitHub Pages for Privacy Policy and Play Store Account Deletion under `site/`, and reconcile stale architecture/setup documentation across `README.md`, `SECURITY.md`, and `docs/`.

**Acceptance:**

1. `PRIVACY_POLICY.md`:
   - Update **Last updated** to `2026-11-30` and document every shipped data surface accurately and honestly:
     - **Page scans, PDFs & voice doubts**: camera/gallery images & selected PDF pages sent over HTTPS through the authenticated `teacher-ai` proxy (forwarded to AI Key Hub providers) only to answer study requests; microphone audio transcribed on-demand for voice questions; original photo/PDF files stay on device.
     - **Student profile & IST daily visit attendance (`0011`, `0016`)**: learning fields (`display_name`, `class_level`, `language`, `board`, `subjects`) adapt explanations; one IST-day app-visit row recorded when online (not sent to AI); server roles locked down.
     - **Explicitly saved lessons (`0012`)**, **Homework & local MCQ grading (`0013`–`0014`)**, and **Automatic private Deepa Memory & opt-in memory Q&A (`0015`)**: stored local-first in owner-scoped Hive (`deepa_study_v1`) and synced to Supabase under RLS when cloud-configured; MCQ grading is local; ordinary chats never auto-inject past memories unless the student asks in Deepa Memory.
     - **Server AI quota ledger (`teacher_ai_requests`, `0017`) & analytics (`ai_usage`)**: per-user quota reservation, 1-day response replay cache opportunistically cleared on subsequent reservations, and usage rows cascading on account deletion.
     - **Google Play Billing verification (`0018`)**: purchases processed by Google Play; server verifies receipts and binds SHA-256 purchase-token hashes (`play_purchase_claims`) to the signed-in Supabase account.
     - **Local diagnostics, AI output flags & encrypted backups**: crash ring-buffer (`smart_crash_diagnostics_kit`) and AI output flag reports (`smart_legal_consent_kit`) stay on device unless shared by the user; password-encrypted JSON backups (`local_vault_backup`) are exported/managed by the user and are not remotely erased by cloud account deletion.
     - **Sign-out, Remove Device Cache & Permanent Account Deletion (`0019`)**: exact distinction between Keep-Cache Sign-out, Remove Device Cache (local owner purge only), and Delete Account (`delete_own_account()` cascades profile, subscriptions, saved lessons, homework, Deepa memory, AI usage/requests, attendance, Play token claims, and Auth user; promo-code actor references are anonymized to `NULL`; Google Play recurring billing must be cancelled separately in Google Play; other devices' offline caches and exported backups are not remotely wiped).
2. Branded bilingual (বাংলা + English) static pages in `site/` (self-contained HTML + inline CSS/SVG matching the indigo `#2f3aa8` / marigold `#f6c34a` / cream `#fdf6ec` + dark-mode style of `site/verify/index.html`, zero external CDN/font requests):
   - `site/privacy/index.html` — complete bilingual Privacy Policy page (served at `https://keshab1997.github.io/ai-teacher/privacy/`) matching `PRIVACY_POLICY.md`.
   - `site/delete-account/index.html` — Play Store Data Safety **Account & Data Deletion** guide (served at `https://keshab1997.github.io/ai-teacher/delete-account/`):
     - Clear বাংলা + English step-by-step instructions to delete the account inside the app (`Settings → Delete account → type DELETE`), plus an **"Open AI Teacher"** button (`com.keshabstudios.aiteacher://login-callback`) and APK/Play links if uninstalled.
     - Clear comparison of **Delete account** (cloud + this device) vs **Remove cache** (this device only) vs **Keep cache & sign out**, a table of what is deleted immediately vs anonymized (`promo_codes` actor FKs → `NULL`) vs unaffected (Google Play subscription auto-renewal, exported JSON backups, original photos/PDFs, other devices' offline cache), and honest guidance if the user cannot access the app (reinstall & sign in with the same email/Google account to trigger verified `delete_own_account()`, or contact the developer via the published repository/support channel). **Never** render a fake/non-working web deletion form or claim automatic web-form deletion.
   - `site/index.html` — clean bilingual landing hub for `https://keshab1997.github.io/ai-teacher/` linking to Web Preview (`/ai-teacher/preview/main/`), Privacy Policy (`/ai-teacher/privacy/`), Account Deletion (`/ai-teacher/delete-account/`), Email Verification (`/ai-teacher/verify/`), and GitHub repository.
3. Reconcile stale docs (`README.md`, `SECURITY.md`, `docs/ACCOUNT_DELETION.md`, `docs/SUPABASE_SETUP.md`, `docs/GOOGLE_LOGIN_SETUP.md`):
   - `README.md`: reflect current architecture (`teacher-ai` authenticated server proxy → AI Key Hub; `explain` retired as HTTP 410 tombstone; migrations `0001`–`0019`; Hive local-first stores + Homework + Deepa Memory; hosted `/privacy/` and `/delete-account/` Pages URLs).
   - `docs/SUPABASE_SETUP.md` & `docs/GOOGLE_LOGIN_SETUP.md`: update live status accurately (`external_google_enabled: true`, `external_anonymous_users_enabled: true`, migrations through `0019_account_deletion_boundary`, 4 Edge Functions `teacher-ai`, `verify-purchase`, `admin-config`, and retired 410 `explain`, confirmed secret names `TEACHER_HUB_APP_ID`, `TEACHER_HUB_TOKEN`, `PLAY_SERVICE_ACCOUNT_JSON`, `PLAY_PACKAGE_NAME`, and `site/` landing pages `/`, `/privacy/`, `/delete-account/`, `/verify/`).
   - `docs/ACCOUNT_DELETION.md` & `SECURITY.md`: mark P0-05 policy/retention/backup disclosure and hosted static pages as implemented, while keeping honest notes on remaining owner-only actions (replacing `support@example.com` with final production support email, pasting `/privacy/` & `/delete-account/` URLs in Play Console, and real-device/Play license-tester acceptance).

**Interface / exclusions:**
- Do NOT edit `site/verify/index.html`, `.github/workflows/**`, `lib/**`, `pubspec.yaml`, or `AGENTS.md`.
- Never invent a fake support email or fake web form; never include any secret values.

**Branch:** Create and push branch `agent/C/p0-05-privacy-pages-docs` starting from exact `base_sha` `5e4609f4fce1e6c11a1e53049a4d237af6544340` (`origin/main`) — never push `main`.
**Scope and gate:** See [task.json](task.json). Edit ONLY its `allowed` paths. Run `python3 tool/preflight.py` (must report `0 issue(s)`). Do not run `flutter build`, `gradlew`, or dispatch CI.
**Deliver:** One commit with `task.json`'s exact commit message, `git push origin HEAD:refs/heads/agent/C/p0-05-privacy-pages-docs`, then reply with the `AGENT C PUSHED` block.
**Skill method:** none
**Report:** worker chat
