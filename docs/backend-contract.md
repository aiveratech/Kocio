# KOCIO Shared Backend Contract

**Status:** provider-neutral contract and target architecture. The current Flutter client already uses Supabase Auth, PostgREST tables, RLS-protected queries and role-scoped RPCs; this document describes the intended contract, not a claim that the backend is unimplemented.

This contract defines the boundary between the Flutter student app, future coach web panel and institution workspace. It is provider-neutral until identity and hosting choices are made.

## Roles and access

- `student`: access only their own profile, study tasks, topics, exams, weekly plan, focus sessions and feedback visible to them.
- `coach`: access only students explicitly assigned to that coach; create/update assignments and feedback for those students.
- `institution_admin`: manage members and coach-student assignments inside their institution only.
- `platform_admin`: operational role, never granted to ordinary institution staff.

Every protected request must be authorized server-side. Hiding a client button is not authorization.

## Core records

All server records have immutable UUID `id`, `createdAt`, `updatedAt` and integer `version`. Dates use UTC ISO-8601.

- **User:** `id, email, displayName, status`. Authentication credentials belong to the identity provider, never the student profile.
- **Institution:** `id, name, status`.
- **Membership:** `id, institutionId, userId, role, status`. Roles are scoped to a membership.
- **StudentProfile:** `id, userId, institutionId, studentNumber?, displayName, examGoal, targetNote`.
- **CoachStudent:** `id, institutionId, coachUserId, studentUserId, status, assignedAt, endedAt?`. This explicit relationship authorizes coach access.
- **StudyTask:** `id, studentUserId, title, subject, minutes, dueAt?, status, source, createdByUserId`. Source is `student` or `coach`.
- **TopicProgress:** `id, studentUserId, subject, topic, percent, completed`.
- **ExamRecord:** `id, studentUserId, name, takenAt, correct, wrong, empty, subjectResults[]`.
- **CoachFeedback:** `id, studentUserId, coachUserId, feedback, nextAction, actionStatus, createdAt`.
- **AuditEvent:** `id, actorUserId, institutionId, entityType, entityId, action, occurredAt, metadata`. Append-only for sensitive access and changes.

The current device-local `studentId` is not an account ID, invitation token or proof of identity. Never grant access using it.

## API v1

All endpoints are under `/api/v1`. Protected endpoints require a verified bearer token. The server derives identity and role from that token; clients cannot impersonate another user by submitting a `userId` or role.

| Method | Path | Purpose |
|---|---|---|
| GET | `/me` | Current user and scoped memberships |
| GET | `/institutions/{institutionId}/students` | Paginated, authorized roster |
| GET | `/students/{studentId}/overview` | Student summary |
| GET/PATCH | `/students/{studentId}/profile` | Read/update permitted profile fields |
| GET/POST | `/students/{studentId}/tasks` | List/create tasks |
| PATCH/DELETE | `/tasks/{taskId}` | Update/delete authorized task |
| GET/POST | `/students/{studentId}/exams` | List/create exam records |
| GET/POST | `/students/{studentId}/topics` | List/create topic progress |
| GET/POST | `/students/{studentId}/coach-feedback` | Read/create feedback |
| GET/POST | `/students/{studentId}/coach-assignments` | List/create coach assignments |
| POST | `/sync/changes` | Exchange versioned client changes |

Roster responses must be institution-scoped, paginated and limited to fields needed by the screen.

## Sync and conflict handling

- Server becomes authoritative after explicit account linking.
- Updates include record `id` and last-seen `version`; stale writes return `409 Conflict` with the current record.
- Offline changes use idempotency keys and are retried safely.
- Deletions create server tombstones so older offline devices cannot restore deleted records.
- Local data is not uploaded until sign-in and explicit account linking are complete.

## Security and privacy

1. Enforce institution boundaries and coach-student assignment checks on every server request.
2. Use TLS; store refresh tokens in platform secure storage, not SharedPreferences.
3. Never expose student records through public or guessable student codes.
4. Rate-limit login, invitations, roster and report endpoints.
5. Audit access and role/assignment changes without logging unnecessary student data.
6. Define export, correction, deletion and retention workflows before launch.
7. Never embed API secrets, service-role keys or database credentials in Flutter.
8. Validate lengths, ranges, ownership and state transitions on the server.

## Delivery sequence

1. Select identity provider and backend hosting; configure development/production environments.
2. Implement authentication, memberships and authorization tests.
3. Implement institution roster and coach-student assignment lifecycle.
4. Implement tasks, exams, topics and feedback APIs.
5. Add secure token storage and Flutter API repository.
6. Add explicit local-to-account migration, conflict handling and audit logging.
7. Build the coach web panel against the same API and run end-to-end permission tests.

## Current implementation boundary

The Flutter app uses Supabase for authentication and role/workspace resolution, institution and independent-coach rosters, invitation and consent flows, coach task assignment, exam/topic records, and selected student planning data. SharedPreferences remains the local cache and offline store. Some data classes still require explicit/manual synchronization, and the client does not yet implement a complete versioned conflict-resolution and deletion-tombstone protocol described above. Coach and guardian reporting must use the catalog-backed `student_topic_progress` source, with legacy `topic_progress` retained only as a fallback for unmigrated records.
