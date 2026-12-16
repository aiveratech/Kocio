-- Allow a student to see the display name of a parent who has an
-- active, student-approved guardian consent. The existing policy only
-- allowed the parent to read the student's profile, leaving the reverse
-- direction blank in the student's "Veli bağlantılarım" screen.
create policy "students read profiles of consented guardians"
on public.profiles
for select
to authenticated
using (
  exists (
    select 1
    from public.guardian_student_consents g
    where g.student_user_id = (select auth.uid())
      and g.parent_user_id = profiles.id
      and g.status = 'active'
  )
);
