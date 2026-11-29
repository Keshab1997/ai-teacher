-- 0008 — the runtime control plane.
--
-- Everything a student sees that Keshab should be able to change **without
-- shipping a new APK** lives in this one row. Before this migration the app had
-- a `RemoteAppSettings` model that nothing but the admin screen ever read: the
-- limits were compile-time constants in `AppConfig` and the feature switches
-- were never consulted. These columns are what the app now actually reads.
--
-- Semantics, deliberately blunt so the UI stays simple:
--   free_scans_per_day  = -1 → unlimited for everyone, 0 → feature locked
--   ai_enabled          = false → every AI screen closes (cost kill switch)
--   premium_enabled     = false → paywall hidden, stores offering nothing
--   paywall_enabled     = false → paywall copy visible but purchase buttons off
--
-- Idempotent: safe to re-run on a project that already has the table.

alter table public.app_config
  -- AI / cost switches
  add column if not exists ai_enabled boolean not null default true,
  add column if not exists ai_enabled_notice_en text not null default '',
  add column if not exists ai_enabled_notice_bn text not null default '',

  -- monetisation switches (free-first launch: both default to off)
  add column if not exists premium_enabled boolean not null default false,
  add column if not exists paywall_enabled boolean not null default false,

  -- home screen copy
  add column if not exists home_title_en text not null default '',
  add column if not exists home_title_bn text not null default '',
  add column if not exists home_tagline_en text not null default '',
  add column if not exists home_tagline_bn text not null default '',

  -- auth screen copy
  add column if not exists auth_title_en text not null default '',
  add column if not exists auth_title_bn text not null default '',
  add column if not exists auth_subtitle_en text not null default '',
  add column if not exists auth_subtitle_bn text not null default '',
  add column if not exists guest_login_enabled boolean not null default true;

comment on column public.app_config.ai_enabled is
  'Cost kill switch. false closes every AI entry point in the app.';
comment on column public.app_config.free_scans_per_day is
  'Free scans per student per day. -1 = unlimited, 0 = locked.';
comment on column public.app_config.premium_enabled is
  'Show the Premium tab and sell anything at all. Sheets reads these flags.';

-- Re-assert the read grant: students fetch this row before they have a session.
grant select on public.app_config to anon, authenticated;
