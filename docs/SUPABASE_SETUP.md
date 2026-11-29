# Supabase — live deployment & setup checklist (AI Teacher)

Live status for project **AI Teacher** plus the exact checklist for recreating
or auditing the backend. Never paste or commit secret values.

## Project

| Field | Value |
|---|---|
| Name | **AI Teacher** |
| Ref | `juiyiicxicjghbeoacff` |
| URL | `https://juiyiicxicjghbeoacff.supabase.co` |
| Region | `ap-northeast-1` (Tokyo) |
| Plan | Free |
| Postgres | 17 |

Client-visible keys (safe to ship; RLS + Edge Functions are the boundary):

* legacy `anon` JWT → repository **variable** `SUPABASE_ANON_KEY`
* `sb_publishable_...` → alternative for new SDKs
* `service_role` / `sb_secret_...` → **never** in the app; used only by Supabase
  and trusted Edge Functions.

## Auth providers (live status)

| Setting | Live value | Notes |
|---|---|---|
| `external_google_enabled` | `true` | Google OAuth + PKCE (`com.keshabstudios.aiteacher://login-callback`); see [`docs/GOOGLE_LOGIN_SETUP.md`](GOOGLE_LOGIN_SETUP.md) |
| `external_anonymous_users_enabled` | `true` | Guest sessions receive a real Supabase user JWT so server-side quota checks work; Play purchases still require a recoverable signed-in account |
| Email + Password | `true` | Confirmation & recovery redirect to `https://keshab1997.github.io/ai-teacher/verify/` |

## Database migrations (applied through `0019_account_deletion_boundary`)

All SQL migrations live in `supabase/migrations/` and can be applied to a fresh
project via `supabase db push`:

| Migration | Summary |
|---|---|
| `0001_ai_teacher.sql` | Core tables (`profiles`, `subscriptions`, `study_pages`, `ai_usage`), RLS policies, `is_premium()`, initial `delete_own_account()` |
| `0002_admin.sql` | `profiles.role`, `is_admin()`, `app_config`, `promo_codes`, `redeem_promo()`, admin stats/user/subscription RPCs |
| `0003_admin_console.sql` | Admin console RPCs (`admin_users_page()`, `admin_list_subscriptions()`, `admin_usage_daily()`, `admin_usage_top_users()`, `admin_dashboard()`) |
| `0004_grants_and_trigger.sql` | Table/function grants for `anon`/`authenticated`/`service_role` + `handle_new_user()` trigger |
| `0005_admin_allowlist.sql` | `public.admin_emails` allowlist (RLS enabled, no client policies) auto-promoting allowlisted emails on signup |
| `0006_client_usage_insert.sql` | Owner-scoped analytics insert policy on `ai_usage` (analytics only; never grants quota) |
| `0007_api_key_pool.sql` – `0010_drop_api_key_pool.sql` | Historical key-pool rollout, lockdown, and full removal (`0010` drops `api_keys` — AI Key Hub owns all provider keys) |
| `0011_student_profile_attendance.sql` | `profiles.board`, `profiles.subjects`, `student_attendance` (1 row per IST day via `mark_student_present()`) |
| `0012_saved_conversations.sql` | `study_pages.messages` JSONB array for explicitly saved lesson turns |
| `0013_homework_tasks.sql` – `0014_mcq_homework.sql` | `homework_tasks` written + 5-question MCQ packs (`study_suggestions`, `selected_answers`) graded locally |
| `0015_study_memories.sql` | `study_memories` automatic private Deepa Memory (owner-only RLS, no raw photos/PDFs/tokens) |
| `0016_profile_role_lockdown.sql` | Column-level privilege lockdown + `guard_student_profile_identity()` trigger blocking client edits to `role`, `id`, `created_at` |
| `0017_teacher_ai_gate.sql` | Server-owned `teacher_ai_requests` quota ledger, `teacher_gate_status()`, `reserve_teacher_ai()` (advisory locks, IST daily limits, 1-day replay cache) |
| `0018_play_purchase_binding.sql` | `play_purchase_claims` SHA-256 purchase-token hash registry, `subscriptions.play_verified_at`, `apply_verified_play()`, 15-minute verified Play lease in `is_premium()` |
| `0019_account_deletion_boundary.sql` | Hardened parameterless `delete_own_account()` (`SECURITY DEFINER`, empty `search_path`, `authenticated` only, cascades account rows & sets `promo_codes` actor FKs to `NULL`) |

## Edge Functions (4 deployed)

| Slug | Gateway `verify_jwt` | Purpose | Required secrets |
|---|---|---|---|
| `teacher-ai` | `false` (intentional; handler verifies bearer JWT via Auth `getUser`) | Authenticated AI proxy: validates user JWT, atomically reserves quota via `reserve_teacher_ai`, forwards bounded payloads to AI Key Hub | `TEACHER_HUB_APP_ID`, `TEACHER_HUB_TOKEN` |
| `verify-purchase` | `false` (intentional; handler verifies bearer JWT via Auth `getUser`) | Verifies Google Play subscription receipts against Android Publisher API, checks `obfuscatedExternalAccountId`, binds SHA-256 token hash via `apply_verified_play` | `PLAY_SERVICE_ACCOUNT_JSON`, `PLAY_PACKAGE_NAME` |
| `admin-config` | `true` | Only writer of `app_config`; re-checks `is_admin()` | — |
| `explain` | `false` | **Retired HTTP 410 tombstone** (`legacy_endpoint_retired`). Zero Auth, DB, or upstream calls; kept in source so ordinary redeploys cannot reopen the legacy spend path | None |

