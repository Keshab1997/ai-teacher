-- Learning-profile writes are not role-management writes.
-- Retain the existing PostgREST upsert contract: its conflict UPDATE includes
-- id even when id is unchanged. Column permission permits that no-op only;
-- the invoker trigger rejects actual identity changes.
revoke all privileges on table public.profiles from public, anon, authenticated;
-- Table revocation does not revoke pre-existing column-level privileges.
revoke all privileges (id, display_name, class_level, language, created_at, role, board, subjects)
  on table public.profiles from public, anon, authenticated;
grant select on table public.profiles to authenticated;
grant insert (id, display_name, class_level, language, board, subjects),
      update (id, display_name, class_level, language, board, subjects)
  on table public.profiles to authenticated;

-- RLS still restricts the approved columns to the current student's row.
-- There is no client DELETE path; account erasure uses the trusted auth flow.
drop policy if exists "own profile" on public.profiles;
drop policy if exists profiles_select_own on public.profiles;
drop policy if exists profiles_insert_own on public.profiles;
drop policy if exists profiles_update_own on public.profiles;
create policy profiles_select_own on public.profiles for select to authenticated
  using ((select auth.uid()) = id);
create policy profiles_insert_own on public.profiles for insert to authenticated
  with check ((select auth.uid()) = id);
create policy profiles_update_own on public.profiles for update to authenticated
  using ((select auth.uid()) = id) with check ((select auth.uid()) = id);
alter table public.profiles enable row level security;

-- Defence in depth if a future migration accidentally broadens column grants.
-- SECURITY INVOKER is deliberate: current_user must be the database caller,
-- not the function owner. Service-role and trusted provisioning functions
-- retain their server-only role-management path.
create or replace function public.guard_student_profile_identity()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if current_user in ('authenticated', 'anon') then
    if tg_op = 'INSERT' then
      if new.id is distinct from auth.uid() or new.role is distinct from 'student' then
        raise exception 'Profile identity and role are server-managed' using errcode = '42501';
      end if;
      new.created_at := now();
    elsif new.id is distinct from old.id
       or new.role is distinct from old.role
       or new.created_at is distinct from old.created_at then
      raise exception 'Profile identity and role are server-managed' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.guard_student_profile_identity() from public, anon, authenticated;
drop trigger if exists guard_student_profile_identity on public.profiles;
create trigger guard_student_profile_identity before insert or update on public.profiles
  for each row execute function public.guard_student_profile_identity();
