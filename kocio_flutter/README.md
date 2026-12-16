# KOCIO Flutter Mobile

KOCIO is a student study-planning and coaching app foundation built with Flutter.

## Current mobile capabilities

- Student profile and device-local student code
- Daily tasks and weekly study planner
- Topic progress and exam/net tracking
- Focus sessions and coaching notes
- Progress report copy workflow
- Supabase-backed institution coach roster, student reports and coach task assignment
- Institution invitation, parent consent and independent coach connection flows
- Role-aware account/workspace routing, including platform administration

## Build

Run locally with `flutter pub get` and `flutter run`, or use `.github/workflows/flutter-android.yml` to build a release APK.

## Data and backend status

The app uses Supabase Auth and a shared Supabase database for account identity, active memberships, role-aware workspaces, institution rosters, invitations, coach/student relationships, guardian consent, coach tasks, exam records and catalog-backed topic progress. SharedPreferences remains the local cache and offline store. Signed-in student workspaces now restore cloud learning records on account load. Uploading local changes remains explicit for daily tasks, weekly plans, notes, focus sessions, exams and topic progress; complete bidirectional sync, deletion tombstones and conflict resolution are still pending. The displayed local student code is a device-local identifier only; it is not a login or invitation credential.

See [the shared backend contract](../docs/backend-contract.md) for the proposed roles, API surface, sync rules and security requirements. This is a design baseline, not a deployed service.

## Supabase authentication configuration

The app now includes an email/password sign-in and registration interface. It initializes Supabase only when both compile-time values are supplied:

- `SUPABASE_URL`
- `SUPABASE_ANON_KEY` (or the Supabase publishable client key)

For GitHub Actions, add repository Actions secrets with those exact names. The Android workflow passes them to Flutter using `--dart-define`. If they are absent, the account screen remains in an explicitly unconfigured state and local app features continue to work.

For a local build:

```bash
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_PUBLIC_CLIENT_KEY
```

Never use the Supabase service-role key in a mobile app or GitHub build variables. It bypasses Row Level Security. The public client key is designed for client use only when RLS is correctly configured.

Authentication and selected coach/student flows are connected to Supabase. Local-to-account migration, fully automatic bidirectional synchronization and conflict resolution still need dedicated implementation and end-to-end validation. Institution roles must continue to be granted only through trusted invitation and server-side membership flows.
