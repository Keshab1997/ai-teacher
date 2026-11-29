# Privacy Policy — AI Teacher

**Last updated:** 2026-11-30  
**App:** AI Teacher (`com.keshabstudios.aiteacher`)  
**Hosted Privacy Policy:** https://keshab1997.github.io/ai-teacher/privacy/  
**Account & Data Deletion Guide:** https://keshab1997.github.io/ai-teacher/delete-account/

AI Teacher is an offline-first study companion for students. This policy explains what data the app collects or processes, where it is stored, how long it is kept, and how you can remove local data or permanently delete your account.

---

## 1. Quick summary

- **Offline-first by default:** Preferences, saved lessons, homework, and private Deepa Memory are stored locally on your device in an owner-scoped Hive database (`deepa_study_v1`) and sync to Supabase under Row-Level Security (RLS) only when cloud sync is configured for your signed-in account.
- **Original files stay on device:** Camera photos and PDF files you open stay on your device; they are not backed up into saved lessons, homework, or Deepa Memory.
- **No ad-tracking SDKs or silent audio recording:** Microphone access is used only on demand when you tap or hold to ask a voice doubt.
- **Opt-in memory Q&A:** Ordinary chats never automatically inject past Deepa Memory entries into AI prompts unless you explicitly ask inside Deepa Memory.
- **Full self-service deletion:** You can clear device cache or permanently delete your cloud account and associated app records directly from **Settings**.

---

## 2. Page scans, PDFs & voice doubts

- **Camera & gallery images:** When you scan or pick a textbook page, the app prepares the image locally (and may read text locally) and sends the request—bounded to one inline JPEG or PNG per request—over HTTPS through our authenticated Supabase `teacher-ai` proxy, which forwards the study request to upstream AI providers via **AI Key Hub** solely to inspect the page or produce explanations, follow-ups, and homework. External image URLs are not accepted.
- **PDF pages:** When you import a PDF, page text is extracted locally on your device. Only the specific page text or selected page image you ask AI Teacher to explain is sent through `teacher-ai` to answer that study request.
- **Original photo & PDF files:** Original photos in your camera/gallery and original PDF files in your device storage remain on your device and are not uploaded for long-term file storage.
- **Voice doubts & reading aloud:**
  - **Microphone (speech-to-text):** Used only when you explicitly start a voice question. Audio is transcribed on demand using the device's speech recognition service (`speech_to_text`) into question text; the app does not record background audio or store raw voice recordings on our servers.
  - **Text-to-speech (TTS):** Explanations are read aloud locally on your device (`flutter_tts`).
- **Upstream AI providers:** Requests forwarded through `teacher-ai` to AI Key Hub and its configured model providers are processed solely to generate study responses. Any temporary operational logs retained by upstream infrastructure or model providers are governed by those providers' policies and are outside the app database's direct deletion boundary.

---

## 3. Accounts, student profile & IST daily visit attendance (`0011`, `0016`)

- **Sign-in options:** You may use AI Teacher with **Google Sign-In** (Supabase OAuth + PKCE), **email + password**, or an authenticated **guest (anonymous) session**. Authenticated guest sessions receive a Supabase user ID so server-side daily quota checks work, but linking an email or Google account is required for reliable cross-device recovery and for Google Play subscriptions. Switching accounts does not transfer records between accounts.
- **Student learning profile (`profiles`):** If you enter learning details in **Profile**—`display_name`, `class_level`, `language`, `board`, and `subjects`—they are stored in Supabase under your authenticated user ID and sent along with study questions so Madam can adapt explanations to your grade, board, and subjects. You can view and update these fields anytime in **Profile**.
- **Role & identity protection (`0016`):** Database column privileges, owner-scoped RLS, and an identity-guard trigger restrict students to reading and updating only their own learning fields. Server-controlled fields (`role`, `created_at`) cannot be modified by the client app.
- **IST daily visit attendance (`student_attendance`, `0011`):** When you open the app or bring it to the foreground while online, the app records at most **one app-visit row per India Standard Time (Asia/Kolkata) calendar day**. Attendance is **never sent to the AI**, is not proof of study duration or school attendance, and offline visits are not backfilled.
- **Retention:** Profile and attendance rows are restricted by owner-only RLS and retained until permanent account deletion, when they cascade-delete with your Auth user.

---

## 4. Saved lessons, Homework & private Deepa Memory (`0012`–`0015`)

All three study stores are **local-first**, stored on your device in an owner-scoped Hive box (`deepa_study_v1`) with an offline outbox, and synced privately to Supabase under owner-only RLS when cloud sync is configured.

