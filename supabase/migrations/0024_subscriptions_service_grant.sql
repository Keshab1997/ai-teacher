-- 0024: verify-purchase reads and updates `subscriptions` with the service role.
--
-- This project gives service_role no default table privileges (see 0023), so
-- service.ts failed on its very first lookup and every Play purchase answered
-- `verification_storage_unavailable` before Google Play was even asked;
-- teacher-ai's Play re-verify (authenticate → subscriptions) was skipped too.
-- Rows are still only ever inserted through `apply_verified_play` (security
-- definer); nothing here reaches anon or authenticated.
--
-- Idempotent (grant is idempotent). Check:
--   PGLITE_MODULE=… node tool/test_service_role_grants.mjs   (isolated engine,
--   never a live project).

grant select, update on public.subscriptions to service_role;
