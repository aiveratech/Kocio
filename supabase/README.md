# KOCIO Supabase backend setup

This directory contains the database schema and security migrations used by the KOCIO Flutter application.

## Important: migration sequence

**Do not stop after `0001_initial_schema.sql` and `0002_security_hardening.sql`.** The Flutter application uses later schema objects and RPC functions for institution invitations, guardian consent, independent coaching, platform administration, and institution management.

Apply every file in `migrations/` in filename/lexicographic order, from the first `0001_...` file through the latest timestamped migration. Do not skip files or apply them out of order.

For a development or staging project, prefer the Supabase CLI migration workflow:

1. Confirm the linked Supabase project is the intended development/staging project.
2. Back up the database before applying changes to any project with existing data.
3. Review the pending migration list with `supabase migration list`.
4. Apply pending migrations with `supabase db push`.
5. Review the migration list again and confirm that every repository migration is recorded as applied.
6. Run the permission checks below with separate test accounts for platform admin, institution admin, coach, student, and parent.

If migrations were previously pasted manually into the SQL Editor, do not blindly run the complete sequence again. First reconcile the actual database schema and the migration history with the repository; manual SQL execution may not be recorded in the CLI migration history.

## What the migrations cover

The ordered migration set includes:

- Core institutions, profiles, memberships, coach/student relationships, study tasks, exams, topic progress, feedback, and audit events.
- Row Level Security (RLS), function privilege hardening, and caller-bound security-definer helpers.
- Exam catalogs, configurable exam structures, topic tracking, coaching chat, and task comments.
- Institution invitation codes and parent membership support.
- Guardian/student links, consent-based parent access, and student report access.
- Platform administrator foundation, overview RPCs, institution management, and institution-admin invitations.
- Independent coach consent and student/report access workflows.

The migration directory is the source of truth for the exact migration files and their order.

## Application configuration

1. Create a dedicated Supabase project for KOCIO development.
2. Configure the required Authentication sign-in methods and redirect URLs.
3. Configure the Flutter app with that project's URL and publishable/anon key.
4. Never put the Supabase service-role key in Flutter or any other public client.
5. Keep privileged onboarding, account provisioning, and role assignment in trusted server-side functions. Never let a public mobile client grant itself coach, parent, or institution-admin privileges.
6. Do not use a device-local KOCIO student code as a credential or access token.

## Important deployment status

Repository migrations are source files; their presence in GitHub does **not** prove that they have been applied to a live Supabase project. Verify the target project's migration history and schema before testing the app against it.

Do not use real student or guardian data until the migration sequence, RLS policies, authentication flows, and role boundaries have been validated in a non-production environment.

## Minimum manual permission test matrix

| Scenario | Expected |
|---|---|
| Platform admin reads platform overview and manages institutions | Allow only for active platform admins |
| Suspended platform admin accesses platform management | Deny |
| Student reads own profile, tasks, exams, and topic progress | Allow |
| Student reads another student's records | Deny |
| Coach reads an actively assigned student's permitted records | Allow |
| Coach reads an unassigned student's records | Deny |
| Coach reads a student from another institution | Deny |
| Student creates a coach-origin task for themselves | Deny |
| Student changes author/source of a task | Deny |
| Student changes content of a coach-assigned task | Deny |
| Student marks own coach-assigned task complete | Allow |
| Institution admin manages members within their own institution | Allow |
| Institution admin manages members of another institution | Deny |
| Institution admin invites student, coach, or parent to their institution | Allow |
| Parent accesses a student's reports without active consent | Deny |
| Parent accesses reports with valid active consent | Allow |
| Independent coach accesses a student without the required consent | Deny |

This checklist is a minimum validation guide, not a completed security audit. Add automated database/RLS integration tests before production.
