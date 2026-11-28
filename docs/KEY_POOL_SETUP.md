# AI key pool — the QuizBaaz "AI Book Buddy" way

AI Teacher uses **exactly the same engine** as QuizBaaz's AI Book Buddy:
[`smart_ocr_ai_bridge`](https://github.com/Keshab1997/smart_ocr_ai_bridge) +
[`admin_api_key_manager`](https://github.com/Keshab1997/admin_api_key_manager).
One key pool in Firestore, on-device OCR, and the same "text first, vision only
when needed" routing — so a textbook page costs a fraction of a vision call.

## Which backend answers?

`AiTeacherService` builds a chain (`ChainedTeacherBackend`) at startup:

| `AI_BACKEND` define | Order |
|---|---|
| `auto` *(default)* | device key pool → `explain` Edge Function, when the pool holds a healthy key; otherwise server first |
| `pool` | server → device key pool (QuizBaaz-style: pool is the workhorse, server is the safety net) |
| `server` | `explain` Edge Function only (patch-proof, needs `GEMINI_API_KEY`) |

A failing backend falls through to the next one — **except** `premium_required`,
which is returned to the UI immediately so the device pool can never be used to
dodge the paywall.

Usage is counted either way: the Edge path writes `ai_usage` server-side, and the
pool path reports its own call through `UsageReporter` (RLS: `insert own usage`),
so the admin **Usage** tab shows both.

## Adding a key (no server secret needed)

### Option A — in the app (the normal way)

Settings → Admin → **Admin sign-in** → **API keys** → *API key pool* → **Add key**
→ provider `Google AI Studio` (or OpenRouter) → paste the key → **Test** → save.
Every device picks it up in seconds, and the same pool is what the OCR bridge
uses.

Requirements: Firebase configured in the build (the CI APK now gets
`FIREBASE_*` from repository variables) + Firestore rules deployed +
Anonymous sign-in enabled in Firebase (read access) + the `admin` custom claim
for writing new keys.

### Option B — straight from the Firebase console

Firestore → collection **`admin_api_keys`** → *Add document* (any id) with:

| Field | Type | Example |
|---|---|---|
| `name` | string | `Gemini main` |
| `key` | string | `AIza…` (the Gemini API key) |
| `baseUrl` | string | `https://generativelanguage.googleapis.com/v1beta` |
| `model` | string | `gemini-2.0-flash` |
| `provider` | string | `google` |
| `isActive` | boolean | `true` |
| `priority` | number | `1` |
| `usageCount` | number | `0` |
| `errorCount` | number | `0` |
| `addedBy` | string | `keshab` |
| `createdAt` | timestamp | now |
| `updatedAt` | timestamp | now |

For OpenRouter use `baseUrl = https://openrouter.ai/api/v1`,
`model = openai/gpt-4o-mini`, `provider = openrouter`.

## The honest tradeoff (same as QuizBaaz F1)

`firestore.rules` lets **any signed-in device read the pool** — the OCR bridge on
the phone needs the key to call the provider directly. Any key a device can read
can be extracted, so:

* treat pool keys as **revocable, rate-limited, free-tier** keys;
* keep the expensive long-lived key in the **Supabase secret**
  (`GEMINI_API_KEY`) behind the `explain` function, and use `AI_BACKEND=server`
  when you want the strict, patch-proof path;
* rotate a leaked key **at the provider**, not by flipping `isActive`.

Both paths coexist: the pool keeps the app working before any server secret is
set, the Edge Function keeps it safe once you have one.
