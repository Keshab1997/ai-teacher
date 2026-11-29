-- Homework is accepted and submitted explicitly, separately from chat history.
-- Photos are never stored here; only written answers and practice feedback.
create table public.homework_tasks (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (char_length(title) <= 240),
  subject text not null check (char_length(subject) <= 80),
  questions jsonb not null check (jsonb_typeof(questions) = 'array' and jsonb_array_length(questions) between 3 and 5),
  lesson_context text not null default '' check (char_length(lesson_context) <= 24000),
  student_context text not null default '' check (char_length(student_context) <= 8000),
  status text not null default 'pending' check (status in ('pending', 'submitted', 'reviewed')),
  submission text not null default '' check (char_length(submission) <= 12000),
  photo_submitted boolean not null default false,
  review jsonb check (review is null or jsonb_typeof(review) = 'object'),
  created_at timestamptz not null default now(),
  check (status <> 'reviewed' or review is not null)
);
create index homework_tasks_owner_created_idx on public.homework_tasks(user_id, created_at desc, id desc);
alter table public.homework_tasks enable row level security;
create policy homework_tasks_select_own on public.homework_tasks for select to authenticated using ((select auth.uid()) = user_id);
create policy homework_tasks_insert_own on public.homework_tasks for insert to authenticated with check ((select auth.uid()) = user_id);
create policy homework_tasks_update_own on public.homework_tasks for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy homework_tasks_delete_own on public.homework_tasks for delete to authenticated using ((select auth.uid()) = user_id);
revoke all on public.homework_tasks from anon, authenticated;
grant select, insert, update, delete on public.homework_tasks to authenticated;
