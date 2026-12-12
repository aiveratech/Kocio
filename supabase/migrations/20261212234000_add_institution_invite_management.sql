create or replace function public.create_institution_invite_for_workspace(
  p_institution_id uuid,
  p_role public.membership_role
) returns text
language plpgsql
security definer
set search_path = ''
as $$
declare v_code text;
begin
  if auth.uid() is null then raise exception 'Oturum gerekli.'; end if;
  if p_role not in ('student'::public.membership_role, 'coach'::public.membership_role, 'parent'::public.membership_role) then
    raise exception 'Bu rol için davet oluşturulamaz.';
  end if;
  if not exists (
    select 1 from public.memberships m join public.institutions i on i.id = m.institution_id
    where m.user_id = auth.uid() and m.institution_id = p_institution_id
      and m.role = 'institution_admin'::public.membership_role
      and m.status = 'active'::public.membership_status and i.status = 'active'
  ) then raise exception 'Bu kurum için aktif yönetici yetkiniz yok.'; end if;
  v_code := upper(substr(encode(gen_random_bytes(8), 'hex'), 1, 12));
  insert into public.institution_invites (institution_id, role, code_hash, created_by, expires_at)
  values (p_institution_id, p_role, encode(digest(v_code, 'sha256'), 'hex'), auth.uid(), now() + interval '7 days');
  insert into public.audit_events (institution_id, actor_user_id, entity_type, action, metadata)
  values (p_institution_id, auth.uid(), 'institution_invite', 'invite.created',
    jsonb_build_object('role', p_role::text, 'expires_in_days', 7));
  return v_code;
end;
$$;

create or replace function public.get_institution_invites(p_institution_id uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare v_result jsonb;
begin
  if auth.uid() is null or not exists (
    select 1 from public.memberships m where m.user_id = auth.uid()
      and m.institution_id = p_institution_id
      and m.role = 'institution_admin'::public.membership_role
      and m.status = 'active'::public.membership_status
  ) then raise exception 'Bu kurumun davetlerini görüntüleme yetkiniz yok.'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', x.id, 'role', x.role::text, 'created_at', x.created_at,
    'expires_at', x.expires_at, 'redeemed_at', x.redeemed_at, 'revoked_at', x.revoked_at,
    'created_by', x.created_by, 'redeemed_by', x.redeemed_by,
    'status', case when x.revoked_at is not null then 'revoked'
      when x.redeemed_at is not null then 'redeemed'
      when x.expires_at <= now() then 'expired' else 'active' end
  ) order by x.created_at desc), '[]'::jsonb)
  into v_result from public.institution_invites x where x.institution_id = p_institution_id;
  return v_result;
end;
$$;

create or replace function public.revoke_institution_invite(p_institution_id uuid, p_invite_id uuid)
returns void language plpgsql security definer set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.memberships m where m.user_id = auth.uid()
      and m.institution_id = p_institution_id
      and m.role = 'institution_admin'::public.membership_role
      and m.status = 'active'::public.membership_status
  ) then raise exception 'Bu kurumun davetlerini yönetme yetkiniz yok.'; end if;
  update public.institution_invites set revoked_at = now()
  where id = p_invite_id and institution_id = p_institution_id
    and redeemed_at is null and revoked_at is null and expires_at > now();
  if not found then raise exception 'Davet bulunamadı, kullanılmış veya artık iptal edilemiyor.'; end if;
  insert into public.audit_events (institution_id, actor_user_id, entity_type, entity_id, action, metadata)
  values (p_institution_id, auth.uid(), 'institution_invite', p_invite_id, 'invite.revoked', '{}'::jsonb);
end;
$$;

revoke all on function public.create_institution_invite_for_workspace(uuid, public.membership_role) from public, anon;
revoke all on function public.get_institution_invites(uuid) from public, anon;
revoke all on function public.revoke_institution_invite(uuid, uuid) from public, anon;
grant execute on function public.create_institution_invite_for_workspace(uuid, public.membership_role) to authenticated;
grant execute on function public.get_institution_invites(uuid) to authenticated;
grant execute on function public.revoke_institution_invite(uuid, uuid) to authenticated;
