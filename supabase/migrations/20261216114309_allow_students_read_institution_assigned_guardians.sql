-- Let a student see the display name of a guardian assigned by their
-- institution administrator. This grants profile visibility only; it does
-- not create independent consent or alter guardian report permissions.
create policy "students read profiles of institution assigned guardians"
on public.profiles
for select
to authenticated
using (
  exists (
    select 1
    from public.guardian_student_links l
    where l.student_user_id = (select auth.uid())
      and l.parent_user_id = profiles.id
      and l.status = 'active'::public.membership_status
  )
);
