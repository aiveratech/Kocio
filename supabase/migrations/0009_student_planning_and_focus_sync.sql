-- Cloud persistence for weekly plans, private student notes, and focus sessions.
-- Every row is owned by one student; assigned coaches can read but not modify.

create table public.week_plan_entries (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  client_key text not null,
  day text not null check (day in ('Pazartesi','Salı','Çarşamba','Perşembe','Cuma','Cumartesi','Pazar')),
  subject text not null check (length(trim(subject)) between 1 and 100),
  task text not null check (length(trim(task)) between 1 and 240),
  minutes integer not null check (minutes between 1 and 1440),
  done boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_user_id, client_key)
);

create table public.student_notes (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  client_key text not null,
  content text not null check (length(trim(content)) between 1 and 10000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_user_id, client_key)
);

create table public.focus_sessions (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  client_key text not null,
  session_date date not null,
  minutes integer not null check (minutes between 1 and 1440),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (student_user_id, client_key)
);

create index week_plan_entries_student_idx
  on public.week_plan_entries(student_user_id, created_at desc);
create index student_notes_student_idx
  on public.student_notes(student_user_id, updated_at desc);
create index focus_sessions_student_date_idx
  on public.focus_sessions(student_user_id, session_date desc);

create trigger week_plan_entries_updated_at before update on public.week_plan_entries
for each row execute function public.set_updated_at();
create trigger student_notes_updated_at before update on public.student_notes
for each row execute function public.set_updated_at();
create trigger focus_sessions_updated_at before update on public.focus_sessions
for each row execute function public.set_updated_at();

alter table public.week_plan_entries enable row level security;
alter table public.student_notes enable row level security;
alter table public.focus_sessions enable row level security;

create policy "students and assigned coaches read weekly plan"
on public.week_plan_entries for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));
create policy "students manage own weekly plan"
on public.week_plan_entries for all to authenticated
using (student_user_id = (select auth.uid()))
with check (student_user_id = (select auth.uid()));

create policy "students and assigned coaches read student notes"
on public.student_notes for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));
create policy "students manage own notes"
on public.student_notes for all to authenticated
using (student_user_id = (select auth.uid()))
with check (student_user_id = (select auth.uid()));

create policy "students and assigned coaches read focus sessions"
on public.focus_sessions for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));
create policy "students manage own focus sessions"
on public.focus_sessions for all to authenticated
using (student_user_id = (select auth.uid()))
with check (student_user_id = (select auth.uid()));

grant select, insert, update, delete on
  public.week_plan_entries,
  public.student_notes,
  public.focus_sessions
to authenticated;
revoke all on
  public.week_plan_entries,
  public.student_notes,
  public.focus_sessions
from anon;
