-- Allow institution administrators to read profiles for active members
-- of their own institution. This is required for the institution roster:
-- memberships are visible to admins, but profile rows were previously
-- limited to the account owner and an assigned coach.
create policy "institution admins read profiles of institution members"
on public.profiles
for select
to authenticated
using (
  exists (
    select 1
    from public.memberships m
    where m.user_id = profiles.id
      and m.status = 'active'
      and public.is_active_member(
        m.institution_id,
        array['institution_admin']::public.membership_role[]
      )
  )
);
