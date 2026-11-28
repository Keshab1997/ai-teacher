-- AI Teacher — admin allowlist
--
-- Anyone whose (verified) email is in public.admin_emails becomes an admin the
-- moment their auth user is created, so nobody has to dig a UUID out by hand.
-- The table has RLS enabled and *no* policies: only service_role/postgres (the
-- dashboard, the Edge Functions) can read or change it.

create table if not exists public.admin_emails (
  email text primary key,
  note text not null default '',
  added_at timestamptz not null default now()
);

alter table public.admin_emails enable row level security;
revoke all on public.admin_emails from anon, authenticated;

insert into public.admin_emails (email, note)
values ('keshabsarkar2018@gmail.com', 'owner')
on conflict (email) do nothing;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_admin boolean := exists (
    select 1 from public.admin_emails a
    where lower(a.email) = lower(coalesce(new.email, ''))
  );
begin
  insert into public.profiles (id, role)
  values (new.id, case when v_admin then 'admin' else 'student' end)
  on conflict (id) do update set role = 'admin'
   where v_admin and public.profiles.role <> 'admin';
  return new;
end;
$$;

update public.profiles p
   set role = 'admin'
  from auth.users u
 where u.id = p.id
   and exists (
     select 1 from public.admin_emails a
     where lower(a.email) = lower(coalesce(u.email, ''))
   )
   and p.role <> 'admin';

grant execute on function public.handle_new_user() to service_role, postgres;
