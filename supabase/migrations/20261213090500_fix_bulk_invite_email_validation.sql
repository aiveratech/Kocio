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
    select 1 from public.memberships m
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

    if v_email !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$'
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
      where c.id = v_class_id and c.institution_id = p_institution_id and c.status = 'active'
    ) then
      raise exception '%. satırdaki sınıf bu kuruma ait değil veya aktif değil.', v_index;
    end if;

    perform pg_advisory_xact_lock(hashtextextended(p_institution_id::text || ':' || v_email, 0));
    select exists (
      select 1 from public.institution_invites x
      where x.institution_id = p_institution_id
        and lower(x.invite_email) = v_email
        and x.role = 'student'::public.membership_role
        and x.redeemed_at is null and x.revoked_at is null and x.expires_at > now()
    ) into v_existing;

    if v_existing then
      v_results := v_results || jsonb_build_array(jsonb_build_object(
        'row', v_index, 'email', v_email, 'display_name', v_name, 'status', 'already_invited'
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
      auth.uid(), now() + interval '7 days', v_email, v_name, v_class_id
    );
    insert into public.audit_events(institution_id, actor_user_id, entity_type, action, metadata)
    values (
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

revoke all on function public.create_institution_student_invites(uuid, jsonb) from public, anon;
grant execute on function public.create_institution_student_invites(uuid, jsonb) to authenticated;
