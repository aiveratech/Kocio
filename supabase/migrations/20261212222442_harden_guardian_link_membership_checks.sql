-- Ensure guardian links can only connect active parent and student memberships
-- within the same institution. The application UI is not an authorization boundary.

drop policy if exists guardian_link_admin_insert on public.guardian_student_links;
create policy guardian_link_admin_insert
on public.guardian_student_links
for insert
to authenticated
with check (
  created_by = (select auth.uid())
  and exists (
    select 1 from public.memberships admin
    where admin.institution_id = guardian_student_links.institution_id
      and admin.user_id = (select auth.uid())
      and admin.role = 'institution_admin'::public.membership_role
      and admin.status = 'active'::public.membership_status
  )
  and exists (
    select 1 from public.memberships parent_member
    where parent_member.institution_id = guardian_student_links.institution_id
      and parent_member.user_id = guardian_student_links.parent_user_id
      and parent_member.role = 'parent'::public.membership_role
      and parent_member.status = 'active'::public.membership_status
  )
  and exists (
    select 1 from public.memberships student_member
    where student_member.institution_id = guardian_student_links.institution_id
      and student_member.user_id = guardian_student_links.student_user_id
      and student_member.role = 'student'::public.membership_role
      and student_member.status = 'active'::public.membership_status
  )
);

drop policy if exists guardian_link_admin_update on public.guardian_student_links;
create policy guardian_link_admin_update
on public.guardian_student_links
for update
to authenticated
using (
  exists (
    select 1 from public.memberships admin
    where admin.institution_id = guardian_student_links.institution_id
      and admin.user_id = (select auth.uid())
      and admin.role = 'institution_admin'::public.membership_role
      and admin.status = 'active'::public.membership_status
  )
)
with check (
  exists (
    select 1 from public.memberships admin
    where admin.institution_id = guardian_student_links.institution_id
      and admin.user_id = (select auth.uid())
      and admin.role = 'institution_admin'::public.membership_role
      and admin.status = 'active'::public.membership_status
  )
  and exists (
    select 1 from public.memberships parent_member
    where parent_member.institution_id = guardian_student_links.institution_id
      and parent_member.user_id = guardian_student_links.parent_user_id
      and parent_member.role = 'parent'::public.membership_role
      and parent_member.status = 'active'::public.membership_status
  )
  and exists (
    select 1 from public.memberships student_member
    where student_member.institution_id = guardian_student_links.institution_id
      and student_member.user_id = guardian_student_links.student_user_id
      and student_member.role = 'student'::public.membership_role
      and student_member.status = 'active'::public.membership_status
  )
);
