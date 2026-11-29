# AI Teacher — security & anti-patch notes

AI Teacher uses the central AI Key Hub as its primary model gateway. Provider
API keys stay in Hub-side storage and Edge Functions. The client sends a
per-app Hub token, which is revocable but **extractable from the APK**. Hub
quotas, provider allowlists and the connected-app kill switch are therefore
important controls; the token itself is not a secret once shipped.

## What is implemented

| Layer | Where | What it helps protect |
|---|---|---|
| **Central provider keys** | AI Key Hub dashboard + server-side Supabase functions | Raw Gemini/OpenRouter/provider keys are not stored in this app or shipped in its APK. |
| **Hub app limits** | AI Key Hub connected-app quota, provider allowlist and kill switch | Caps usage from a copied/rebuilt client and lets the app token be revoked. |
| **Hub token** | `AI_HUB_TOKEN` build define | A revocable client credential, **not** a provider key; assume it can be extracted and set conservative Hub limits. |
| **Legacy server entitlement** | `public.subscriptions` + `public.is_premium()` inside the old `explain` Edge Function | The Edge route checks entitlement server-side. It is a fallback, not the default route when Hub is configured. |
| **Purchase verification** | `supabase/functions/verify-purchase` (Play Developer API `subscriptionsv2`) | A fake purchase callback; entitlement is written only after Google confirms the token. |
| **Play Billing only** | `in_app_purchase` + `PlayBillingBackend` | Keeps the subscription flow on Google Play Billing. |
| **Admin RPCs** | `is_admin()` + `admin-config` Edge Function | Re-checks the JWT for admin-only settings and subscription operations. |
| **R8 / minify / shrinkResources** | `android/app/build.gradle.kts` release block | Raises the cost of basic string patching; it is not a security boundary. |
| **Local cache** | `SmartPaywallController` preferences | Offline convenience only, not proof of entitlement. |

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

## Important routing consequence

With Hub-first routing, calls answered by AI Key Hub **do not pass through the
legacy `explain` Edge Function's per-student premium check**. Hub quotas and the
app kill switch limit central spend, but they are not a substitute for checking
Play entitlement for each student. This was an intentional routing choice for
this integration. If strict server-side subscription enforcement is required
for every AI call, route the app through a trusted backend that verifies the
student and then proxies to AI Key Hub; do not expose a provider key or rely on a
client-only premium check.

AI Key Hub quota exhaustion and a disabled app are treated as terminal; the
client does not fall through to another backend and bypass those Hub controls.
Transient Hub/network errors may use the legacy Edge fallback when it is
configured. `AI_BACKEND=hub` disables that fallback; `AI_BACKEND=server` selects
the legacy route only.

## Ship checklist

1. Register `ai-teacher` in the AI Key Hub dashboard. Add provider keys there,
   restrict allowed providers/models, set a conservative daily quota, and keep
   the kill switch available.
2. Provide the generated per-app token to the approved build workflow as a
   secret. Do not commit it or put it in a tracked define file. Rotate/revoke it
   from the dashboard if a build is leaked.
3. Keep `PLAY_SERVICE_ACCOUNT_JSON` only in Supabase secrets; never in the repo.
4. Obfuscate release builds and keep `--split-debug-info` symbols out of git.
5. If strict per-student entitlement is required, make the Hub call from a
   trusted server path that validates the caller before proxying.

## Public repository

`Keshab1997/ai-teacher` is public. Assume all client code and any build-time
`--dart-define` value can be recovered from a compiled app. Keep provider API
keys and other long-lived secrets out of Dart, git and logs. The app token is
revocable and quota-limited, but should still be handled as sensitive build
configuration. `tool/preflight.py` and the repository secret guard help prevent
accidental commits; they cannot make an embedded client token secret.

## Reporting

Found something? `support@example.com` (replace before publishing).
