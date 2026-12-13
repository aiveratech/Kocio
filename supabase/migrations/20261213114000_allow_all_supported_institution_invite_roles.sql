-- Keep the invitation role constraint aligned with every supported membership role.
-- Platform-admin institution setup creates institution_admin invites; institution
-- workspaces can also create parent invites.
alter table public.institution_invites
  drop constraint if exists institution_invites_role_check;

alter table public.institution_invites
  add constraint institution_invites_role_check
  check (
    role = any (
      array[
        'student'::public.membership_role,
        'coach'::public.membership_role,
        'institution_admin'::public.membership_role,
        'parent'::public.membership_role
      ]
    )
  );
