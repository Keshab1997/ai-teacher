# Play purchase verification — setup and acceptance

## Status

Migration 0018 and the hardened `verify-purchase` / AI sync integration are
live. The app's new billing adapter must be built/distributed before its
server-verified callbacks/account binding take effect. Live metadata before
migration showed zero Play subscription rows and zero duplicate token groups;
no real student subscription was reassigned by this migration.

`PLAY_SERVICE_ACCOUNT_JSON` was initially absent; its secret name is now
confirmed present after owner setup. Its value was not retrieved. Real Play API
permissions/authentication, acknowledgement and license-test purchase acceptance
are pending, deferred by the owner until the remaining work is batched.
No secret values were retrieved, no Google key created, no paid purchase made,
and no Play Console or monetisation switch changed by the agent.

## Credentials — never paste the JSON into chat

1. Use the Google Cloud project intended for this app. Enable the **Google Play
   Android Developer API** (Android Publisher API).
2. Create/select a dedicated service account. In Play Console **Users and
   permissions**, invite its email with access only to the relevant app and
   the financial/order/subscription permissions needed to view and manage
   purchases. Google Cloud IAM alone does not grant Play Console access.
3. If using a JSON key, create/download it privately, then add its entire JSON as
   `PLAY_SERVICE_ACCOUNT_JSON` in Supabase Edge Function Secrets. Keep the file
   out of the repository/chat/screenshots. Follow your key-retention policy and
   rotate if exposed.
4. `PLAY_PACKAGE_NAME` must equal `com.keshabstudios.aiteacher` exactly. This is
   checked by the verifier, not selected by client input.
5. Products must be configured/active in Play Console:
   `ai_teacher_premium_monthly` and `ai_teacher_premium_yearly`.

Direct project secrets page:
https://supabase.com/dashboard/project/juiyiicxicjghbeoacff/functions/secrets

## Trust and lifecycle

- Purchase requires a recoverable signed-in app account, not anonymous mode.
- `PurchaseParam.applicationUserName` is SHA-256 of `ai-teacher:<Supabase UUID>`.
  Play's verified `obfuscatedExternalAccountId` must match it. Receipts from
  older apps without that binding are only accepted for their pre-existing
  trusted subscription owner; never first-claim an unbound receipt.
- A separate RLS-protected hash registry retains each token's ownership when
  the user's current receipt changes. A service-only atomic RPC rejects a
  second account, stale verification results and database grant failures.
- Only exact allowlisted products from the configured package are accepted.
  A single verified line item must match the requested product and have finite
  expiry. Active/grace/cancelled-but-still-paid time grants access; expired,
  hold, paused and pending states do not. Cancellation is not immediate expiry.
- Required Play acknowledgement succeeds before the subscription grant. Client
  store completion happens only after verified active success. Verification or
  completion failure does not optimistically unlock; restore can retry.
- Freshness: access to Play premium expires 15 minutes after verification even
  if the user does not return. On authenticated app refresh / paid AI activity,
  the server revalidates receipts older than five minutes. No RTDN/webhook or
  scheduled job has been deployed. Refund/revocation detection is bounded by
  this lease and Play API propagation, not instant. Expiry checks still apply.
- Outages cannot renew a lease: after expiry the account gets only ordinary
  free quota unless the independently verified admin/manual entitlement allows
  more. Non-Play manual/promo grants retain their existing expiry semantics.
- The billing stream is serialized and account-scoped. Unknown products and
  unrelated restore events cannot finish a pending purchase. Older transaction
  timestamps cannot satisfy a new buy. Overlapping purchase/restore attempts
  are rejected; buy timeout is three minutes. Late receipts still verify but
  do not turn an earlier timeout into local success. Restore has a three-second
  collection window because the plugin exposes no end-of-restore event; late
  verified receipts may require another refresh/restore for UI feedback.
- Secrets/receipts/provider exception bodies are not logged. `verify_jwt=false`
  at the gateway is deliberate; the handler validates bearer JWTs using Auth.

## Required real-store acceptance before marking P0-03 complete

Use Play internal testing and license testers, not a fake local callback:

- New monthly/yearly purchase: verify signed-in account, server state/expiry,
  acknowledgement and paid AI beyond free quota.
- Reinstall and same-account restore; cancel and retain paid time until expiry.
- Reject wrong product/package, copied token on another app account, unbound
  legacy receipt without trusted owner, pending purchase and expired receipt.
- Exercise grace/hold/pause, accelerated test renewal, expiry, refund/revoke.
  Check that stale verification cannot extend access past its lease.
- Network/Google/DB failure before verification or acknowledgement: no false
  premium; restore recovers once service returns. Concurrent receipt attempts
  never create a second owner.
- Switch accounts while purchase/restore/verification is in flight. No premium,
  quota cache, receipt or late answer may transfer to the next user.
- Confirm admin unlimited quota (still subject to AI shutdown/provider limits),
  manual grants and free local reading/recording/grading remain unchanged.

Run migration tests in an isolated PostgreSQL engine only:

```bash
PGLITE_MODULE=file:///var/tmp/p0-profile-tests/node_modules/@electric-sql/pglite/dist/index.js node tool/test_play_binding.mjs
/var/tmp/teacher-gate-tests/node_modules/.bin/tsx supabase/tests/play_purchase_policy_test.ts
flutter test test/billing_service_test.dart test/server_ai_transport_test.dart
```

Deploy `verify-purchase/index.ts` with its `service.ts` / `policy.ts` modules and
`teacher-ai/index.ts` with `handler.ts`. A deployment API accepting only one
source string must bundle the local modules. Never restore the retired
`explain` endpoint to work around a verification error.
