-- Per-student topic mastery and question practice progress.
create table if not exists public.student_topic_progress (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  topic_id uuid not null references public.exam_topics(id) on delete cascade,
  progress_percent integer not null default 0 check (progress_percent between 0 and 100),
  questions_solved integer not null default 0 check (questions_solved >= 0),
  correct_count integer not null default 0 check (correct_count >= 0),
  wrong_count integer not null default 0 check (wrong_count >= 0),
  empty_count integer not null default 0 check (empty_count >= 0),
  last_studied_at timestamptz,
  updated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint student_topic_progress_unique unique(student_user_id, topic_id),
  constraint student_topic_progress_counts check (correct_count + wrong_count + empty_count <= questions_solved)
);

create index if not exists student_topic_progress_user_idx
  on public.student_topic_progress(student_user_id, updated_at desc);

alter table public.student_topic_progress enable row level security;

drop policy if exists "Students read own topic progress" on public.student_topic_progress;
create policy "Students read own topic progress"
  on public.student_topic_progress for select to authenticated
  using (auth.uid() = student_user_id);

drop policy if exists "Students insert own topic progress" on public.student_topic_progress;
create policy "Students insert own topic progress"
  on public.student_topic_progress for insert to authenticated
  with check (auth.uid() = student_user_id);

drop policy if exists "Students update own topic progress" on public.student_topic_progress;
create policy "Students update own topic progress"
  on public.student_topic_progress for update to authenticated
  using (auth.uid() = student_user_id)
  with check (auth.uid() = student_user_id);

comment on table public.student_topic_progress is
  'Per-student topic mastery and question practice progress; protected by row-level security.';
