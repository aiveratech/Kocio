-- Private coaching chat and task conversations for assigned coach-student pairs.

create table public.coaching_messages (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  coach_user_id uuid not null references auth.users(id) on delete cascade,
  sender_user_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);

create table public.task_comments (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references public.study_tasks(id) on delete cascade,
  author_user_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index coaching_messages_pair_created_idx
  on public.coaching_messages(student_user_id, coach_user_id, created_at desc);
create index task_comments_task_created_idx
  on public.task_comments(task_id, created_at desc);

alter table public.coaching_messages enable row level security;
alter table public.task_comments enable row level security;

create or replace function public.is_assigned_coach_for_pair(p_student_user_id uuid, p_coach_user_id uuid)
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
    join public.memberships sm
      on sm.institution_id = cs.institution_id
     and sm.user_id = cs.student_user_id
     and sm.role = 'student'
     and sm.status = 'active'
    where cs.student_user_id = p_student_user_id
      and cs.coach_user_id = p_coach_user_id
      and cs.status = 'active'
  );
$$;

revoke execute on function public.is_assigned_coach_for_pair(uuid, uuid) from public, anon;
grant execute on function public.is_assigned_coach_for_pair(uuid, uuid) to authenticated;

create policy "assigned chat parties read messages"
on public.coaching_messages for select to authenticated
using (
  sender_user_id = (select auth.uid())
  or (
    public.is_assigned_coach_for_pair(student_user_id, coach_user_id)
    and (student_user_id = (select auth.uid()) or coach_user_id = (select auth.uid()))
  )
);

create policy "assigned chat parties send messages"
on public.coaching_messages for insert to authenticated
with check (
  sender_user_id = (select auth.uid())
  and public.is_assigned_coach_for_pair(student_user_id, coach_user_id)
  and (student_user_id = (select auth.uid()) or coach_user_id = (select auth.uid()))
);

create policy "task owner and assigned coach read comments"
on public.task_comments for select to authenticated
using (
  exists (
    select 1
    from public.study_tasks task
    where task.id = task_id
      and (
        task.student_user_id = (select auth.uid())
        or public.is_assigned_coach(task.student_user_id)
      )
  )
);

create policy "task owner and assigned coach add comments"
on public.task_comments for insert to authenticated
with check (
  author_user_id = (select auth.uid())
  and exists (
    select 1
    from public.study_tasks task
    where task.id = task_id
      and (
        task.student_user_id = (select auth.uid())
        or public.is_assigned_coach(task.student_user_id)
      )
  )
);

grant select, insert on public.coaching_messages, public.task_comments to authenticated;
revoke all on public.coaching_messages, public.task_comments from anon;
