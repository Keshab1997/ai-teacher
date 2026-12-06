-- 0027: `syllabus_override` — the owner's edit of the bundled NCTB textbook
-- contents (`assets/syllabus/nctb.json`), so a wrong or missing chapter list
-- is fixed from the admin console without a release.
--
-- Same JSON shape as the asset: {"books":[…],"remove":["id"]}. A book whose
-- `id` matches a bundled one replaces it (chapters and all); a new `id` is
-- appended; `remove` drops one. Empty string (the default) = bundled list
-- only. The app treats a broken override as "no override" and logs it, so a
-- typo can never blank the screen.
--
-- Edited in *App config → Book contents (NCTB সূচিপত্র) override*; the
-- `admin-config` function carries the key (ALLOWED_KEYS) and students pick it
-- up on the next launch or resume through `RemoteConfigService`.

alter table public.app_config
  add column if not exists syllabus_override text not null default '';

comment on column public.app_config.syllabus_override is
  'JSON {books:[…], remove:[id]} with the same shape as assets/syllabus/nctb.json; empty = bundled contents only';

-- Re-assert the read grant: students fetch this row before they have a session.
grant select on public.app_config to anon, authenticated;
