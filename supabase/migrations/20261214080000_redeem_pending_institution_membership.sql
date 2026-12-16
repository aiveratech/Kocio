-- Allow a matching pending membership to be activated by its invitation.
-- Active memberships remain non-redeemable; suspended or role-mismatched
-- memberships require administrator review and are never silently reactivated.

create or replace function public.redeem_institution_invite(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_invite public.institution_invites%rowtype;
  v_user_email text := lower(coalesce(auth.jwt() ->> 'email', ''));
  v_existing_role public.membership_role;
  v_existing_status public.membership_status;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_code is null or length(trim(p_code)) < 8 or length(trim(p_code)) > 32 then
    raise exception 'Invalid invitation code';
  end if;

  select * into v_invite
  from public.institution_invites
  where code_hash = encode(extensions.digest(upper(trim(p_code)), 'sha256'), 'hex')
    and redeemed_at is null and revoked_at is null and expires_at > now()
  for update;

  if not found then
    raise exception 'Invitation code is invalid, expired, or already used';
  end if;

  if v_invite.invite_email is not null
     and (v_user_email = '' or v_user_email <> lower(v_invite.invite_email)) then
    raise exception 'Bu davet yalnızca davet edilen e-posta hesabıyla kullanılabilir.'
      using errcode = '42501';
  end if;

  select m.role, m.status
    into v_existing_role, v_existing_status
  from public.memberships m
  where m.institution_id = v_invite.institution_id
    and m.user_id = v_user
  for update;

  if found then
    if v_existing_status = 'invited'::public.membership_status
       and v_existing_role = v_invite.role then
      update public.memberships
      set status = 'active'::public.membership_status,
          updated_at = now()
      where institution_id = v_invite.institution_id
        and user_id = v_user;
    elsif v_existing_status = 'active'::public.membership_status then
      raise exception 'You are already an active member of this institution';
    else
      raise exception 'Existing institution membership requires administrator review';
    end if;
  else
    insert into public.memberships(institution_id, user_id, role, status)
    values (v_invite.institution_id, v_user, v_invite.role, 'active'::public.membership_status);
  end if;

  update public.institution_invites
  set redeemed_by = v_user, redeemed_at = now()
  where id = v_invite.id;

  if v_invite.invite_display_name is not null then
    insert into public.profiles(id, display_name)
    values (v_user, v_invite.invite_display_name)
    on conflict (id) do update
      set display_name = excluded.display_name;
  end if;

  if v_invite.class_id is not null and v_invite.role = 'student'::public.membership_role then
    insert into public.institution_class_members(class_id, institution_id, user_id, role)
    values (v_invite.class_id, v_invite.institution_id, v_user, 'student')
    on conflict (class_id, user_id) do nothing;
  end if;

  insert into public.audit_events(institution_id, actor_user_id, entity_type, entity_id, action, metadata)
  values (
    v_invite.institution_id, v_user, 'institution_invite', v_invite.id,
    'invite.redeemed',
    jsonb_build_object(
      'role', v_invite.role::text,
      'class_id', v_invite.class_id,
      'membership_action', case
        when v_existing_status = 'invited'::public.membership_status then 'activated'
        else 'created'
      end
    )
  );

  return jsonb_build_object(
    'institution_id', v_invite.institution_id,
    'role', v_invite.role,
    'class_id', v_invite.class_id
  );
end;
$$;

revoke all on function public.redeem_institution_invite(text) from public, anon;
grant execute on function public.redeem_institution_invite(text) to authenticated;
