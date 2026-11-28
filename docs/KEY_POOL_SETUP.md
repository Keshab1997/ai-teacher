# AI key pool — where the keys live (and why)

Two pools exist, and only one of them is needed:

| Pool | Where | Status |
| --- | --- | --- |
| **Supabase pool** (`public.api_keys`) | your Supabase project | **the one to use** — writing works immediately for the admin |
| Firestore pool (`admin_api_key_manager`) | Firebase `admin_api_keys` | optional legacy path; writes need a Firebase `admin` custom claim |

Why the move: the `admin_api_key_manager` kit writes to Firestore, and Firestore
rules in this repo only allow writes when the Firebase token carries
`admin: true`. That claim can only be minted with the Firebase Admin SDK, and the
anonymous Firebase user the rules also want cannot be created either (Anonymous
sign-in is off, and App Check is enforced). Result: "Add key" failed with a
permission error no matter how correct the key was.

Supabase already knows who the admin is — `profiles.role = 'admin'` — so the pool
moved there. `supabase/migrations/0007_api_key_pool.sql` is the whole story:
the admin console writes rows, every signed-in device reads only `is_active`
rows, and `record_api_key_result()` bumps usage or cools a key down.

## Adding a key (works today, no server secret)

Settings → Admin → **Enter console** (no password again if you are already
signed in) → **API key pool** → **Add key** → provider *Gemini* → paste the key
from <https://aistudio.google.com/apikey> → **Save** → **Test**.

That is all. The next scan explains the page with your key:

* the app tries keys in `priority` order (lower first),
* a failing key gets a 2-minute cooldown so it is skipped,
* usage and error counts are stored per key, so the pool screen shows which key
  is carrying the load.

Get a free key: <https://aistudio.google.com/apikey> (Gemini free tier is enough
for a classroom-sized test).

## Which backend answers?



`AiTeacherService` builds a chain (`ChainedTeacherBackend`) at startup:

| `AI_BACKEND` define | Order |
|---|---|
| `auto` *(default)* | Supabase key pool → `explain` Edge Function → Firestore pool |
| `pool` | Supabase key pool first, then the server (QuizBaaz-style: the pool is the workhorse) |
| `server` | `explain` Edge Function only (patch-proof, needs `GEMINI_API_KEY`) |
| `firestore` | server → Firestore pool (the old order) |

A failing backend falls through to the next one — **except** `premium_required`,
which is returned to the UI immediately so the device pool can never be used to
dodge the paywall.

Usage is counted either way: the Edge path writes `ai_usage` server-side, and the
pool path reports its own call through `UsageReporter` (RLS: `insert own usage`),
so the admin **Usage** tab shows both.

