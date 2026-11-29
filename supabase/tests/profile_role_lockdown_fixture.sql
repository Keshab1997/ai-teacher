-- ISOLATED TEST DATABASE ONLY. The runner creates a fresh in-memory engine.
-- Fail closed if pointed at a database containing an application profile table.
do $$ begin
  if to_regclass('public.profiles') is not null then
    raise exception 'Refusing security fixture on an existing app database';
  end if;
end $$;
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;
grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;
create table public.profiles (
  id uuid primary key,
  display_name text,
  class_level text,
  language text not null default 'bn' check (language in ('bn','en')),
  created_at timestamptz not null default now(),
  role text not null default 'student' check (role in ('student','admin')),
  board text not null default '',
  subjects text[] not null default '{}'
);
alter table public.profiles enable row level security;
create policy "own profile" on public.profiles for all
  using (auth.uid() = id) with check (auth.uid() = id);
grant select, insert, update, delete on public.profiles to authenticated;
grant all on public.profiles to service_role;
-- Include stale per-column grants: revoking table grants alone is insufficient.
grant update (role), insert (role) on public.profiles to authenticated;
create function public.is_admin(p_user uuid default auth.uid()) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = p_user and role = 'admin');
$$;
create function public.test_admin_gate() returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'not_admin' using errcode = '42501'; end if;
  return true;
end;
$$;
insert into public.profiles(id, display_name, role) values
 ('10000000-0000-4000-8000-000000000001', 'Student A', 'student'),
 ('10000000-0000-4000-8000-000000000002', 'Student B', 'student'),
 ('10000000-0000-4000-8000-000000000003', 'Trusted admin', 'admin');
