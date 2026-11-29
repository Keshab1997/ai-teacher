-- Add reusable MCQ packs without deleting or reinterpreting earlier written work.
-- Answer keys are intentionally device-readable for local practice, not exams.
alter table public.homework_tasks
  add column format text not null default 'written' check (format in ('written', 'mcq')),
  add column study_suggestions jsonb not null default '[]'::jsonb check (jsonb_typeof(study_suggestions) = 'array'),
  add column selected_answers jsonb not null default '{}'::jsonb check (jsonb_typeof(selected_answers) = 'object');
alter table public.homework_tasks add constraint homework_mcq_pack_shape
  check (format <> 'mcq' or (jsonb_array_length(questions) = 5 and jsonb_array_length(study_suggestions) between 2 and 3));
-- Existing owner-only RLS, least-privilege grants and auth-user cascade remain.
