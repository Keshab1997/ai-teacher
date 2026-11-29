# AI Key Hub — trusted server setup

## Credentials (dashboard only, never paste them into chat)

1. Sign in to the [Hub dashboard](https://ai-key-hub-pi.vercel.app).
2. Register a **new backend-only** Connected App; do not reuse the old client
   app's exposed token. Restrict providers/models and keep central spend limits.
3. In Supabase Edge Function Secrets for the app project, set
   `TEACHER_HUB_APP_ID` and `TEACHER_HUB_TOKEN` to this new credential.
4. Provider API keys stay in Hub, never in Flutter or this repository.

## Deploy

Apply migration `0017_teacher_ai_gate.sql`, then deploy `teacher-ai` with
`verify_jwt=false`. The handler validates the bearer JWT using Auth `getUser`
itself (do not remove that validation). `index.ts` imports `handler.ts`; when
using a deployment API accepting one source string, bundle these two modules.
Missing Hub secrets cause `server_not_configured` without an upstream call.

The proxy uses the permanent Hub URL and forwards only messages and server-owned
budget/feature options. `reserve_teacher_ai` is service-role-only. Admin identity
comes from `is_admin(user_id)` in the database, never from the app's admin unlock.

## Client configuration

Only public Supabase configuration belongs in a new build:

```bash
flutter run \
  --dart-define=SUPABASE_URL='https://<app-project>.supabase.co' \
  --dart-define=SUPABASE_ANON_KEY='<public anon key>'
```

`AI_HUB_TOKEN`, `AI_HUB_APP_ID`, `AI_BACKEND` and `AI_EXPLAIN_ENDPOINT` no longer
select production AI routing. The manual Android workflow no longer forwards a
Hub token. No app build should contain the backend credential.

## Rollout record

- Backend secret names confirmed present; owner reports new app working.
- Owner reports old client token revoked (not independently Hub-verified).
- Legacy `explain` deployed as a no-upstream HTTP 410 tombstone; matching source
  prevents accidental restoration on redeploy. `teacher-ai` was not changed.

## Staged rollout checklist

1. Deploy gate/schema and install the new backend credential.
2. Human runs the manual CI workflow, builds and distributes the new app.
3. Verify a normal account's daily scan/doubt rejection, two concurrent requests
   near its limit, a verified admin beyond those limits, kill switch denial for
   that admin, and an explicit memory/homework request. Confirm local reading,
   recording, MCQ grading and grading retries work without AI/network.
4. Verify account switching clears quota display and refuses stale answers.
5. **After the new build is effective**, revoke the old embedded app token in
   Hub. Old app versions may lose AI access; communicate the required upgrade.
6. Retire the legacy Supabase `explain` route once no supported client needs it.
   Do not report complete bypass closure while that independent path remains.
7. Remove obsolete repository token variables/settings in a separately approved
   cleanup. Do not put the backend token into GitHub client-build variables.

Unlimited admin quota means no app-level daily ceiling. It never bypasses
maintenance, the global AI switch, Hub request quotas, provider budgets or
provider failures. Purchase verification hardening remains a separate task.
