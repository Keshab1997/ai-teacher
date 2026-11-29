-- Student learning context and app-open attendance (India Standard Time).
alter table public.profiles add column if not exists board text not null default '';
alter table public.profiles add column if not exists subjects text[] not null default '{}';

create table public.student_attendance (
  user_id uuid not null references auth.users(id) on delete cascade,
  day date not null,
  first_opened_at timestamptz not null default now(),
  primary key(user_id, day)
);
alter table public.student_attendance enable row level security;
create policy "read own attendance" on public.student_attendance
  for select to authenticated using (auth.uid() = user_id);
grant select on public.student_attendance to authenticated;
revoke insert, update, delete on public.student_attendance from anon, authenticated;

-- The caller cannot mark another student or forge historical dates.
create or replace function public.mark_student_present()
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  insert into public.student_attendance(user_id, day)
  values (auth.uid(), (now() at time zone 'Asia/Kolkata')::date)
  on conflict (user_id, day) do nothing;
end;
$$;
revoke all on function public.mark_student_present() from public, anon;
grant execute on function public.mark_student_present() to authenticated;
