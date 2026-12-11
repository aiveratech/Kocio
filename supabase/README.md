# Supabase backend setup

The `migrations` folder contains the initial schema and a follow-up security-hardening migration.

## Apply to a development project

1. Create a Supabase project for KOCIO development.
2. Open the SQL Editor.
3. Run `migrations/0001_initial_schema.sql` in the empty project.
4. Run `migrations/0002_security_hardening.sql`.
5. Configure Authentication sign-in methods and redirect URLs.
6. Create institution and membership onboarding through a trusted server-side workflow. Do not allow a public mobile client to grant itself coach or institution-admin roles.
7. Test with separate student, coach and institution-admin accounts before using real student records.

## What the migrations provide

- Institutions, profiles, memberships and coach-student relationships.
- Tasks, topic progress, exams, coach feedback and append-only audit events.
- Row Level Security (RLS) policies for student-owned data and assigned coaches.
- Automatic profile row creation for new Auth users.
- Institution-admin-only membership and coach/student relationship management.
- Guards against changing task ownership/origin or altering the content of coach assignments from a student session.

## Security notes

- Never put the Supabase service-role key in Flutter.
- Do not use the device-local KOCIO student code as a credential or access token.
- This schema is an initial baseline, not a completed security audit. Add automated RLS tests before production.
- The migration is not applied to a live project; no project URL or keys are configured in this repository.
- Trusted onboarding/admin operations must remain server-side.

## Minimum manual permission test matrix

| Scenario | Expected |
|---|---|
| Student reads own profile/tasks/exams/topics | Allow |
| Student reads another student's records | Deny |
| Coach reads actively assigned student's profile and records | Allow |
| Coach reads unassigned student's records | Deny |
| Coach reads student from another institution | Deny |
| Student creates a coach-origin task for themselves | Deny |
| Student changes author/source of a task | Deny |
| Student changes title/minutes of coach-assigned task | Deny |
| Student marks own coach-assigned task complete | Allow |
| Institution admin assigns coach and student in same institution | Allow |
| Institution admin links a coach/student without active matching membership | Deny |
| Coach assigns another coach as owner or changes membership roles | Deny |

