create or replace function public.get_guardian_student_reports()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_result jsonb;
begin
  if v_user_id is null or not exists (
    select 1 from public.memberships m
    where m.user_id = v_user_id
      and m.role = 'parent'::public.membership_role
      and m.status = 'active'::public.membership_status
  ) then
    raise exception 'Active parent membership required';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'student_id', l.student_user_id,
      'student_name', coalesce(p.display_name, 'Öğrenci'),
      'exam_goal', p.exam_goal,
      'target_note', p.target_note,
      'exams', coalesce((select jsonb_agg(to_jsonb(e) order by e.taken_at desc)
        from (select name,taken_at,correct,wrong,empty,subject_results
              from public.exam_records where student_user_id=l.student_user_id
              order by taken_at desc limit 10) e), '[]'::jsonb),
      'topics', coalesce((select jsonb_agg(to_jsonb(t) order by t.subject,t.topic)
        from (select subject,topic,percent,completed from public.topic_progress
              where student_user_id=l.student_user_id order by subject,topic limit 100) t), '[]'::jsonb),
      'tasks', coalesce((select jsonb_agg(to_jsonb(x) order by x.due_at nulls last)
        from (select title,subject,minutes,due_at,status from public.study_tasks
              where student_user_id=l.student_user_id order by due_at nulls last limit 30) x), '[]'::jsonb),
      'week_plan', coalesce((select jsonb_agg(to_jsonb(w) order by w.day)
        from (select day,subject,task,minutes,done from public.week_plan_entries
              where student_user_id=l.student_user_id order by day limit 50) w), '[]'::jsonb),
      'focus_sessions', coalesce((select jsonb_agg(to_jsonb(f) order by f.session_date desc)
        from (select session_date,minutes from public.focus_sessions
              where student_user_id=l.student_user_id order by session_date desc limit 30) f), '[]'::jsonb)
    ) order by p.display_name
  ), '[]'::jsonb)
  into v_result
  from public.guardian_student_links l
  join public.memberships pm on pm.institution_id=l.institution_id
    and pm.user_id=l.parent_user_id
    and pm.role='parent'::public.membership_role
    and pm.status='active'::public.membership_status
  join public.memberships sm on sm.institution_id=l.institution_id
    and sm.user_id=l.student_user_id
    and sm.role='student'::public.membership_role
    and sm.status='active'::public.membership_status
  join public.profiles p on p.id=l.student_user_id
  where l.parent_user_id=v_user_id
    and l.status='active'::public.membership_status;

  return v_result;
end;
$$;

revoke all on function public.get_guardian_student_reports() from public, anon;
grant execute on function public.get_guardian_student_reports() to authenticated;