Notes:
- Edge Functions use `npm:` imports (e.g. `npm:@supabase/supabase-js@2`). Keep
  the `npm:` form; legacy `esm.sh` / `deno.land/x` imports boot-fail on this
  runtime.
- When deploying multi-file functions (`teacher-ai/index.ts` + `handler.ts`,
  `verify-purchase/index.ts` + `service.ts` + `policy.ts`) via an API accepting
  one source string, bundle the local modules together.

## Edge Function secrets (confirmed present — values never stored in git)

| Name | Status | Purpose |
|---|---|---|
| `TEACHER_HUB_APP_ID` | Confirmed present | Backend-only AI Key Hub Connected App ID used by `teacher-ai` |
| `TEACHER_HUB_TOKEN` | Confirmed present | Backend-only AI Key Hub token used by `teacher-ai` (never in client builds) |
| `PLAY_SERVICE_ACCOUNT_JSON` | Confirmed present | Google Play service-account JSON for `verify-purchase` (real Play Console permission & license-tester acceptance still pending; see [`docs/PLAY_BILLING_SETUP.md`](PLAY_BILLING_SETUP.md)) |
| `PLAY_PACKAGE_NAME` | Confirmed present (`com.keshabstudios.aiteacher`) | Expected Android application ID enforced server-side by `verify-purchase` |

Legacy `GEMINI_API_KEY` is **not needed**—all provider API keys stay in AI Key
Hub, and the legacy `explain` route is permanently retired as HTTP 410.

## Repository variables (GitHub → Settings → Secrets and variables → Actions)

- Production client builds require only public `SUPABASE_URL` and
  `SUPABASE_ANON_KEY` (plus optional `WELCOME_VIDEO_URL`).
- `AI_EXPLAIN_ENDPOINT` is retained only for compatibility/tests and is ignored
  by production AI routing (`ServerAiTransport` always calls
  `<SUPABASE_URL>/functions/v1/teacher-ai`).
- Never place `TEACHER_HUB_TOKEN`, `service_role`, or
  `PLAY_SERVICE_ACCOUNT_JSON` into GitHub client-build variables or `--dart-define`.

## App-side wiring

* `SupabaseSessionService` (`lib/services/supabase_session.dart`) handles Google
  OAuth + PKCE, email/password, and anonymous guest sessions, refreshes expiring
  JWTs with epoch guards, and coordinates safe account deletion/cache purge.
* `ServerAiTransport` (`lib/services/server_ai_transport.dart`) sends every AI
  operation to `teacher-ai` with the user's bearer JWT and idempotent request IDs.
* Admin console: `Admin gate → Admin sign-in` → server checks `is_admin()` on
  every RPC and `admin-config` call.

## Admin allowlist note

`public.admin_emails` holds allowlisted admin emails so `handle_new_user()`
promotes them to `role = 'admin'` on signup. To add another admin manually from
the SQL Editor (service/postgres role only—client updates to `profiles.role` are
blocked by migration `0016`):

```sql
insert into public.admin_emails (email, note) values ('someone@example.com', 'co-admin');
update public.profiles p set role = 'admin'
  from auth.users u
 where u.id = p.id and lower(u.email) = 'someone@example.com';
```

## Smoke tests

```bash
BASE=https://juiyiicxicjghbeoacff.supabase.co
KEY=<anon jwt>

# 1. Public runtime config is readable without a user session
curl -s "$BASE/rest/v1/app_config?select=*" -H "apikey: $KEY"

# 2. teacher-ai enforces user JWT authentication (401 without a valid user JWT)
curl -i -s -X POST "$BASE/functions/v1/teacher-ai" -H "apikey: $KEY" \
  -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' -d '{}'

# 3. Retired explain route returns HTTP 410 tombstone (legacy_endpoint_retired)
curl -i -s -X POST "$BASE/functions/v1/explain" -H 'Content-Type: application/json' -d '{}'
```

## Hosted landing pages (`site/` → GitHub Pages)

`.github/workflows/publish-landing.yml` copies `site/` into the root of the
`gh-pages` branch whenever `main` updates `site/**` and after every web-preview
deploy (without disturbing `preview/<branch>/`):

| Source file | Live URL | Purpose |
|---|---|---|
| `site/index.html` | `https://keshab1997.github.io/ai-teacher/` | Branded bilingual landing hub (Web Preview, Privacy, Account Deletion, Verify, GitHub) |
| `site/privacy/index.html` | `https://keshab1997.github.io/ai-teacher/privacy/` | Complete bilingual Privacy Policy matching `PRIVACY_POLICY.md` |
| `site/delete-account/index.html` | `https://keshab1997.github.io/ai-teacher/delete-account/` | Play Store Data Safety Account & Data Deletion guide (verified in-app `delete_own_account()` flow; no fake web form) |
| `site/verify/index.html` | `https://keshab1997.github.io/ai-teacher/verify/` | Supabase email-confirmation & password-reset landing page with Android deep link (`com.keshabstudios.aiteacher://login-callback`) |

Auth URL configuration on `juiyiicxicjghbeoacff`:

```
site_url      = https://keshab1997.github.io/ai-teacher/verify/
redirect URLs = https://keshab1997.github.io/ai-teacher/verify/,
                com.keshabstudios.aiteacher://login-callback,
                https://github.com/Keshab1997/ai-teacher
```
