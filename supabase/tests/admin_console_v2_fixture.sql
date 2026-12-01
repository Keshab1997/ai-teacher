-- ISOLATED TEST DATABASE ONLY. The runner creates a fresh in-memory engine.
-- Fail closed if pointed at a database containing an application profile table.
--
-- A miniature of the Supabase project: the three client roles, the `auth`
-- schema with `auth.uid()` and a `auth.users` table that has an email column
-- (the console reads sign-in emails from there), plus the tables 0020_admin_
-- console_v2.sql touches, `is_admin()` and `is_premium()`.
do $$ begin
  if to_regclass('public.profiles') is not null then
    raise exception 'Refusing admin console fixture on an existing app database';
  end if;
end $$;

create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;

create schema auth;
create schema extensions;

create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

grant usage on schema auth, public, extensions to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;

-- Supabase's auth.users: the only place an email lives. --------------------
create table auth.users (
  id uuid primary key,
  email text,
  created_at timestamptz not null default now()
);

-- Application tables touched by the console RPCs. --------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text,
  class_level text,
  language text not null default 'bn' check (language in ('bn', 'en')),
  created_at timestamptz not null default now(),
  role text not null default 'student' check (role in ('student', 'admin')),
  board text not null default '',
  subjects text[] not null default '{}'
);
alter table public.profiles enable row level security;
create policy "own profile" on public.profiles for all
  using (auth.uid() = id) with check (auth.uid() = id);
grant select, insert, update, delete on public.profiles to authenticated;
grant all on public.profiles to service_role;

create table public.subscriptions (
  user_id uuid primary key references auth.users (id) on delete cascade,
  plan_id text not null,
  platform text not null default 'play' check (platform in ('play', 'promo', 'manual')),
  purchase_token text,
  is_active boolean not null default true,
  expires_at timestamptz,
  updated_at timestamptz not null default now(),
  play_verified_at timestamptz
);
alter table public.subscriptions enable row level security;
grant select on public.subscriptions to authenticated;
grant all on public.subscriptions to service_role;

create table public.study_pages (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null default '',
  subject text not null default '',
  source text not null default 'scan' check (source in ('scan', 'pdf')),
  page_number int,
  extracted_text text not null default '',
  explanation text not null default '',
  created_at timestamptz not null default now()
);
alter table public.study_pages enable row level security;
grant all on public.study_pages to service_role;

create table public.ai_usage (
  id bigserial primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('scan', 'doubt')),
  day date not null default (now() at time zone 'utc')::date,
  tokens_prompt int not null default 0,
  tokens_output int not null default 0,
  created_at timestamptz not null default now()
);
alter table public.ai_usage enable row level security;
grant all on public.ai_usage to service_role;

create table public.promo_codes (
  sha256 text primary key,
  code text not null,
  note text not null default '',
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  redeemed_by uuid references auth.users (id) on delete set null,
  redeemed_at timestamptz
);
alter table public.promo_codes enable row level security;
grant all on public.promo_codes to service_role;

-- The two predicates the console RPCs call. --------------------------------
create function public.is_admin(p_user uuid default auth.uid()) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = p_user and role = 'admin');
$$;

create function public.is_premium(p_user uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.subscriptions s
     where s.user_id = p_user and s.is_active
       and (s.expires_at is null or s.expires_at > now())
  );
$$;

-- Seed: one admin, three students, one Play subscriber, usage and pages. ----
insert into auth.users (id, email, created_at) values
  ('10000000-0000-4000-8000-000000000003', 'keshabsarkar2018@gmail.com', now() - interval '60 days'),
  ('10000000-0000-4000-8000-000000000001', 'ayesha@example.com',          now() - interval '40 days'),
  ('10000000-0000-4000-8000-000000000002', 'bikash@example.com',          now() - interval '10 days'),
  ('10000000-0000-4000-8000-000000000004', 'chitra@example.com',          now());

insert into public.profiles (id, display_name, class_level, language, created_at, role, board, subjects) values
  ('10000000-0000-4000-8000-000000000003', 'Trusted admin', '',  'en', now() - interval '60 days', 'admin',   '',      '{}'),
  ('10000000-0000-4000-8000-000000000001', 'Ayesha Rahman', '8', 'bn', now() - interval '40 days', 'student', 'WBBSE', array['Science']),
  ('10000000-0000-4000-8000-000000000002', 'Bikash Das',    '9', 'en', now() - interval '10 days', 'student', 'CBSE',  array['Maths']),
  ('10000000-0000-4000-8000-000000000004', 'Chitra Sen',    '10','bn', now(),                        'student', 'ICSE',  array['English']);

insert into public.subscriptions (user_id, plan_id, platform, is_active, expires_at, updated_at, play_verified_at)
values ('10000000-0000-4000-8000-000000000002',
        'ai_teacher_premium_monthly', 'play', true, now() + interval '30 days', now(), now());

-- Ayesha burns the most AI (510 tokens in the last 30 days), Bikash 15.
insert into public.ai_usage (user_id, kind, day, tokens_prompt, tokens_output, created_at) values
  ('10000000-0000-4000-8000-000000000001', 'scan',  current_date, 100, 50, now() - interval '3 hours'),
  ('10000000-0000-4000-8000-000000000001', 'scan',  current_date, 100, 50, now() - interval '2 hours'),
  ('10000000-0000-4000-8000-000000000001', 'scan',  current_date, 100, 50, now() - interval '90 minutes'),
  ('10000000-0000-4000-8000-000000000001', 'doubt', current_date,  40, 20, now() - interval '1 hour'),
  ('10000000-0000-4000-8000-000000000002', 'scan',  current_date,  10,  5, now() - interval '30 minutes');

-- Supabase's own migration ledger, which admin_server_info() reports on. The
-- real table also has `statements text[]`; the RPC only reads version/name.
create schema if not exists supabase_migrations;
create table if not exists supabase_migrations.schema_migrations (
  version text primary key,
  name text not null default ''
);
insert into supabase_migrations.schema_migrations (version, name) values
  ('20261128080644', 'ai_teacher_core_schema'),
  ('20261129170336', 'account_deletion_boundary'),
  ('20261201093048', 'admin_console_v2')
on conflict (version) do nothing;

insert into public.study_pages (user_id, title, subject) values
  ('10000000-0000-4000-8000-000000000001', 'Photosynthesis', 'Science'),
  ('10000000-0000-4000-8000-000000000001', 'Cell division',  'Science');