### Explicitly saved lessons (`study_pages`, `0012`)
- Opening a page or chatting does **not** automatically add it to Saved lessons. A lesson snapshot is saved only when you choose **Save lesson** and confirm.
- Saved snapshots contain title, subject, page number (when available), extracted page text, AI explanations, and the visible successful user/assistant conversation turns at the time of saving. Saving again updates that snapshot.
- Opening a saved lesson does not trigger a new AI request. You can search, read, and individually delete saved lessons at any time.
- Original PDF/photo files are not backed up by Saved lessons. In builds without cloud configuration, saved lessons stay on your device only and are not automatically uploaded to a new account.

### Homework & local MCQ grading (`homework_tasks`, `0013`–`0014`)
- Homework packs (written practice and 5-question MCQ packs with study suggestions and selected answers) are accepted and submitted explicitly, separately from ordinary chat history.
- Photos are never stored in homework records.
- **Local MCQ grading:** Checking MCQ answers and retrying practice questions runs **100% locally on your device** without calling `teacher-ai` or consuming AI quota.

### Automatic private Deepa Memory & opt-in memory Q&A (`study_memories`, `0015`)
- To help you review what you studied, AI Teacher automatically records compact summaries of lesson explanations, questions, answers, and homework activity in **Deepa Memory** (separate from explicitly saved lessons).
- Deepa Memory never stores original photo/PDF blobs, auth tokens, passwords, or payment details.
- Records sync privately to your Supabase account under owner-only RLS when cloud is configured (otherwise they remain on your device). You can inspect or delete entries under **Profile → Deepa Memory**.
- **Opt-in memory Q&A:** Ordinary page/lesson chats **never** automatically inject past Deepa Memory entries into AI prompts. Past memories are retrieved for AI answers **only** when you explicitly ask a question inside **Deepa Memory**.

---

## 5. Server AI quota ledger & usage analytics (`0017`)

- **Server quota ledger (`teacher_ai_requests`):** Every AI call goes through the authenticated `teacher-ai` Edge Function, which validates your Supabase JWT and atomically reserves scan/doubt credits in the server-owned, RLS-protected `teacher_ai_requests` table using daily limits in Asia/Kolkata (IST).
- **1-day replay cache:** To prevent double-charging on retried requests, `teacher_ai_requests` temporarily caches the successful response text for up to **1 day** (`24 hours`). Cached response text older than 1 day is cleared opportunistically on that user's next quota reservation (not via a background TTL deletion scheduler).
- **Usage analytics (`ai_usage`):** Stores non-content usage metrics (operation type, token counts, timestamps) for app analytics and cost visibility. It never grants entitlement or quota.
- **Retention:** Both `teacher_ai_requests` and `ai_usage` rows are tied to your user ID and cascade-delete automatically when your account is permanently deleted.

---

## 6. Google Play Billing & purchase verification (`0018`)

- Subscriptions (`ai_teacher_premium_monthly`, `ai_teacher_premium_yearly`) are billed and processed securely by **Google Play**. AI Teacher never receives or stores your card, UPI, or bank credentials.
- Purchasing requires a recoverable signed-in account (Google or email), not anonymous guest mode. The app sends a one-way SHA-256 hash of `ai-teacher:<Supabase UUID>` as Google Play's `obfuscatedExternalAccountId` to bind the purchase to your account.
- Our server (`verify-purchase`) validates receipts with the Google Play Android Developer API, updates your `subscriptions` status, and stores a **SHA-256 hash of the purchase token** in the server-only `play_purchase_claims` registry so a receipt cannot be claimed by another account.
- Verified Play premium runs on a 15-minute verified lease refreshed on authenticated activity after 5 minutes.
- Deleting your AI Teacher account removes `subscriptions` and `play_purchase_claims` from Supabase, **but does not cancel recurring Google Play billing** (see Section 9).

---

## 7. Remote configuration (`pulse.json` & `app_config`)

- The app fetches a public, read-only `pulse.json` configuration file to check for app updates, maintenance screens, notices, and feature availability. No personal data is transmitted when fetching `pulse.json`.
- When cloud-configured, the app also reads public runtime settings (such as free daily limits, maintenance banner, and notice text) from Supabase `app_config`.

---

## 8. Local diagnostics, AI output flags & encrypted backups

- **Crash & error diagnostics (`smart_crash_diagnostics_kit`):** App errors and breadcrumbs are recorded locally in an offline ring-buffer on your device, with automatic scrubbing of API keys, Bearer tokens, and email addresses. Diagnostics are **never uploaded automatically**; they leave your device only if you explicitly copy or share a debug log from **Settings**.
- **AI output flag reports (`smart_legal_consent_kit`):** You can flag inaccurate or inappropriate AI answers directly in the app. Flag reports stay locally on your device unless you choose to share them.
- **Password-encrypted offline JSON backups (`local_vault_backup`):** From **Settings → Backup & Restore**, you may export a password-encrypted JSON backup of your local app preferences/vault data to a file location you choose. Because exported backup files are stored and managed by you outside AI Teacher's servers, **deleting your cloud account cannot remotely erase exported backup files**—delete them manually from your device or cloud drive if you no longer want them.

