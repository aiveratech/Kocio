-- Fix workspace invitation code generation with explicit pgcrypto schema qualification.
create or replace function public.create_institution_invite_for_workspace(
  p_institution_id uuid,
  p_role public.membership_role
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
begin
  if auth.uid() is null then raise exception 'Oturum gerekli.'; end if;
  if p_role not in (
    'student'::public.membership_role,
    'coach'::public.membership_role,
    'parent'::public.membership_role
  ) then
    raise exception 'Bu rol için davet oluşturulamaz.';
  end if;
  if not exists (
    select 1
    from public.memberships m
    join public.institutions i on i.id = m.institution_id
    where m.user_id = auth.uid()
      and m.institution_id = p_institution_id
      and m.role = 'institution_admin'::public.membership_role
      and m.status = 'active'::public.membership_status
      and i.status = 'active'
  ) then
    raise exception 'Bu kurum için aktif yönetici yetkiniz yok.';
  end if;

  v_code := upper(substr(encode(extensions.gen_random_bytes(8), 'hex'), 1, 12));
  insert into public.institution_invites (
    institution_id, role, code_hash, created_by, expires_at
  ) values (
    p_institution_id, p_role,
    encode(extensions.digest(v_code, 'sha256'), 'hex'),
    auth.uid(), now() + interval '7 days'
  );
  insert into public.audit_events (
    institution_id, actor_user_id, entity_type, action, metadata
  ) values (
    p_institution_id, auth.uid(), 'institution_invite', 'invite.created',
    jsonb_build_object('role', p_role::text, 'expires_in_days', 7)
  );
  return v_code;
end;
$$;

revoke all on function public.create_institution_invite_for_workspace(uuid, public.membership_role) from public, anon;
grant execute on function public.create_institution_invite_for_workspace(uuid, public.membership_role) to authenticated;
