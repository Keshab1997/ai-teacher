-- 0009 — close the api_keys leak.
--
-- `0007` created the key pool with this read policy:
--
--     create policy "read active keys" on public.api_keys
--       for select using (is_active or is_admin());
--
-- The intent was "a signed-in device picks up the active provider key", so a
-- patched APK could not mint its own. In practice it did the opposite: because
-- the app signs **every** student in anonymously on first launch, "authenticated"
-- is effectively "anyone with the APK". Any of them could
-- `select * from api_keys` and walk away with a live provider key. The row was
-- real: an active OpenRouter key was sitting in it, readable.
--
-- The feature that needed this is gone — no Dart code references `api_keys` at
-- all since the move to AI Key Hub; provider keys live in the Hub now. So the
-- pool keeps its admin write path (0007's `admins write keys`) and loses the
-- student read path entirely.
--
-- Applied to project `juiyiicxicjghbeoacff` on 2026-11-29 together with:
--   * `is_active = false` on the leaked row (it must be rotated in the Hub too —
--     deactivating the row does not un-leak the key itself)
--   * RLS enabled on `api_key_stats`, which is a VIEW and had none.

drop policy if exists "read active keys" on public.api_keys;

-- Belt and braces: even if someone re-adds a permissive policy later, the
-- student-facing roles should not be able to read a secret column at all.
revoke select on public.api_keys from authenticated;

comment on table public.api_keys is
  'Admin-managed provider keys. Admin-only since 0009 — students reach providers '
  'through AI Key Hub and never read this table.';
