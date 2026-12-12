-- Follow-up hardening for the coaching chat helper and topic progress RLS.
revoke execute on function public.is_assigned_coach_for_pair(uuid, uuid) from public, anon;
grant execute on function public.is_assigned_coach_for_pair(uuid, uuid) to authenticated;

drop policy if exists "Students read own topic progress" on public.student_topic_progress;
create policy "Students read own topic progress"
  on public.student_topic_progress for select to authenticated
  using ((select auth.uid()) = student_user_id);

drop policy if exists "Students insert own topic progress" on public.student_topic_progress;
create policy "Students insert own topic progress"
  on public.student_topic_progress for insert to authenticated
  with check ((select auth.uid()) = student_user_id);

drop policy if exists "Students update own topic progress" on public.student_topic_progress;
create policy "Students update own topic progress"
  on public.student_topic_progress for update to authenticated
  using ((select auth.uid()) = student_user_id)
  with check ((select auth.uid()) = student_user_id);
