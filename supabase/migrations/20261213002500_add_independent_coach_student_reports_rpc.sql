create or replace function public.get_independent_coach_student_reports()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_result jsonb;
begin
  if v_user_id is null then
    raise exception 'Authentication required';
  end if;

  select coalesce(jsonb_agg(
    jsonb_build_object(
      'student_id', c.student_user_id,
      'student_name', coalesce(p.display_name, 'Öğrenci'),
      'exam_goal', p.exam_goal,
      'target_note', p.target_note,
      'exams', coalesce((select jsonb_agg(to_jsonb(e) order by e.taken_at desc)
        from (select name,taken_at,correct,wrong,empty,subject_results
              from public.exam_records where student_user_id=c.student_user_id
              order by taken_at desc limit 10) e), '[]'::jsonb),
      'topics', coalesce((select jsonb_agg(to_jsonb(t) order by t.subject,t.topic)
        from (select subject,topic,percent,completed from public.topic_progress
              where student_user_id=c.student_user_id order by subject,topic limit 100) t), '[]'::jsonb),
      'tasks', coalesce((select jsonb_agg(to_jsonb(x) order by x.due_at nulls last)
        from (select title,subject,minutes,due_at,status from public.study_tasks
              where student_user_id=c.student_user_id order by due_at nulls last limit 30) x), '[]'::jsonb),
      'week_plan', coalesce((select jsonb_agg(to_jsonb(w) order by w.day)
        from (select day,subject,task,minutes,done from public.week_plan_entries
              where student_user_id=c.student_user_id order by day limit 50) w), '[]'::jsonb),
      'focus_sessions', coalesce((select jsonb_agg(to_jsonb(f) order by f.session_date desc)
        from (select session_date,minutes from public.focus_sessions
              where student_user_id=c.student_user_id order by session_date desc limit 30) f), '[]'::jsonb)
    ) order by p.display_name
  ), '[]'::jsonb)
  into v_result
  from public.independent_coach_consents c
  join public.profiles p on p.id=c.student_user_id
  where c.coach_user_id=v_user_id and c.status='active';

  return v_result;
end;
$function$;

revoke all on function public.get_independent_coach_student_reports() from public, anon;
grant execute on function public.get_independent_coach_student_reports() to authenticated;