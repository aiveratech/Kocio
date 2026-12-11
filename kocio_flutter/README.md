# KOCIO Flutter Mobile

KOCIO is a student study-planning and coaching app foundation built with Flutter.

## Current mobile capabilities

- Student profile and device-local student code
- Daily tasks and weekly study planner
- Topic progress and exam/net tracking
- Focus sessions and coaching notes
- Progress report copy workflow
- Coach panel preview using the current device's local data

## Build

Run locally with `flutter pub get` and `flutter run`, or use `.github/workflows/flutter-android.yml` to build a release APK.

## Data and backend status

The app currently stores records locally with SharedPreferences. It is **not** connected to production authentication, a shared cloud database, a coach account, an institution roster or remote task assignment. The displayed student code is a device-local identifier only; it is not a login or invitation credential.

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

Authentication UI does not yet migrate local student records, assign institution roles, or connect coach/student screens to remote records. Those require the database migrations to be applied to a real project and trusted onboarding flows to be configured.
