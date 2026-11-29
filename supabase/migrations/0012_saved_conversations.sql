-- A conversation is persisted only by the student's explicit Save action.
alter table public.study_pages add column if not exists messages jsonb not null default '[]'::jsonb
  check (jsonb_typeof(messages) = 'array');
-- Existing study_pages owner-only RLS and auth-user cascade continue to apply.
