-- Email-bound, class-aware student invitations for spreadsheet imports.
alter table public.institution_invites
  add column if not exists invite_email text,
  add column if not exists invite_display_name text,
  add column if not exists class_id uuid;

do $$
begin
  if not exists (
    select 1 from pg_constraint where conname = 'institution_invites_class_institution_fkey'
  ) then
    alter table public.institution_invites
      add constraint institution_invites_class_institution_fkey
      foreign key (class_id, institution_id)
      references public.institution_classes(id, institution_id)
      on delete set null (class_id);
  end if;
end $$;

create index if not exists institution_invites_email_lookup_idx
  on public.institution_invites(institution_id, lower(invite_email))
  where invite_email is not null;

create or replace function public.create_institution_student_invites(
  p_institution_id uuid,
  p_invites jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_email text;
  v_name text;
  v_class_id uuid;
  v_code text;
  v_results jsonb := '[]'::jsonb;
  v_seen text[] := array[]::text[];
  v_index integer := 0;
  v_existing boolean;
begin
  if auth.uid() is null then
    raise exception 'Oturum gerekli.' using errcode = '28000';
  end if;

  if jsonb_typeof(p_invites) <> 'array'
     or jsonb_array_length(p_invites) < 1
     or jsonb_array_length(p_invites) > 100 then
    raise exception 'Tek seferde 1 ile 100 öğrenci aktarılabilir.';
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
    raise exception 'Bu kurum için aktif yönetici yetkiniz yok.' using errcode = '42501';
  end if;

  for v_item in select value from jsonb_array_elements(p_invites)
  loop
    v_index := v_index + 1;
    v_email := lower(btrim(coalesce(v_item->>'email', '')));
    v_name := btrim(coalesce(v_item->>'display_name', ''));
    v_class_id := nullif(btrim(coalesce(v_item->>'class_id', '')), '')::uuid;

    if v_email !~* '^[A-Z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
       or length(v_email) > 254 then
      raise exception '%. satırda geçersiz e-posta adresi.', v_index;
    end if;
    if length(v_name) < 2 or length(v_name) > 160 then
      raise exception '%. satırda öğrenci adı 2-160 karakter olmalı.', v_index;
    end if;
    if v_email = any(v_seen) then
      raise exception 'Dosyada aynı e-posta birden fazla kez bulunuyor: %', v_email;
    end if;
    v_seen := array_append(v_seen, v_email);

    if v_class_id is not null and not exists (
      select 1 from public.institution_classes c
      where c.id = v_class_id
        and c.institution_id = p_institution_id
        and c.status = 'active'
    ) then
      raise exception '%. satırdaki sınıf bu kuruma ait değil veya aktif değil.', v_index;
    end if;

    perform pg_advisory_xact_lock(hashtextextended(p_institution_id::text || ':' || v_email, 0));

    select exists (
      select 1 from public.institution_invites x
      where x.institution_id = p_institution_id
        and lower(x.invite_email) = v_email
        and x.role = 'student'::public.membership_role
        and x.redeemed_at is null
        and x.revoked_at is null
        and x.expires_at > now()
    ) into v_existing;

    if v_existing then
      v_results := v_results || jsonb_build_array(jsonb_build_object(
        'row', v_index, 'email', v_email, 'display_name', v_name,
        'status', 'already_invited'
      ));
      continue;
    end if;

    v_code := upper(substr(encode(extensions.gen_random_bytes(8), 'hex'), 1, 12));
    insert into public.institution_invites (
      institution_id, role, code_hash, created_by, expires_at,
      invite_email, invite_display_name, class_id
    ) values (
      p_institution_id, 'student'::public.membership_role,
      encode(extensions.digest(v_code, 'sha256'), 'hex'),
      auth.uid(), now() + interval '7 days',
      v_email, v_name, v_class_id
    );

    insert into public.audit_events (
      institution_id, actor_user_id, entity_type, action, metadata
    ) values (
      p_institution_id, auth.uid(), 'institution_invite', 'student.bulk_invite_created',
      jsonb_build_object('email', v_email, 'class_id', v_class_id, 'row', v_index)
    );

    v_results := v_results || jsonb_build_array(jsonb_build_object(
      'row', v_index, 'email', v_email, 'display_name', v_name,
      'class_id', v_class_id, 'invite_code', v_code,
      'expires_at', now() + interval '7 days', 'status', 'created'
    ));
  end loop;

  return jsonb_build_object('institution_id', p_institution_id, 'results', v_results);
end;
$$;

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

  if exists (
    select 1 from public.memberships m
    where m.institution_id = v_invite.institution_id and m.user_id = v_user
  ) then
    raise exception 'You are already a member of this institution';
  end if;

  update public.institution_invites
  set redeemed_by = v_user, redeemed_at = now()
  where id = v_invite.id;

  insert into public.memberships(institution_id, user_id, role, status)
  values (v_invite.institution_id, v_user, v_invite.role, 'active');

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
    jsonb_build_object('role', v_invite.role::text, 'class_id', v_invite.class_id)
  );

  return jsonb_build_object(
    'institution_id', v_invite.institution_id,
    'role', v_invite.role,
    'class_id', v_invite.class_id
  );
end;
$$;

revoke all on function public.create_institution_student_invites(uuid, jsonb) from public, anon;
grant execute on function public.create_institution_student_invites(uuid, jsonb) to authenticated;
revoke all on function public.redeem_institution_invite(text) from public, anon;
grant execute on function public.redeem_institution_invite(text) to authenticated;
