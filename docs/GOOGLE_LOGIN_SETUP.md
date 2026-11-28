# Google sign-in (students) — 5-minute setup

The app side is **already built and tested**. What is left is telling Supabase
which Google OAuth client to trust. Supabase reports
`external_google_enabled: false`, so the "Continue with Google" button will show
*"Google sign-in is not switched on for this project yet"* until you do this.

You need **one** Google OAuth client (a **Web** client — not Android).

## 1. Create the OAuth client (Google Cloud Console)

1. <https://console.cloud.google.com/apis/credentials> → pick (or create) a
   project. The Firebase project `ai-teacher-fac7c` works — pick the same one.
2. First time only: **Configure consent screen** → *External* → app name
   `AI Teacher`, your email, scopes `email`, `profile`, `openid` → save.
   (While in *Testing* mode only accounts you add under **Test users** can sign
   in — add your own, or press **Publish app** when you are ready for students.)
3. **Create credentials → OAuth client ID → Web application**
   - Name: `AI Teacher (Supabase)`
   - **Authorized redirect URI** — paste exactly:
     ```
     https://juiyiicxicjghbeoacff.supabase.co/auth/v1/callback
     ```
   - Authorized JavaScript origins: not needed.
4. Copy the **Client ID** and **Client secret**.

## 2. Paste them into Supabase

Dashboard → **Authentication → Sign In / Providers → Google** → toggle on:

| field | value |
| --- | --- |
| Client ID | `….apps.googleusercontent.com` |
| Client secret | `GOCSPX-…` |
| Skip nonce check | leave off |

Press **Save**. Redirect URLs are *already* configured for this project:

```
com.keshabstudios.aiteacher://login-callback     ← the app's deep link
```

## 3. Test it

Open **Settings → My account → Continue with Google** (or the first-launch
account screen). The browser opens, you pick a Google account, the app comes
back on its own and the account card shows your Gmail address.

## If something goes wrong

| what you see | meaning |
| --- | --- |
| "Google sign-in is not switched on for this project yet" | Step 2 not done (or client ID/secret wrong) |
| `redirect_uri_mismatch` in the browser | the redirect URI in Google must be exactly `https://juiyiicxicjghbeoacff.supabase.co/auth/v1/callback` |
| "Access blocked: app not verified" | the consent screen is in *Testing* — add your account under **Test users** |
| App opens but still shows the sign-in form | the deep link did not arrive; check that the APK is the one built after this change (the manifest has `com.keshabstudios.aiteacher://login-callback`) |

## Why this is safe

The app never sees your Google secret; the code exchange happens between
Supabase and Google. The student's app only receives a Supabase JWT, and the
same `is_premium()` / `is_admin()` checks apply as with email sign-in.

## Also worth flipping on

**Authentication → Sign In / Providers → Anonymous sign-ins** — the guest mode
("Continue as guest") needs it. It is currently **off** in this project, which is
why a guest can browse but cannot call the AI until they sign in.
