-- AI Teacher — device-reported AI usage (key-pool path)
--
-- The server-gated `explain` function writes its own `ai_usage` row. When the
-- answer comes from the device key pool (`admin_api_key_manager`, the QuizBaaz
-- "AI Book Buddy" pattern) nothing would be counted, so the app reports the call
-- itself through `UsageReporter`. Rows are limited to the caller's own user id.
--
-- Analytics only: entitlement is never decided from anything the client writes.

drop policy if exists "insert own usage" on public.ai_usage;
create policy "insert own usage" on public.ai_usage
  for insert with check (auth.uid() = user_id);

grant insert on public.ai_usage to authenticated;
grant usage on sequence public.ai_usage_id_seq to authenticated;
