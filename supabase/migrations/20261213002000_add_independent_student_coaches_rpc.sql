create or replace function public.get_independent_student_coaches()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'coach_id', c.coach_user_id,
    'coach_name', coalesce(p.display_name, 'Koç')
  ) order by p.display_name), '[]'::jsonb)
  from public.independent_coach_consents c
  left join public.profiles p on p.id = c.coach_user_id
  where c.student_user_id = auth.uid()
    and c.status = 'active';
$function$;

revoke all on function public.get_independent_student_coaches() from public, anon;
grant execute on function public.get_independent_student_coaches() to authenticated;