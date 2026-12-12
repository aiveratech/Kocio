-- Prevent authenticated users from probing arbitrary coach/student relationships.
create or replace function public.is_assigned_coach_for_pair(p_student_user_id uuid, p_coach_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    (select auth.uid()) in (p_student_user_id, p_coach_user_id)
    and exists (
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

-- These helpers are used by institution-admin RLS checks. Bind the lookup to
-- the caller's active admin membership so they cannot be used as ID probes.
create or replace function public.is_coach_in_institution(p_coach_user_id uuid, p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.memberships target
    where target.user_id = p_coach_user_id
      and target.institution_id = p_institution_id
      and target.role = 'coach'
      and target.status = 'active'
  )
  and exists (
    select 1
    from public.memberships caller
    where caller.user_id = (select auth.uid())
      and caller.institution_id = p_institution_id
      and caller.role = 'institution_admin'
      and caller.status = 'active'
  );
$$;
revoke execute on function public.is_coach_in_institution(uuid, uuid) from public, anon;
grant execute on function public.is_coach_in_institution(uuid, uuid) to authenticated;

create or replace function public.is_student_in_institution(p_student_user_id uuid, p_institution_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.memberships target
    where target.user_id = p_student_user_id
      and target.institution_id = p_institution_id
      and target.role = 'student'
      and target.status = 'active'
  )
  and exists (
    select 1
    from public.memberships caller
    where caller.user_id = (select auth.uid())
      and caller.institution_id = p_institution_id
      and caller.role = 'institution_admin'
      and caller.status = 'active'
  );
$$;
revoke execute on function public.is_student_in_institution(uuid, uuid) from public, anon;
grant execute on function public.is_student_in_institution(uuid, uuid) to authenticated;
