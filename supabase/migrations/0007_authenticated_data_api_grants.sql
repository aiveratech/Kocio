-- Expose KOCIO tables to the Data API for signed-in app users only.
-- RLS remains enabled on every table and continues to enforce row-level access.
grant select, insert, update, delete on
  public.institutions,
  public.profiles,
  public.memberships,
  public.coach_students,
  public.study_tasks,
  public.topic_progress,
  public.exam_records,
  public.coach_feedback,
  public.audit_events
to authenticated;

revoke all on
  public.institutions,
  public.profiles,
  public.memberships,
  public.coach_students,
  public.study_tasks,
  public.topic_progress,
  public.exam_records,
  public.coach_feedback,
  public.audit_events
from anon;