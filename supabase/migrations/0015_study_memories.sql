-- Automatic study activity is distinct from explicitly saved study_pages.
-- No original photo/PDF blobs, tokens, passwords or payment details belong here.
create table public.study_memories (
  id uuid primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  subject text not null default '',
  title text not null default '',
  kind text not null check (kind in ('lesson_chat', 'homework')),
  content text not null,
  created_at timestamptz not null default now()
);
create index study_memories_owner_created_idx on public.study_memories(user_id, created_at desc, id desc);
alter table public.study_memories enable row level security;
create policy study_memories_select_own on public.study_memories for select to authenticated using ((select auth.uid()) = user_id);
create policy study_memories_insert_own on public.study_memories for insert to authenticated with check ((select auth.uid()) = user_id);
create policy study_memories_update_own on public.study_memories for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy study_memories_delete_own on public.study_memories for delete to authenticated using ((select auth.uid()) = user_id);
revoke all on public.study_memories from public, anon, authenticated;
grant select, insert, update, delete on public.study_memories to authenticated;
