create or replace function public.create_platform_admin_institution_admin_invite(p_institution_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  institution_name text;
  invite_code text;
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;
  select name into institution_name from public.institutions
  where id = p_institution_id and status = 'active' for update;
  if not found then raise exception 'Active institution not found' using errcode = 'P0002'; end if;
  invite_code := upper(encode(extensions.gen_random_bytes(6), 'hex'));
  insert into public.institution_invites(institution_id, role, code_hash, created_by, expires_at)
  values (p_institution_id, 'institution_admin',
    encode(extensions.digest(invite_code, 'sha256'), 'hex'), auth.uid(), now() + interval '7 days');
  insert into public.platform_audit_logs(actor_user_id, action, target_type, target_id, metadata)
  values (auth.uid(), 'institution_admin.invite_created', 'institution', p_institution_id,
    jsonb_build_object('institution_name', institution_name, 'role', 'institution_admin', 'expires_in_days', 7));
  return invite_code;
end;
$$;
revoke all on function public.create_platform_admin_institution_admin_invite(uuid) from public, anon;
grant execute on function public.create_platform_admin_institution_admin_invite(uuid) to authenticated;