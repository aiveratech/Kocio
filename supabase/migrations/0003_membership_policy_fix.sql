-- Fix coach-student assignment validation for institution admins.
-- is_active_member() checks auth.uid(), so it cannot validate a different
-- coach account. This helper explicitly checks the target coach user.

create or replace function public.is_coach_in_institution(
  p_coach_user_id uuid,
  p_institution_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.memberships m
    where m.user_id = p_coach_user_id
      and m.institution_id = p_institution_id
      and m.role = 'coach'
      and m.status = 'active'
  );
$$;

grant execute on function public.is_coach_in_institution(uuid, uuid) to authenticated;

drop policy if exists "institution admins insert coach student links" on public.coach_students;
create policy "institution admins insert coach student links"
on public.coach_students for insert to authenticated
with check (
  public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
  and public.is_coach_in_institution(coach_user_id, institution_id)
  and public.is_student_in_institution(student_user_id, institution_id)
);

drop policy if exists "institution admins update coach student links" on public.coach_students;
create policy "institution admins update coach student links"
on public.coach_students for update to authenticated
using (public.is_active_member(institution_id, array['institution_admin']::public.membership_role[]))
with check (
  public.is_active_member(institution_id, array['institution_admin']::public.membership_role[])
  and public.is_coach_in_institution(coach_user_id, institution_id)
  and public.is_student_in_institution(student_user_id, institution_id)
);
