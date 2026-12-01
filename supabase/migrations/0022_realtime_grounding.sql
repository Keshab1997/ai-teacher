-- AI Teacher — real-time grounding (Deepa answers "today" questions)
--
-- Deepa is a teacher, not a time traveller: it had no clock and no news, so
-- "মাধ্যমিক ২০২৭-এর রুটিন কবে?" was answered from stale memory. 0022 gives the
-- Edge Function the two things it needs to be honest about *now*:
--
--   * app_config.realtime_search_enabled — the owner's kill switch for the live
--     news lookup (costs a web fetch per time-sensitive doubt). On by default;
--     turning it off leaves today's date and the calendar in place.
--   * app_config.board_calendar_bn / _en — the exam calendar the school/board
--     published, authored by the owner in App config. It is authoritative and
--     is preferred over anything scraped.
--
-- ai_search_cache stores one row per normalised query (sha256 hex) so a burst
-- of students asking the same exam question costs one fetch, not hundreds.
-- Its payload is a GroundResult JSON. Only the Edge Function (service role)
-- touches it: RLS on, no policies, every client grant revoked.
--
-- Idempotent: safe to apply twice. Check:
--   PGLITE_MODULE=… node tool/test_realtime_grounding.mjs   (isolated engine,
--   never a live project).

alter table public.app_config
  -- Deepa real-time: live-news lookup switch + the owner's exam calendar
  add column if not exists realtime_search_enabled boolean not null default true,
  add column if not exists board_calendar_bn text not null default '',
  add column if not exists board_calendar_en text not null default '';

comment on column public.app_config.realtime_search_enabled is
  'Deepa looks up live news for time-sensitive doubts (today/routine/result/weather). Off = date + calendar only.';
comment on column public.app_config.board_calendar_bn is
  'Exam calendar (Bengali) authored by the owner. Authoritative: beats any scraped date.';
comment on column public.app_config.board_calendar_en is
  'Exam calendar (English) authored by the owner. Used when the student writes in English.';

create table if not exists public.ai_search_cache (
  query_hash text primary key,
  engine text not null default 'google_news_rss',
  result jsonb not null,
  fetched_at timestamptz not null default now()
);

alter table public.ai_search_cache enable row level security;
revoke all on public.ai_search_cache from public, anon, authenticated;

create index if not exists ai_search_cache_fetched_at_idx
  on public.ai_search_cache (fetched_at desc);
