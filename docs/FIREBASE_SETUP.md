# Firebase setup — admin key pool

The student app only needs Supabase. Firebase exists here for **one** thing:
the Firestore-backed API key pool from `admin_api_key_manager` (add / disable /
rotate keys, per-key cooldowns, error logs, free-model explorer).

Firebase is **optional at build time** — no `google-services.json` is required,
because the app passes `FirebaseOptions` itself from `--dart-define` values.

---

## 1. Register the Android app

Firebase console → **Project settings** (⚙️) → **Your apps** → **Add app → Android**

| Field | Value |
|---|---|
| Android package name | `com.keshabstudios.aiteacher` |
| App nickname | `AI Teacher (Android)` |
| Debug signing certificate SHA-1 | *leave empty for now* (only needed for Google Sign-In / App Check) |

→ **Register app** → **Download `google-services.json`**

**Do not commit that file.** It is already in `.gitignore`.

## 2. Turn on what the key pool needs

1. **Build → Firestore Database → Create database**
   - Mode: **Production**
   - Location: `asia-south1` (Mumbai) — closest to your users
2. **Build → Authentication → Get started → Sign-in method → Anonymous → Enable**
   (rules require `request.auth != null`, so the pool is never public)
3. Deploy the rules from this repo:
   ```bash
   firebase deploy --only firestore:rules
   ```

## 3. Give the app the five values

Project already registered: **`ai-teacher-fac7c`** (Spark plan, package
`com.keshabstudios.aiteacher`).

From `google-services.json` → `client[0]`:

| dart-define | where it comes from |
|---|---|
| `FIREBASE_API_KEY` | `api_key[0].current_key` |
| `FIREBASE_PROJECT_ID` | `project_info.project_id` |
| `FIREBASE_APP_ID` | `client[0].client_info.mobilesdk_app_id` |
| `FIREBASE_MESSAGING_SENDER_ID` | `project_info.project_number` |
| `FIREBASE_STORAGE_BUCKET` | `project_info.storage_bucket` |

Locally, keep them in a gitignored `firebase_defines.json` (an
`firebase_defines.example.json` is committed as the template):

```bash
flutter run --dart-define-from-file=firebase_defines.json
```

### CI variables (GitHub → Settings → Secrets and variables → Actions → **Variables**)

`.github/workflows/manual-build.yml` already forwards these into `dart-defines`:

| Variable name | Value |
|---|---|
| `FIREBASE_API_KEY` | `AIza…` |
| `FIREBASE_PROJECT_ID` | `ai-teacher-fac7c` |
| `FIREBASE_APP_ID` | `1:391906082627:android:…` |
| `FIREBASE_MESSAGING_SENDER_ID` | `391906082627` |
| `FIREBASE_STORAGE_BUCKET` | `ai-teacher-fac7c.firebasestorage.app` |

These are **identifiers, not secrets** — they ship inside every APK. They live in
Actions *variables* rather than *secrets* for two reasons: the repo stays free of
`google-services.json`, and a reusable-workflow call cannot read the `secrets`
context inside its `with:` block (GitHub fails the run with
`Unrecognized named-value: 'secrets'`).
(`GOOGLE_SERVICES_JSON_BASE64` also exists as an input if you ever need the file
itself for a Firebase product that requires it.)

`test/firebase_config_test.dart` asserts the exact values above map to the right
`FirebaseOptions`, so a typo in a secret shows up as a red test rather than an
empty key pool.

## 4. Make yourself the pool admin

```bash
# 1. run the app once so an anonymous user exists
# 2. give that uid the admin claim
firebase auth:set-custom-claims <uid> '{"admin": true}'
```
Without the claim the admin console can *read* keys but Firestore will reject
writes — which is exactly the intended failure.

## 5. First key

Admin console → **API keys** → **+** → pick provider
(`google` → Gemini, `openrouter`, or `custom` for any OpenAI-compatible URL) →
paste the key → **Test** → **Save**.

The moment it saves, every device receives it over the Firestore listener and
`smart_ocr_ai_bridge` starts using it for the on-device scan → explain path.

---

## Where the keys actually live (read this before launch)

| Key | Lives in | Readable by a patched APK? |
|---|---|---|
| Gemini/OpenRouter keys in the Firestore pool | Firestore, read by the app | **Yes** — the client must be able to read them to call the model. That is why the pool exists for rotation, not secrecy. Any key that leaks is auto-deactivated after 3 auth failures. |
| `GEMINI_API_KEY` of the `explain` Edge Function | Supabase secrets | **No.** This is the key that should carry production traffic — see `SECURITY.md`. |

So: **Firestore pool = convenience + failover during development.**
**Edge Function = the paid, patch-proof path in production.**
Ship with `--dart-define=AI_EXPLAIN_ENDPOINT=https://<project>.supabase.co/functions/v1/explain`.
