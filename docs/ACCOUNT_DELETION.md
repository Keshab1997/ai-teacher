# Account deletion and device-data lifecycle (P0-04 / P0-05)

## Implemented policy

Settings exposes **Sign-out & device cache** and **Delete account** separately.
The existing account-screen sign-out button opens the same choice:

- **Keep cache & sign out** retains the account's offline records/outbox on this
  device, hidden from other accounts. This is not deletion. Guest identities
  may not be recoverable after sign-out.
- **Remove cache** shows a separate warning and typed `DELETE` confirmation.
  It discards this account's local saved lessons, homework, automatic memory
  and pending outbox, then signs out. It never sends cloud row deletions. It
  remains usable with an expired/offline session; server logout is best effort.
- **Delete account** requires a warning followed by typed `DELETE`, using the
  current authenticated session. No user ID typed into a form becomes the RPC
  target. An expired session must first refresh successfully; an account change
  aborts the operation. Passwords are never requested or stored by this flow.

Neither operation cancels Google Play billing. The UI directs users to Google
Play → Payments & subscriptions. It also warns about irreversible loss of
unsynced work, exported backups and other devices' offline copies.

## Server boundary

Migration `0019_account_deletion_boundary.sql` keeps a parameterless
`delete_own_account()` SECURITY DEFINER RPC with an empty search path. It derives
its target solely from `auth.uid()`, rejects missing identity, and grants
execution only to `authenticated` (including authenticated guest sessions),
not the anonymous database role or service-role caller.

Live metadata verified that the app account-owned FKs cascade: profile,
subscriptions, saved study pages, AI usage, attendance, homework, study memory,
AI request reservations/cached answers and Play purchase claims. Auth's own
identity/session/MFA FKs also cascade. Promo-code creator/redeemer actor FKs
become NULL; non-owner promo definitions are not deleted. No real account was
deleted to test this migration.

## Local boundary and recovery

1. An identity lock prevents login/refresh/OAuth completions and automatic
   anonymous session creation during closure. Auth writes are epoch-checked and
   serialized so a late refresh cannot restore signed-out credentials.
2. Each store invalidates its generation, cancels retry timers, waits for local
   writes, and rejects further edits/sync/download completions while paused.
   An HTTP request already sent retains its original JWT; it cannot be retargeted
   to a new account. Server cascades/FKs prevent post-deletion reattachment.
3. The device persists an owner-scoped cleanup intent before irreversible work.
   Successful cloud deletion clears the local session, then removes that owner's
   exact Hive envelope (records and outbox together), scoped legacy keys and
   duplicate preference copies. Hive is compacted/flushed. This is logical
   deletion, not a claim of forensic secure erasure on flash/OS backups.
4. Failure before confirmed cloud success does not show a success message.
   Normal HTTP failures resume the existing account; a lost response can mean
   the server already deleted it, so the UI explicitly says to sign in/retry.
5. A pending local cleanup marker is retried before normal app startup; failure
   keeps automatic new sessions blocked and Settings offers retry. A crash with
   only a cleanup intent can result in local purge without proving cloud deletion;
   recovery is not proof that the server operation completed. A dismissible
   Settings notice explains this after a recovered cleanup. Cloud deletion may
   need to be retried after signing in. Client/server deletion is not a single
   distributed transaction.
6. Account transitions reset the tab subtree to discard account-specific UI state.
   Profile/attendance and billing/quota listeners also clear their in-memory
   identity-specific state. Normal local data writes still remain local-first.

Only exact owner keys are removed. Another account's cache, unrelated device-only
records and unscoped legacy device data are preserved; they cannot safely be
attributed to the deleted account. This operation does not delete original
photo/PDF files in the user's document library, exported files/backups, copies
on other devices, or provider-side operational logs. Other devices may retain
offline cache until the user removes it.

## Privacy disclosures & hosted static pages (P0-05 — implemented)

- **Full policy & retention/backup disclosures:** [`PRIVACY_POLICY.md`](../PRIVACY_POLICY.md)
  documents every shipped data surface (page scans/PDFs/voice doubts, student
  profile & IST attendance, saved lessons, homework & local MCQ grading, private
  Deepa Memory & opt-in Q&A, `teacher_ai_requests` 1-day replay cache, Play
  Billing token-hash binding, local diagnostics/AI output flags, exported
  encrypted backups, and the exact delete/anonymize/unaffected boundary).
- **Hosted bilingual (বাংলা + English) GitHub Pages:**
  - `site/privacy/index.html` → `https://keshab1997.github.io/ai-teacher/privacy/`
  - `site/delete-account/index.html` → `https://keshab1997.github.io/ai-teacher/delete-account/`
  - `site/index.html` → `https://keshab1997.github.io/ai-teacher/`
  - Deployed automatically to `gh-pages` by `.github/workflows/publish-landing.yml`
    when merged to `main`.
- **Honest external deletion guidance:** `site/delete-account/index.html`
  deliberately does **not** render a fake or unauthenticated web deletion form.
  It explains the verified in-app flow (`Settings → Delete account → type DELETE`),
  provides an **Open AI Teacher** deep link
  (`com.keshabstudios.aiteacher://login-callback`) plus APK/Play links if
  uninstalled so the user can sign in and trigger verified `delete_own_account()`,
  compares Delete account vs Remove cache vs Keep cache & sign out, lists what
  is deleted vs anonymized vs unaffected, and points users who cannot access the
  app to the published repository support channel.

## Verification and pending owner-only release actions

Automated tests use mock HTTP and isolated temporary Hive/PostgreSQL databases:

```bash
flutter test test/account_deletion_test.dart test/account_data_actions_test.dart test/auth_screen_test.dart
PGLITE_MODULE=file:///var/tmp/p0-profile-tests/node_modules/@electric-sql/pglite/dist/index.js node tool/test_account_deletion.mjs
```

The SQL fixture models FK cascades; the live metadata check is separate. Never
run fixture deletion tests in the application database.

**Owner-only actions still required before store compliance can be marked done:**

1. **Production support email:** Replace placeholder `support@example.com`
   (in `lib/app_config.dart` and `SECURITY.md`) with the final monitored support
   email before publishing.
2. **Play Console URLs:** After merging to `main` and confirming
   `.github/workflows/publish-landing.yml` has published `gh-pages`, paste
   `https://keshab1997.github.io/ai-teacher/privacy/` and
   `https://keshab1997.github.io/ai-teacher/delete-account/` into Play Console
   (App content → Privacy policy & Data safety → Account deletion URL) and
   update `AppConfig.privacyPolicyUrl` if switching the in-app link to the
   hosted page.
3. **Real-device & Play license-tester acceptance (deferred by owner):** Test
   real-device/manual account deletion, failure/retry, account switching, and
   Play premium purchase/restore/refund flows using disposable test accounts and
   Play internal/license testers; deleting the app account must not be mistaken
   for cancelling billing.
