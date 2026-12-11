alter table public.study_tasks
  add column if not exists client_key text;

create unique index if not exists study_tasks_student_client_key_uidx
  on public.study_tasks(student_user_id, client_key)
  where client_key is not null;
