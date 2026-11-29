# AI Teacher — security & anti-patch notes

New builds send every AI operation through Supabase `teacher-ai`. The function
validates the JWT with Auth, derives the user ID, atomically reserves quota, then
calls Hub with server-only credentials. No direct-client/legacy fallback is
selected by production configuration. An explicitly injected Hub client remains
a test seam, not a build option.

## Server quota policy (0017)

- `teacher_ai_requests` is a separate RLS-protected, server-owned ledger.
  Client-writable `ai_usage` is analytics only and never grants quota.
- Per-user advisory transaction locks prevent concurrent overspending; unique
  request/session-action IDs and payload hashes prevent duplicate dispatch.
- Daily limits use Asia/Kolkata. `is_admin(user)` and `is_premium(user)` are
  evaluated in trusted SQL. Admins/premium have unlimited app-level quota.
  All users still obey maintenance/AI shutdown and Hub/provider ceilings.
- Inspection and its first explanation share one scan credit within 30 minutes
  (at most two bounded calls). Manual subject selection without inspection uses
  one scan. Follow-ups, homework generation and explicit memory retrieval use
  one doubt. Ordinary chats do not retrieve memories.
- Dispatched/unknown/failed upstream attempts retain their reservation; this
  prevents unlimited free upstream retries. Local reading, recording, free
  grading and local retry loops never invoke or debit this gate.
- Successful response replay is limited to one day. Older cached response text
  is cleared opportunistically on that user's next reservation, not by a TTL
  deletion scheduler. Usage rows remain until account deletion cascades.
- Clients cannot choose model, tools, provider or token budget. Requests are
  bounded to 6 MiB / 80 messages / one inline JPEG or PNG / 120k text characters;
  output is capped at 2048 tokens. External image URLs are rejected.
- `verify_jwt=false` at the Edge gateway is intentional for signing-key
  compatibility: the handler itself validates every JWT via Auth `getUser`.
  Missing credentials/auth/database failures are fail-closed.

## Rollout status

The gate and migration are deployed. Both backend Hub secret names have been
confirmed present (values were not retrieved). The owner reports that the new
app/setup works and the old client token has been revoked; Hub-side revocation
is owner-reported, not independently verified by this repository's tooling.

The legacy `explain` route is now a deployed HTTP 410 tombstone, with no Auth,
database or upstream/provider calls. Its source is also replaced so an ordinary
redeploy cannot reopen the old route. `verify_jwt=false` on this tombstone only
allows all callers to receive the upgrade notice; it grants no AI access.
Old app versions must upgrade. The supported route remains `teacher-ai`.
Purchase verification hardening is implemented in migration 0018 and the
verifier/client wiring. The Play credential secret name has since been confirmed present, but actual
Google permission/authentication and real-store acceptance remain pending; see [Play setup and lifecycle](docs/PLAY_BILLING_SETUP.md). Play premium
is a 15-minute verified lease, refreshed on activity after five minutes; refunds
are not instant RTDN notifications. Trusted non-Play/admin grants retain their
previous policy. Automated quota/admin/kill-switch tests do not
replace full real-account acceptance testing of those boundaries.

Tests (isolated, never use the fixture in a live application DB):

```bash
PGLITE_MODULE=file:///var/tmp/profile-security/node_modules/@electric-sql/pglite/dist/index.js node tool/test_teacher_gate.mjs
# npm install --prefix /var/tmp/teacher-gate-tests tsx
/var/tmp/teacher-gate-tests/node_modules/.bin/tsx supabase/tests/teacher_gate_handler_test.ts
flutter test test/server_ai_transport_test.dart
```

## Account deletion (0019) & P0-05 privacy disclosures

Settings distinguishes keep-cache sign-out, exact-owner device purge and account
deletion. Destructive actions require a warning followed by typed confirmation.
The parameterless self-delete RPC rejects missing identity and is granted only
to authenticated callers; its target is always `auth.uid()`. Account-owned app
rows cascade, while promo actor references are anonymized. No real account was
deleted during implementation. Local writes/sync are frozen and epoch guards
reject late responses before owner-specific Hive/outbox/legacy cleanup. A durable
retry marker handles local failure; recovered cleanup is not proof of a completed
cloud deletion. Exported backups, external/provider logs and other devices'
offline copies are not erased by this device's cleanup. Google Play billing must
be cancelled separately. See [lifecycle and deferred acceptance](docs/ACCOUNT_DELETION.md).

**P0-05 status (implemented in repo):**
- Full privacy, retention, provider-processing, local diagnostics, and encrypted-backup
  disclosures are published in [`PRIVACY_POLICY.md`](PRIVACY_POLICY.md).
- Branded bilingual (বাংলা + English) static pages are implemented under `site/`
  (`site/index.html`, `site/privacy/index.html`, `site/delete-account/index.html`)
  for automatic GitHub Pages deployment via `.github/workflows/publish-landing.yml`:
  - `https://keshab1997.github.io/ai-teacher/privacy/`
  - `https://keshab1997.github.io/ai-teacher/delete-account/`
  - No unauthenticated/fake web deletion form is rendered; the deletion page
    directs users to the authenticated in-app `delete_own_account()` flow or
    reinstall + sign-in / published repository support channel.

**Remaining owner-only actions before Play Store release:**
- Replace the placeholder `support@example.com` (in `lib/app_config.dart` and
  below) with the final production support email.
- Paste the live `/privacy/` and `/delete-account/` URLs into Play Console
  (App content → Privacy policy & Data safety → Account deletion URL) once
  `publish-landing.yml` deploys from `main`.
- Complete deferred real-device account-deletion acceptance (disposable test
  accounts) and Play internal/license-tester billing acceptance.

## Learning-profile permissions

Migration `0016_profile_role_lockdown.sql` restricts authenticated profile writes
at the database boundary. Students may read their own row and insert/update
learning fields (`display_name`, `class_level`, `language`, `board`, `subjects`).
`role` and `created_at` are not client-writable, and client profile deletion is
not granted. Each allowed operation is also owner-scoped by RLS.

The `id` column is included in INSERT/UPDATE grants solely to preserve the
existing PostgREST upsert payload. An invoker trigger rejects any actual ID,
role or creation-time change by `authenticated`/`anon`; the same-ID upsert is
allowed. This trigger is defence in depth, not a substitute for column grants.
Service-role operations and trusted server-side provisioning remain available;
an admin signed in through a client still cannot directly edit role fields.
Do not reapply old broad grants without reapplying this hardening migration.

Run the isolated PostgreSQL-engine regression suite (no live credentials):

```bash
npm install --prefix /var/tmp/profile-security @electric-sql/pglite@0.6.1
PGLITE_MODULE=file:///var/tmp/profile-security/node_modules/@electric-sql/pglite/dist/index.js \
  node tool/test_profile_security.mjs
```

The runner creates a fresh in-memory PostgreSQL instance, applies the migration
twice and checks allowed profile edits/upserts, denied role/identity changes,
RLS isolation, stale column grants, admin gating and trusted provisioning. Never
run its fixture against an application database. Live verification should read
privilege/policy/trigger metadata, not attempt privilege changes on real users.

## Ship checklist

See [server credential setup and staged rollout](docs/AI_KEY_HUB_SETUP.md).
Never commit credentials, service-role keys, Play service account JSON or build
signing keys. This repository is public. All client configuration is recoverable.
Obfuscation is not an entitlement boundary.

## Reporting

Found something? Replace placeholder `support@example.com` with the final
production support email before publishing, or report non-sensitive issues via
https://github.com/Keshab1997/ai-teacher/issues (never post credentials, tokens,
or private user data publicly).