---

## 9. Sign-out, Remove Device Cache & Permanent Account Deletion (`0019`)

In **Settings**, AI Teacher clearly separates non-destructive sign-out, device-only cache removal, and permanent cloud account deletion:

| Action in Settings | Confirmation | Cloud account & cloud rows | This device's local cache (`deepa_study_v1`) | Reversible? |
| --- | --- | --- | --- | --- |
| **Sign-out & device cache → Keep cache & sign out** | Dialog choice | Unchanged (not deleted) | Retained on device, hidden from other accounts | Yes for Google/email accounts; guest sessions may not be recoverable |
| **Sign-out & device cache → Remove cache** | Warning + type `DELETE` | Unchanged (never sends cloud row deletes) | Purges exact-owner Hive envelope (records + outbox), scoped legacy keys & duplicate preferences, then signs out | Local unsynced edits are permanently lost; cloud-synced data remains until deleted |
| **Delete account** | Warning + type `DELETE` (active verified session) | Calls parameterless `delete_own_account()` targeting only `auth.uid()` | Purges exact-owner local cache after confirmed cloud deletion (with durable startup recovery if interrupted) | **No — permanent and irreversible** |

### What **Delete account** deletes, anonymizes, or leaves unaffected

- **Deleted immediately in Supabase (by cascade from `auth.users`):**
  - Authentication account, sessions, identities, and MFA factors (`auth.users` cascades)
  - Student profile (`profiles`)
  - Subscriptions (`subscriptions`) and Play purchase-token hash claims (`play_purchase_claims`)
  - Explicitly saved lessons (`study_pages`)
  - Homework tasks & MCQ packs (`homework_tasks`)
  - Private Deepa Memory (`study_memories`)
  - Server AI quota reservations & any <1-day cached replay text (`teacher_ai_requests`)
  - AI usage analytics (`ai_usage`)
  - IST daily visit attendance (`student_attendance`)
- **Anonymized (personal linkage removed):**
  - Promo-code creator/redeemer actor references on `promo_codes` are set to `NULL` so non-owner promo definitions stay intact without identifying your account.
- **Not erased automatically / requires separate user action:**
  - **Google Play subscriptions:** Deleting your app account does **not** cancel recurring billing. Cancel separately in **Google Play → Payments & subscriptions → Subscriptions**.
  - **Other devices' offline caches:** Offline copies stored on other phones/tablets are not remotely wiped; use **Remove cache** or uninstall the app on those devices.
  - **Exported encrypted JSON backups** (`local_vault_backup`) and **original photos/PDFs** in your device storage remain untouched.
  - **Device OS backups & upstream provider logs:** Standard OS backup copies and any external AI provider operational logs are outside this device's local purge; logical deletion on device is not forensic flash erasure.

Step-by-step bilingual instructions (including what to do if you uninstalled the app) are published at:  
**https://keshab1997.github.io/ai-teacher/delete-account/**

---

## 10. Data retention summary

| Data category | Where stored | Retention |
| --- | --- | --- |
| Profile (`display_name`, `class_level`, `language`, `board`, `subjects`) & IST attendance | Supabase (`profiles`, `student_attendance`) | Until account deletion |
| Saved lessons, Homework & Deepa Memory | Local Hive (`deepa_study_v1`) + Supabase (`study_pages`, `homework_tasks`, `study_memories`) | Until you delete individual items, remove device cache, or delete your account |
| AI quota reservations (`teacher_ai_requests`) | Supabase (server-owned) | Usage row until account deletion; cached response text cleared opportunistically after 1 day |
| AI usage counters (`ai_usage`) | Supabase | Until account deletion |
| Play purchase claims (`play_purchase_claims`) & subscriptions | Supabase | Until account deletion (Google Play retains its own purchase records) |
| Local crash diagnostics & AI output flag reports | On device only | Retained locally until cleared, app data wiped, or uninstalled |
| Exported encrypted JSON backups | User-managed file location | Controlled solely by the user |

---

## 11. Contact & support

If you have questions about this Privacy Policy, your data, or account deletion, please reach the developer via the published project repository and issue tracker:

- **Repository & Support:** https://github.com/Keshab1997/ai-teacher
- **Issue Tracker:** https://github.com/Keshab1997/ai-teacher/issues  
  *(Please do not post passwords, auth tokens, purchase tokens, or private personal data in public issues.)*
