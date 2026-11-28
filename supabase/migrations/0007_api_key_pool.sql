-- 0007 — Supabase-backed admin API key pool (public.api_keys).
--
-- Why here and not Firestore: the `admin_api_key_manager` kit writes to
-- Firestore, which needs a Firebase custom claim (`admin: true`) or an
-- anonymous Firebase user. Neither can be created from this project's tooling,
-- so "Add key" failed with a permission error. Supabase already knows who the
-- admin is (`is_admin()`), so the pool lives here instead — the admin console
-- writes it, every signed-in device reads only the *active* keys.

create table if not exists public.api_keys (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  provider text not null default 'google',
  base_url text not null default 'https://generativelanguage.googleapis.com/v1beta',
  model text not null default 'gemini-2.5-flash',
  api_key text not null,
  is_active boolean not null default true,
  priority integer not null default 100,
  usage_count integer not null default 0,
  error_count integer not null default 0,
  last_used_at timestamptz,
  cooldown_until timestamptz,
  last_error text,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists api_keys_active_priority_idx
  on public.api_keys (is_active, priority);

alter table public.api_keys enable row level security;

drop policy if exists "read active keys" on public.api_keys;
create policy "read active keys" on public.api_keys
  for select to authenticated
  using (is_active or is_admin());

drop policy if exists "admins write keys" on public.api_keys;
create policy "admins write keys" on public.api_keys
  for all to authenticated
  using (is_admin())
  with check (is_admin());

grant select on public.api_keys to authenticated;
grant insert, update, delete on public.api_keys to authenticated;

create or replace function public.record_api_key_result(
  p_key uuid,
  p_ok boolean,
  p_error text default null,
  p_cooldown_seconds integer default 120
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'not signed in' using errcode = '28000';
  end if;

  if coalesce(p_ok, false) then
    update public.api_keys
       set usage_count = usage_count + 1,
           last_used_at = now(),
           cooldown_until = null,
           last_error = null,
           updated_at = now()
     where id = p_key;
  else
    update public.api_keys
       set error_count = error_count + 1,
           last_error = left(coalesce(p_error, 'unknown error'), 500),
           cooldown_until = now() + make_interval(secs => greatest(coalesce(p_cooldown_seconds, 120), 10)),
           updated_at = now()
     where id = p_key;
  end if;
end;
$$;

grant execute on function public.record_api_key_result(uuid, boolean, text, integer) to authenticated;

create or replace view public.api_key_stats as
select id, name, provider, model, is_active, priority, usage_count, error_count,
       last_used_at, cooldown_until, last_error, created_at
  from public.api_keys
 where is_admin();

grant select on public.api_key_stats to authenticated;
