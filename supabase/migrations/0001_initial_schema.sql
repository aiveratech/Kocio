-- KOCIO initial Supabase schema
-- Apply in a fresh Supabase project using the SQL editor or Supabase migrations.
-- This migration creates the data model and row-level access controls; it does not
-- create a Supabase project or configure client credentials.

create extension if not exists pgcrypto;

create type public.membership_role as enum ('student', 'coach', 'institution_admin');
create type public.membership_status as enum ('active', 'invited', 'suspended');
create type public.task_status as enum ('pending', 'completed', 'cancelled');
create type public.task_source as enum ('student', 'coach');

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table public.institutions (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 160),
  status text not null default 'active' check (status in ('active', 'suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '' check (length(display_name) <= 160),
  exam_goal text not null default 'KPSS' check (length(exam_goal) <= 80),
  target_note text not null default '' check (length(target_note) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.memberships (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role public.membership_role not null,
  status public.membership_status not null default 'invited',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (institution_id, user_id)
);

create table public.coach_students (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  coach_user_id uuid not null references auth.users(id) on delete cascade,
  student_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('active', 'ended')),
  assigned_at timestamptz not null default now(),
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (coach_user_id <> student_user_id),
  unique (institution_id, coach_user_id, student_user_id)
);

create table public.study_tasks (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 240),
  subject text not null default 'Genel' check (length(subject) <= 100),
  minutes integer not null default 30 check (minutes between 1 and 1440),
  due_at timestamptz,
  status public.task_status not null default 'pending',
  source public.task_source not null default 'student',
  created_by_user_id uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.topic_progress (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  subject text not null check (length(trim(subject)) between 1 and 100),
  topic text not null check (length(trim(topic)) between 1 and 240),
  percent integer not null default 0 check (percent between 0 and 100),
  completed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_user_id, subject, topic)
);

create table public.exam_records (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 200),
  taken_at timestamptz not null default now(),
  correct integer not null default 0 check (correct >= 0),
  wrong integer not null default 0 check (wrong >= 0),
  empty integer not null default 0 check (empty >= 0),
  subject_results jsonb not null default '[]'::jsonb check (jsonb_typeof(subject_results) = 'array'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.coach_feedback (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  coach_user_id uuid not null references auth.users(id),
  feedback text not null check (length(trim(feedback)) between 1 and 4000),
  next_action text not null default '' check (length(next_action) <= 1000),
  action_done boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.audit_events (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid references public.institutions(id) on delete set null,
  actor_user_id uuid references auth.users(id) on delete set null,
  entity_type text not null check (length(entity_type) <= 80),
  entity_id uuid,
  action text not null check (length(action) <= 80),
  metadata jsonb not null default '{}'::jsonb check (jsonb_typeof(metadata) = 'object'),
  occurred_at timestamptz not null default now()
);

create index memberships_user_idx on public.memberships(user_id, status);
create index memberships_institution_idx on public.memberships(institution_id, role, status);
create index coach_students_coach_idx on public.coach_students(coach_user_id, status);
create index coach_students_student_idx on public.coach_students(student_user_id, status);
create index study_tasks_student_idx on public.study_tasks(student_user_id, created_at desc);
create index topic_progress_student_idx on public.topic_progress(student_user_id);
create index exam_records_student_idx on public.exam_records(student_user_id, taken_at desc);
create index coach_feedback_student_idx on public.coach_feedback(student_user_id, created_at desc);

create trigger institutions_updated_at before update on public.institutions
for each row execute function public.set_updated_at();
create trigger profiles_updated_at before update on public.profiles
for each row execute function public.set_updated_at();
create trigger memberships_updated_at before update on public.memberships
for each row execute function public.set_updated_at();
create trigger coach_students_updated_at before update on public.coach_students
for each row execute function public.set_updated_at();
create trigger study_tasks_updated_at before update on public.study_tasks
for each row execute function public.set_updated_at();
create trigger topic_progress_updated_at before update on public.topic_progress
for each row execute function public.set_updated_at();
create trigger exam_records_updated_at before update on public.exam_records
for each row execute function public.set_updated_at();
create trigger coach_feedback_updated_at before update on public.coach_feedback
for each row execute function public.set_updated_at();

-- Security-definer helpers avoid recursive RLS evaluation across memberships.
create or replace function public.is_active_member(p_institution_id uuid, p_roles public.membership_role[] default null)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.memberships m
    where m.institution_id = p_institution_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and (p_roles is null or m.role = any(p_roles))
  );
$$;

create or replace function public.is_assigned_coach(p_student_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.coach_students cs
    join public.memberships cm
      on cm.institution_id = cs.institution_id
     and cm.user_id = cs.coach_user_id
     and cm.role = 'coach'
     and cm.status = 'active'
    where cs.student_user_id = p_student_user_id
      and cs.coach_user_id = (select auth.uid())
      and cs.status = 'active'
  );
$$;

create or replace function public.is_student_in_institution(p_student_user_id uuid, p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.memberships m
    where m.user_id = p_student_user_id
      and m.institution_id = p_institution_id
      and m.role = 'student'
      and m.status = 'active'
  );
$$;

grant execute on function public.is_active_member(uuid, public.membership_role[]) to authenticated;
grant execute on function public.is_assigned_coach(uuid) to authenticated;
grant execute on function public.is_student_in_institution(uuid, uuid) to authenticated;

alter table public.institutions enable row level security;
alter table public.profiles enable row level security;
alter table public.memberships enable row level security;
alter table public.coach_students enable row level security;
alter table public.study_tasks enable row level security;
alter table public.topic_progress enable row level security;
alter table public.exam_records enable row level security;
alter table public.coach_feedback enable row level security;
alter table public.audit_events enable row level security;

create policy "members can read their institutions"
on public.institutions for select to authenticated
using (public.is_active_member(id));

create policy "users read own profile or assigned coach reads student profile"
on public.profiles for select to authenticated
using (id = (select auth.uid()) or public.is_assigned_coach(id));

create policy "users update own profile"
on public.profiles for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

create policy "members can read institution memberships"
on public.memberships for select to authenticated
using (
  user_id = (select auth.uid())
  or public.is_active_member(institution_id, array['coach','institution_admin']::public.membership_role[])
);

create policy "institution admins manage memberships"
on public.memberships for all to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]))
with check (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]));

