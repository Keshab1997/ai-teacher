-- 0023: service_role has no default table privileges in this project.
--
-- Every table an Edge Function touches with SUPABASE_SERVICE_ROLE_KEY needs an
-- explicit grant. 0022 revoked the client grants on ai_search_cache and relied
-- on a default that does not exist here: the cache upsert failed with
-- "permission denied", the error was swallowed, and the cache stayed empty. The
-- same default had been assumed for app_config, which teacher-ai (grounding
-- settings) and admin-config (console save) both read and write with the
-- service role — the first silently answered from defaults, the second could
-- only answer write_failed.
--
-- No client (anon/authenticated) gets anything here: both tables stay reachable
-- from the app only through the functions and RPCs that already gate on admin.

grant select, insert, update on public.ai_search_cache to service_role;
grant select, insert, update on public.app_config to service_role;
