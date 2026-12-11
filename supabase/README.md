# Supabase backend setup

This repository contains a first database migration for the KOCIO shared backend.

## What this migration does

- Creates institutions, profiles, memberships and coach-student relationships.
- Creates student tasks, topic progress, exam records, coach feedback and audit events.
- Enables Row Level Security (RLS) on every application table.
- Adds initial policies for student-owned data and explicitly assigned coaches.

## Apply to a development project

1. Create a Supabase project for KOCIO development.
2. Open the project's SQL Editor.
3. Review and run `migrations/0001_initial_schema.sql` in the empty project.
4. In Authentication settings, configure the sign-in methods and redirect URLs before inviting test users.
5. Create institution and membership onboarding through a trusted server-side workflow; do not let a public mobile client grant itself coach or institution-admin roles.
6. Test with separate student, coach and institution-admin accounts before entering real student data.

## Important security notes

- Never put the Supabase service-role key in the Flutter app.
- Do not use the current device-local KOCIO student code as an authentication credential or access token.
- The schema is an initial baseline and needs a security review and automated RLS tests before production use.
- The migration is not yet applied to a live Supabase project; no project URL or keys are configured in this repository.
- Some onboarding/admin operations intentionally require a trusted server-side process. Do not bypass this by granting broad table access.

## Next implementation step

After a development project is created, configure only the public project URL and anon/publishable key for the Flutter client, add Supabase Auth and secure session storage, then build account linking and roster screens. Keep privileged operations on a trusted server.
