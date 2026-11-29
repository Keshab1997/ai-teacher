-- 0010 — the key pool is gone; AI Key Hub is the only key owner.
--
-- `0007` put a provider-key pool in this project (public.api_keys,
-- api_key_stats, record_api_key_result) because the admin UI needed somewhere to
-- paste a Gemini key. `0009` then had to lock it down after it turned out every
-- anonymously-signed-in student could read a live key out of it.
--
-- Both problems disappear with the pool. Keshab already runs a separate AI Key
-- Hub project which owns the provider keys, rotates them, enforces per-app
-- quotas and does failover. The app has talked to it since the Hub migration
-- (`HubTeacherBackend` → `{hub}/functions/v1/ai-chat`, authenticated with a
-- revocable x-app-id / x-app-token pair). No Dart code has referenced
-- `api_keys` in that time — the pool was write-only decoration that leaked.
--
-- So: no second place to configure a key, and no table that can leak one.
--
-- Applied to `juiyiicxicjghbeoacff` on 2026-11-29. `0007` stays in the tree as
-- history: a fresh project runs 0001→0010 and ends up with no pool at all.

drop view if exists public.api_key_stats;
drop function if exists public.record_api_key_result(uuid, boolean, text);
drop function if exists public.record_api_key_result(uuid, boolean, text, integer);
drop table if exists public.api_keys;

comment on schema public is
  'AI Teacher. Provider API keys are NOT stored here — they live in the '
  'separate AI Key Hub project and reach the app through the ai-chat function.';
