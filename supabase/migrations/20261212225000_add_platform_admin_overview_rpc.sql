create or replace function public.get_platform_admin_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  result jsonb;
begin
  if not public.is_platform_admin() then
    raise exception 'Platform administrator access required'
      using errcode = '42501';
  end if;

  select jsonb_build_object(
    'total_users', (select count(*) from auth.users),
    'active_institutions', (select count(*) from public.institutions where status = 'active'),
    'suspended_institutions', (select count(*) from public.institutions where status = 'suspended'),
    'active_students', (select count(*) from public.memberships where status = 'active' and role = 'student'),
    'active_coaches', (select count(*) from public.memberships where status = 'active' and role = 'coach'),
    'active_parents', (select count(*) from public.memberships where status = 'active' and role = 'parent'),
    'institution_admins', (select count(*) from public.memberships where status = 'active' and role = 'institution_admin'),
    'active_coach_assignments', (select count(*) from public.coach_students where status = 'active'),
    'audit_events', (select count(*) from public.platform_audit_logs)
  ) into result;

  return result;
end;
$$;

revoke all on function public.get_platform_admin_overview() from public;
grant execute on function public.get_platform_admin_overview() to authenticated;
