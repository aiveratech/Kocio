# KOCIO Supabase backend setup

This directory contains the database schema and security migrations used by the KOCIO Flutter application.

## Important: migration sequence and reconciliation

**Do not stop after `0001_initial_schema.sql` and `0002_security_hardening.sql`.** The Flutter application uses later schema objects and RPC functions for institution invitations, guardian consent, independent coaching, platform administration, and institution management.

The repository currently contains 48 migration files (including the topic-progress reporting alignment, institution roster visibility, consented guardian profile visibility, and pending-membership invitation redemption fixes added on 2026-12-14). The connected KOCIO Supabase project reports 46 applied migration-history entries as of 2026-12-15, including `20261215081857_allow_institution_admin_profile_roster_read`. Two applied entries are not represented as standalone files in this repository:

- `20261212121250_add_exam_structure_source_metadata`
- `20261212204832_fix_guardian_student_report_query`

The live migration history also uses timestamp versions for the early migrations, while this repository currently names those files with `0001_` through `0023_` prefixes. This is migration-history drift and must be reconciled before applying additional migrations.

**Do not run `supabase db push`, replay all SQL files, or mark migrations as applied until the two missing migration definitions and the version mapping have been recovered and reviewed.** The connected database already contains the resulting objects, but the repository must also preserve the exact source history so future environments can be built reproducibly.

For the next safe step, recover the original SQL for the two missing entries from version control or the migration author, compare it with the live schema, restore the missing files with their original version identifiers, and verify the repository-to-database migration mapping. Do not fabricate replacement SQL from the current schema.

## Normal migration workflow after reconciliation

For a fresh development or staging project, prefer the Supabase CLI migration workflow:

1. Confirm the linked Supabase project is the intended development/staging project.
2. Back up the database before applying changes to any project with existing data.
3. Review the pending migration list with `supabase migration list`.
4. Apply only reviewed pending migrations with `supabase db push`.
5. Review the migration list again and confirm that every repository migration is recorded as applied.
6. Run the permission checks below with separate test accounts for platform admin, institution admin, coach, student, and parent.

If migrations were previously pasted manually into the SQL Editor, do not blindly run the complete sequence again. First reconcile the actual database schema and migration history with the repository; manual SQL execution may not be recorded in the CLI migration history.

## What the migrations cover

The migration set includes:

- Core institutions, profiles, memberships, coach/student relationships, study tasks, exams, topic progress, feedback, and audit events.
- Row Level Security (RLS), function privilege hardening, and caller-bound security-definer helpers.
- Exam catalogs, configurable exam structures, topic tracking, coaching chat, and task comments.
- Institution invitation codes and parent membership support.
- Guardian/student links, consent-based parent access, and student report access.
- Platform administrator foundation, overview RPCs, institution management, institution-admin invitations, and editable institution profiles.
- Independent coach consent and student/report access workflows.
- Catalog-backed topic progress in coach and guardian reports, with a legacy topic-progress fallback and assigned-coach read policy.

## Latest institution profile migration

`20261213082856_institution_profile_management.sql` adds institution contact and location fields, extends the platform institution-list RPC, and adds a platform-admin-only profile update RPC. The update is validated server-side and writes an audit event. It has been applied to the connected KOCIO project; verify the matching migration-history entry before deploying the branch to another environment.

## Institution roster profile visibility

`20261215081857_allow_institution_admin_profile_roster_read.sql` was applied to the connected KOCIO project on 2026-12-15. It allows an active institution administrator to read profile rows for active members of that same institution. The policy is tenant-scoped through `is_active_member`; it does not grant cross-institution profile access. This fixes institution roster entries appearing without names when membership rows were visible but profile rows were blocked by RLS.

## Auth user profile name fallback

`20261214090000_ensure_auth_user_profiles.sql` updates the existing `on_auth_user_created` trigger function so every new account receives a non-empty profile display name, preferring signup metadata and falling back to the email local part. It also repairs only blank profile names for existing accounts. Existing non-empty names are preserved. The migration is committed to this branch but has **not** been applied to the connected database; reconcile the migration history described above before deployment.

## Consented guardian profile visibility

`20261214073000_allow_student_to_read_consented_guardian_profile.sql` lets a student read the display profile of a parent only while that student has an active consent for that parent. This complements the existing parent-to-student profile policy and fixes blank guardian names in the student's connection list without exposing unrelated profiles.

## Application configuration

1. Create a dedicated Supabase project for KOCIO development.
2. Configure the required Authentication sign-in methods and redirect URLs.
3. Configure the Flutter app with that project's URL and publishable/anon key.
4. Never put the Supabase service-role key in Flutter or any other public client.
5. Keep privileged onboarding, account provisioning, and role assignment in trusted server-side functions. Never let a public mobile client grant itself coach, parent, or institution-admin privileges.
6. Do not use a device-local KOCIO student code as a credential or access token.

## Deployment and security status

Repository migrations are source files; their presence in GitHub does **not** prove that they have been applied to a live Supabase project. Verify the target project's migration history and schema before testing the app against it.

Do not use real student or guardian data until the migration sequence, RLS policies, authentication flows, and role boundaries have been validated in a non-production environment.

The current Supabase security checks also report leaked-password protection as disabled, authenticated access to several `SECURITY DEFINER` functions, and multiple permissive RLS policies. These findings require function-by-function authorization review and policy consolidation; do not remove `EXECUTE` grants indiscriminately because some RPCs are intentionally used by authenticated app users and perform their own role/consent checks.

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
