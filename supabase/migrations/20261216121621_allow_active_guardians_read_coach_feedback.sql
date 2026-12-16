create policy "active guardians read student coach feedback"
on public.coach_feedback
for select
to authenticated
using (
  exists (
    select 1
    from public.guardian_student_links l
    join public.memberships pm
      on pm.user_id = l.parent_user_id
     and pm.institution_id = l.institution_id
     and pm.role = 'parent'::public.membership_role
     and pm.status = 'active'::public.membership_status
    where l.parent_user_id = (select auth.uid())
      and l.student_user_id = coach_feedback.student_user_id
      and l.status = 'active'::public.membership_status
  )
  or exists (
    select 1
    from public.guardian_student_consents c
    where c.parent_user_id = (select auth.uid())
      and c.student_user_id = coach_feedback.student_user_id
      and c.status = 'active'
  )
);