create policy "assigned parties read coach student links"
on public.coach_students for select to authenticated
using (
  coach_user_id = (select auth.uid())
  or student_user_id = (select auth.uid())
  or public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
);

create policy "institution admins manage coach student links"
on public.coach_students for all to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]))
with check (
  public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
  and public.is_active_member(institution_id, array['coach']::public.membership_role[])
);

create policy "students and assigned coaches read tasks"
on public.study_tasks for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));

create policy "students create own tasks"
on public.study_tasks for insert to authenticated
with check (
  student_user_id = (select auth.uid())
  and created_by_user_id = (select auth.uid())
  and source = 'student'
);

create policy "assigned coaches create tasks for students"
on public.study_tasks for insert to authenticated
with check (
  public.is_assigned_coach(student_user_id)
  and created_by_user_id = (select auth.uid())
  and source = 'coach'
);

create policy "students update own tasks and coaches update assigned tasks"
on public.study_tasks for update to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id))
with check (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));

create policy "students delete own tasks and coaches delete assigned tasks"
on public.study_tasks for delete to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));

create policy "students and assigned coaches read topic progress"
on public.topic_progress for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));

create policy "students manage own topic progress"
on public.topic_progress for all to authenticated
using (student_user_id = (select auth.uid()))
with check (student_user_id = (select auth.uid()));

create policy "students and assigned coaches read exam records"
on public.exam_records for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));

create policy "students manage own exam records"
on public.exam_records for all to authenticated
using (student_user_id = (select auth.uid()))
with check (student_user_id = (select auth.uid()));

create policy "students and assigned coaches read feedback"
on public.coach_feedback for select to authenticated
using (student_user_id = (select auth.uid()) or coach_user_id = (select auth.uid()));

create policy "assigned coaches create feedback"
on public.coach_feedback for insert to authenticated
with check (
  coach_user_id = (select auth.uid())
  and public.is_assigned_coach(student_user_id)
);

create policy "assigned coaches update feedback"
on public.coach_feedback for update to authenticated
using (coach_user_id = (select auth.uid()) and public.is_assigned_coach(student_user_id))
with check (coach_user_id = (select auth.uid()) and public.is_assigned_coach(student_user_id));

create policy "institution admins read audit events"
on public.audit_events for select to authenticated
using (
  institution_id is not null
  and public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
);

create policy "authenticated users append own audit events"
on public.audit_events for insert to authenticated
with check (actor_user_id = (select auth.uid()));

-- No UPDATE or DELETE policy is provided for audit_events: events are append-only.
