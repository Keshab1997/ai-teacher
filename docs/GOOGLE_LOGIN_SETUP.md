# Google sign-in & guest auth (students) — setup & live status

## Live status (`juiyiicxicjghbeoacff`)

Both student auth providers are **already enabled** on the live Supabase project
(`https://juiyiicxicjghbeoacff.supabase.co`):

| Provider setting | Live status | Notes |
| --- | --- | --- |
| `external_google_enabled` | **`true`** | Google OAuth + PKCE active with deep link `com.keshabstudios.aiteacher://login-callback` |
| `external_anonymous_users_enabled` | **`true`** | Guest mode ("Continue as guest") active; creates an authenticated guest JWT for `teacher-ai` quota checks |

> **Important notes before public launch:**
> - If your Google Cloud OAuth consent screen is still in **Testing** mode,
>   only accounts listed under **Test users** can sign in; switch it to
>   **In production** (Publish app) before opening Google login to all students.
> - Google Play subscriptions (`verify-purchase`) require a recoverable signed-in
>   account (Google or email + password), not anonymous guest mode.

Keep the steps below as the reproducible setup runbook for a fresh Supabase
project or when rotating OAuth credentials.

---

## 1. Create the OAuth client (Google Cloud Console)

You need **one** Google OAuth client (a **Web** client — not Android):

1. Open <https://console.cloud.google.com/apis/credentials> → pick (or create) a
   project (e.g. `ai-teacher-fac7c`).
2. First time only: **Configure consent screen** → *External* → app name
   `AI Teacher`, support email, scopes `email`, `profile`, `openid` → save.
   Publish the consent screen when ready for general students (and link
   `https://keshab1997.github.io/ai-teacher/privacy/` as the privacy policy URL).
3. **Create credentials → OAuth client ID → Web application**
   - Name: `AI Teacher (Supabase)`
   - **Authorized redirect URI** — paste exactly:
     ```
     https://juiyiicxicjghbeoacff.supabase.co/auth/v1/callback
     ```
   - Authorized JavaScript origins: not needed.
4. Copy the **Client ID** and **Client secret**.

## 2. Configure Supabase Auth

Dashboard → **Authentication → Sign In / Providers → Google** → toggle on
(`external_google_enabled: true`):

| field | value |
| --- | --- |
| Client ID | `….apps.googleusercontent.com` |
| Client secret | `GOCSPX-…` |
| Skip nonce check | leave off |

Press **Save**. Confirm **Authentication → URL Configuration → Redirect URLs**
includes the app deep link and hosted verification page:

```
com.keshabstudios.aiteacher://login-callback
https://keshab1997.github.io/ai-teacher/verify/
```

## 3. Test it

Open **Settings → My account → Continue with Google** (or the first-launch
account screen). The browser opens, you pick a Google account, the app comes
back on its own via `com.keshabstudios.aiteacher://login-callback`, and the
account card shows your Gmail address.

## If something goes wrong

| what you see | meaning |
| --- | --- |
| "Google sign-in is not switched on for this project yet" | `external_google_enabled` is off on that Supabase project, or Client ID/secret is missing |
| `redirect_uri_mismatch` in the browser | the redirect URI in Google Cloud must be exactly `https://juiyiicxicjghbeoacff.supabase.co/auth/v1/callback` |
| "Access blocked: app not verified" | the Google OAuth consent screen is still in *Testing* — add your test Gmail under **Test users** or publish the app |
| App opens but still shows the sign-in form | the deep link did not arrive; verify the installed build declares `com.keshabstudios.aiteacher://login-callback` in `AndroidManifest.xml` |

## Why this is safe

The app never sees your Google client secret; the OAuth PKCE code exchange
happens between Supabase Auth and Google. The student's device only receives a
Supabase JWT, which `teacher-ai`, `verify-purchase`, and RLS policies verify
server-side (`is_premium()`, `is_admin()`, `auth.uid()`).

## Anonymous sign-ins (guest mode)

On the live project `juiyiicxicjghbeoacff`, **Authentication → Sign In /
Providers → Anonymous sign-ins** is already **enabled**
(`external_anonymous_users_enabled: true`). For a fresh Supabase project, turn
it on so students tapping **Continue as guest** receive a valid authenticated
Supabase JWT for server-gated `teacher-ai` daily free quota (while keeping in
mind that guest sessions cannot buy Play subscriptions and may not be
recoverable after sign-out unless linked to email/Google).
