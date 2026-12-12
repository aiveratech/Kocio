create or replace function public.create_platform_admin_institution(p_name text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  new_id uuid;
  clean_name text := btrim(coalesce(p_name, ''));
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;
  if length(clean_name) < 2 or length(clean_name) > 160 then
    raise exception 'Institution name must be between 2 and 160 characters' using errcode = '22023';
  end if;
  insert into public.institutions(name, status) values (clean_name, 'active') returning id into new_id;
  insert into public.platform_audit_logs(actor_user_id, action, target_type, target_id, metadata)
  values (auth.uid(), 'institution.created', 'institution', new_id, jsonb_build_object('name', clean_name, 'status', 'active'));
  return jsonb_build_object('id', new_id, 'name', clean_name, 'status', 'active');
end;
$$;

create or replace function public.set_platform_admin_institution_status(p_institution_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  old_status text;
  institution_name text;
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;
  if p_status not in ('active', 'suspended') then
    raise exception 'Invalid institution status' using errcode = '22023';
  end if;
  select status, name into old_status, institution_name from public.institutions where id = p_institution_id for update;
  if not found then raise exception 'Institution not found' using errcode = 'P0002'; end if;
  update public.institutions set status = p_status, updated_at = now() where id = p_institution_id;
  insert into public.platform_audit_logs(actor_user_id, action, target_type, target_id, metadata)
  values (auth.uid(), 'institution.status_changed', 'institution', p_institution_id,
    jsonb_build_object('name', institution_name, 'old_status', old_status, 'new_status', p_status));
  return jsonb_build_object('id', p_institution_id, 'name', institution_name, 'old_status', old_status, 'status', p_status);
end;
$$;

revoke all on function public.create_platform_admin_institution(text) from public, anon;
revoke all on function public.set_platform_admin_institution_status(uuid, text) from public, anon;
grant execute on function public.create_platform_admin_institution(text) to authenticated;
grant execute on function public.set_platform_admin_institution_status(uuid, text) to authenticated;