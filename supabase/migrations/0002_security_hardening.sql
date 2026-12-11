-- KOCIO security hardening and onboarding helpers.
-- Apply after 0001_initial_schema.sql in the same Supabase project.

-- Create a profile automatically for each new Auth user.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_auth_user();

-- Coach access requires both an active coach membership and an active
-- student membership in the same institution as the relationship.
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
    join public.memberships sm
      on sm.institution_id = cs.institution_id
     and sm.user_id = cs.student_user_id
     and sm.role = 'student'
     and sm.status = 'active'
    where cs.student_user_id = p_student_user_id
      and cs.coach_user_id = (select auth.uid())
      and cs.status = 'active'
  );
$$;

-- Replace the broad membership-management policy with explicit admin-only
-- insert/update/delete policies. Users can still read their own membership.
drop policy if exists "institution admins manage memberships" on public.memberships;
create policy "institution admins insert memberships"
on public.memberships for insert to authenticated
with check (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]));

create policy "institution admins update memberships"
on public.memberships for update to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]))
with check (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]));

create policy "institution admins delete memberships"
on public.memberships for delete to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]));

-- Only institution admins may create/change/end coach-student links.
drop policy if exists "institution admins manage coach student links" on public.coach_students;

create policy "institution admins insert coach student links"
on public.coach_students for insert to authenticated
with check (
  public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
  and public.is_active_member(institution_id, array['coach']::public.membership_role[])
  and public.is_student_in_institution(student_user_id, institution_id)
);

create policy "institution admins update coach student links"
on public.coach_students for update to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]))
with check (
  public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
  and public.is_active_member(institution_id, array['coach']::public.membership_role[])
  and public.is_student_in_institution(student_user_id, institution_id)
);

create policy "institution admins delete coach student links"
on public.coach_students for delete to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]));

-- Prevent clients from changing task ownership or authorship metadata.
create or replace function public.guard_study_task_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.student_user_id <> old.student_user_id
     or new.source <> old.source
     or new.created_by_user_id <> old.created_by_user_id then
    raise exception 'Task ownership and origin fields are immutable';
  end if;

  if old.student_user_id = (select auth.uid())
     and old.source = 'coach'
     and (
       new.title is distinct from old.title
       or new.subject is distinct from old.subject
       or new.minutes is distinct from old.minutes
       or new.due_at is distinct from old.due_at
     ) then
    raise exception 'Students may update completion status only for coach assignments';
  end if;

  if old.student_user_id <> (select auth.uid())
     and not public.is_assigned_coach(old.student_user_id) then
    raise exception 'Only the assigned coach may update this task';
  end if;

  return new;
end;
$$;

drop trigger if exists guard_study_task_update on public.study_tasks;
create trigger guard_study_task_update
before update on public.study_tasks
for each row execute function public.guard_study_task_update();

-- A coach may only create feedback under their own identity and for an
-- actively assigned student; the existing RLS policy enforces this too.
create or replace function public.guard_coach_feedback_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.student_user_id <> old.student_user_id
     or new.coach_user_id <> old.coach_user_id then
    raise exception 'Feedback ownership fields are immutable';
  end if;
  if new.coach_user_id <> (select auth.uid())
     or not public.is_assigned_coach(new.student_user_id) then
    raise exception 'Only the assigned coach may update this feedback';
  end if;
  return new;
end;
$$;

drop trigger if exists guard_coach_feedback_update on public.coach_feedback;
create trigger guard_coach_feedback_update
before update on public.coach_feedback
for each row execute function public.guard_coach_feedback_update();

-- Audit events are append-only. Prevent mutation even if future grants change.
create or replace function public.reject_audit_event_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'Audit events are append-only';
end;
$$;

drop trigger if exists audit_events_no_update on public.audit_events;
create trigger audit_events_no_update
before update or delete on public.audit_events
for each row execute function public.reject_audit_event_mutation();
