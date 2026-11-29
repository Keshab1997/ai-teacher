# Supabase — what is already deployed (AI Teacher)

Status as of the last deploy. This file is the checklist of what exists in the
project and what is still a manual switch in a dashboard.

## Project

| Field | Value |
|---|---|
| Name | **AI Teacher** |
| Ref | `juiyiicxicjghbeoacff` |
| URL | `https://juiyiicxicjghbeoacff.supabase.co` |
| Region | `ap-northeast-1` (Tokyo) |
| Plan | Free |
| Postgres | 17 |

Client-visible keys (safe to ship, RLS is the boundary):

* legacy `anon` JWT → repository **variable** `SUPABASE_ANON_KEY`
* `sb_publishable_...` → alternative for new SDKs
* `service_role` / `sb_secret_...` → **never** in the app; only Supabase itself
  and the Edge Functions use it.

## Database migrations (applied)

| Name | What it creates |
|---|---|
| `ai_teacher_core_schema` | `profiles`, `subscriptions`, `study_pages`, `ai_usage`, RLS policies, `is_premium()`, `delete_own_account()` |
| `ai_teacher_admin_layer` | `profiles.role`, `is_admin()`, `app_config`, `promo_codes`, `redeem_promo()`, `admin_stats()`, `admin_list_users()`, `admin_set_subscription()` |
| `ai_teacher_admin_console` | `admin_users_page()`, `admin_list_subscriptions()`, `admin_usage_daily()`, `admin_usage_top_users()`, `admin_dashboard()` |

The same SQL lives in `supabase/migrations/0001…0004` in the repo, so a fresh
project can be rebuilt with `supabase db push`. `0004_grants_and_trigger.sql`
is the one that is easy to forget: **RLS policies are not enough — `anon` /
`authenticated` / `service_role` also need table and function grants.**

## Edge Functions (deployed, all `verify_jwt = true`)

| Slug | Purpose | Needs |
|---|---|---|
| `explain` | AI madam: reads the page text/image, checks `is_premium()` + the daily meter, calls Gemini, writes an `ai_usage` row | `GEMINI_API_KEY` |
| `verify-purchase` | Verifies a Play subscription token against the Play Developer API and writes `subscriptions` | `PLAY_SERVICE_ACCOUNT_JSON`, `PLAY_PACKAGE_NAME` |
| `admin-config` | Only writer of `app_config`; re-checks `is_admin()` | — |

Note on imports: the functions use `npm:@supabase/supabase-js@2` / `npm:jose@5.9.6`.
The old `https://esm.sh/...` and `https://deno.land/x/...` imports boot-fail
(`BOOT_ERROR`) on this runtime — keep the `npm:` form.

## Secrets set

| Name | Value |
|---|---|
| `PLAY_PACKAGE_NAME` | `com.keshabstudios.aiteacher` |
| `GEMINI_MODEL` | `gemini-2.5-flash` |
| `GEMINI_API_KEY` | **not set, and not needed** — the app answers through AI Key Hub, which owns the provider keys. Only set this if you deliberately want the legacy `explain` function to work as a fallback (it returns `server_not_configured` without it) |
| `PLAY_SERVICE_ACCOUNT_JSON` | **todo** — service account with Play Console access |

## Repository variables (GitHub → Settings → Secrets and variables → Actions)

`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `AI_EXPLAIN_ENDPOINT`
(`https://juiyiicxicjghbeoacff.supabase.co/functions/v1/explain`) — these are
compiled into the APK as `--dart-define`s by `manual-build.yml`.

## App-side wiring

* `SupabaseSessionService` (`lib/services/supabase_session.dart`) signs in
  **anonymously** on first launch, caches the JWT in `SharedPreferences`,
  refreshes it when it expires, and hands it to `EdgeTeacherBackend`. The
  `explain` function needs a real user JWT — the anon key alone returns
  `401 invalid_token`.
* Admin console: `Admin gate → Admin sign-in (email + password)` → server checks
  `is_admin()` → Students / Plans / Usage tabs work.

## Still manual (dashboard switches)

1. **Authentication → Sign In / Providers → Anonymous sign-ins → Enable.**
   Without it `/auth/v1/signup` answers
   `422 anonymous_provider_disabled` and every AI call stays unauthorised.
2. **Become an admin.** `public.admin_emails` already holds
   `keshabsarkar2018@gmail.com`, and `handle_new_user()` promotes any account
   with an allowlisted email to `role = 'admin'` automatically. Two ways to get
   that account:

   * **Dashboard (no email needed):** Authentication → Users → *Add user* →
     `keshabsarkar2018@gmail.com` + password, tick **Auto Confirm User**. The
     trigger creates the profile as admin.
   * **In the app:** Admin gate → *First time? Create this account* → click the
     confirmation link in the email → sign in.

   Manual fallback / adding more admins:
   ```sql
   insert into public.admin_emails (email, note) values ('someone@example.com', 'co-admin');
   update public.profiles p set role = 'admin'
     from auth.users u
    where u.id = p.id and lower(u.email) = 'someone@example.com';
   ```
3. Optional: `Authentication → URL Configuration → Site URL` is still
   `http://localhost:3000`; set it to the Play/website URL when you have one.

## Smoke tests

```bash
BASE=https://juiyiicxicjghbeoacff.supabase.co
KEY=<anon jwt>

# config is readable without a session
curl -s "$BASE/rest/v1/app_config?select=*" -H "apikey: $KEY"

# functions are up and enforcing auth (401 invalid_token is the good answer)
curl -s -X POST "$BASE/functions/v1/explain" -H "apikey: $KEY" \
  -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' -d '{}'
```

## Email links land on our own page (not GitHub)

`site_url` used to point at the GitHub repo, so a sign-up mail dropped the
student on a code page. It now points at a page this repo publishes:

```
site_url      = https://keshab1997.github.io/ai-teacher/verify/
redirect URLs = https://keshab1997.github.io/ai-teacher/verify/,
                com.keshabstudios.aiteacher://login-callback,
                https://github.com/Keshab1997/ai-teacher
```

* Source: `site/verify/index.html` (Bangla first, English underneath).
* Published by `.github/workflows/publish-landing.yml` into the root of the
  `gh-pages` branch, which GitHub Pages serves. It re-runs after every
  web-preview deploy, so the page cannot go missing.
* The page has three states: verified, link expired/already used, and password
  reset. On Android it also offers **"অ্যাপে ফিরে যান"**, which opens
  `com.keshabstudios.aiteacher://login-callback`. When Supabase includes
  `access_token` in the redirect, the app adopts that session on launch, so a
  student who just confirmed their email is signed in without retyping it.
