-- 0026: `hub_web_search_enabled` — who runs Deepa's live lookup.
--
-- false (and the fallback when the row cannot be read): the function's own
-- Google News RSS grounding (0022), six cited headlines, ~6 s.
-- true: the AI Key Hub searches instead — `web_search: true` on the ai-chat
-- payload makes it use Gemini's native Google Search grounding on a Google
-- key (its own free search otherwise) and return `web_search` + `sources`
-- with the answer. Measured 2026-12-01: the Madhyamik 2027 routine question
-- got the full subject-wise schedule with 9 real sources in 8.5 s, where the
-- RSS path only said "not yet announced". Default on; the owner turns it off
-- in *App config → Real-time answers (Deepa)*.

alter table public.app_config
  add column if not exists hub_web_search_enabled boolean not null default true;
