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
