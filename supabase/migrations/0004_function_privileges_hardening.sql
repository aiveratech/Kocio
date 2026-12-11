-- KOCIO function privilege hardening.
-- RLS helper functions remain executable by signed-in users because policies call them.
revoke execute on function public.is_active_member(uuid, public.membership_role[]) from public, anon;
revoke execute on function public.is_assigned_coach(uuid) from public, anon;
revoke execute on function public.is_student_in_institution(uuid, uuid) from public, anon;
revoke execute on function public.is_coach_in_institution(uuid, uuid) from public, anon;

grant execute on function public.is_active_member(uuid, public.membership_role[]) to authenticated;
grant execute on function public.is_assigned_coach(uuid) to authenticated;
grant execute on function public.is_student_in_institution(uuid, uuid) to authenticated;
grant execute on function public.is_coach_in_institution(uuid, uuid) to authenticated;

-- Trigger-only functions must not be callable as public RPC endpoints.
revoke execute on function public.handle_new_auth_user() from public, anon, authenticated;
revoke execute on function public.guard_study_task_update() from public, anon, authenticated;
revoke execute on function public.guard_coach_feedback_update() from public, anon, authenticated;
revoke execute on function public.set_updated_at() from public, anon, authenticated;
revoke execute on function public.reject_audit_event_mutation() from public, anon, authenticated;

-- Pin search_path on all remaining trigger functions flagged by the linter.
alter function public.set_updated_at() set search_path = '';
alter function public.reject_audit_event_mutation() set search_path = '';
