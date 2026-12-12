create or replace function public.get_platform_admin_institutions()
returns jsonb
language plpgsql
security definer
stable
set search_path = ''
as $$
declare
  result jsonb;
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;

  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'id', institution_id,
        'name', institution_name,
        'status', institution_status,
        'created_at', institution_created_at,
        'student_count', student_count,
        'coach_count', coach_count,
        'admin_count', admin_count,
        'parent_count', parent_count,
        'member_count', member_count
      ) order by institution_created_at desc
    ),
    '[]'::jsonb
  )
  into result
  from (
    select
      i.id as institution_id,
      i.name as institution_name,
      i.status as institution_status,
      i.created_at as institution_created_at,
      count(m.id) filter (where m.status = 'active')::integer as member_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'student')::integer as student_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'coach')::integer as coach_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'institution_admin')::integer as admin_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'parent')::integer as parent_count
    from public.institutions i
    left join public.memberships m on m.institution_id = i.id
    group by i.id, i.name, i.status, i.created_at
  ) institution_rows;

  return result;
end;
$$;

revoke all on function public.get_platform_admin_institutions() from public, anon;
grant execute on function public.get_platform_admin_institutions() to authenticated;