-- Institution profile metadata and platform-admin editing workflow.
alter table public.institutions
  add column if not exists contact_person text not null default '',
  add column if not exists contact_email text not null default '',
  add column if not exists contact_phone text not null default '',
  add column if not exists city text not null default '',
  add column if not exists district text not null default '',
  add column if not exists address text not null default '',
  add column if not exists website text not null default '';

alter table public.institutions
  add constraint institutions_contact_person_length check (length(contact_person) <= 160),
  add constraint institutions_contact_email_length check (length(contact_email) <= 254),
  add constraint institutions_contact_phone_length check (length(contact_phone) <= 40),
  add constraint institutions_city_length check (length(city) <= 100),
  add constraint institutions_district_length check (length(district) <= 100),
  add constraint institutions_address_length check (length(address) <= 500),
  add constraint institutions_website_length check (length(website) <= 240);

create or replace function public.get_platform_admin_institutions()
returns jsonb
language plpgsql
security definer
stable
set search_path = ''
as $$
declare result jsonb;
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', institution_id, 'name', institution_name, 'status', institution_status,
    'created_at', institution_created_at, 'contact_person', contact_person,
    'contact_email', contact_email, 'contact_phone', contact_phone,
    'city', city, 'district', district, 'address', address, 'website', website,
    'student_count', student_count, 'coach_count', coach_count,
    'admin_count', admin_count, 'parent_count', parent_count, 'member_count', member_count
  ) order by institution_created_at desc), '[]'::jsonb)
  into result
  from (
    select i.id as institution_id, i.name as institution_name, i.status as institution_status,
      i.created_at as institution_created_at, i.contact_person, i.contact_email,
      i.contact_phone, i.city, i.district, i.address, i.website,
      count(m.id) filter (where m.status = 'active')::integer as member_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'student')::integer as student_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'coach')::integer as coach_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'institution_admin')::integer as admin_count,
      count(m.id) filter (where m.status = 'active' and m.role = 'parent')::integer as parent_count
    from public.institutions i
    left join public.memberships m on m.institution_id = i.id
    group by i.id, i.name, i.status, i.created_at, i.contact_person,
      i.contact_email, i.contact_phone, i.city, i.district, i.address, i.website
  ) institution_rows;
  return result;
end;
$$;

create or replace function public.update_platform_admin_institution(
  p_institution_id uuid, p_name text, p_contact_person text default '',
  p_contact_email text default '', p_contact_phone text default '',
  p_city text default '', p_district text default '', p_address text default '',
  p_website text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  clean_name text := btrim(coalesce(p_name, ''));
  clean_person text := btrim(coalesce(p_contact_person, ''));
  clean_email text := lower(btrim(coalesce(p_contact_email, '')));
  clean_phone text := btrim(coalesce(p_contact_phone, ''));
  clean_city text := btrim(coalesce(p_city, ''));
  clean_district text := btrim(coalesce(p_district, ''));
  clean_address text := btrim(coalesce(p_address, ''));
  clean_website text := btrim(coalesce(p_website, ''));
begin
  if not public.is_platform_admin() then
    raise exception 'Platform admin access required' using errcode = '42501';
  end if;
  if length(clean_name) < 2 or length(clean_name) > 160 then
    raise exception 'Institution name must be between 2 and 160 characters' using errcode = '22023';
  end if;
  if length(clean_person) > 160 or length(clean_email) > 254 or length(clean_phone) > 40
     or length(clean_city) > 100 or length(clean_district) > 100
     or length(clean_address) > 500 or length(clean_website) > 240 then
    raise exception 'One or more institution fields exceed the allowed length' using errcode = '22023';
  end if;
  if clean_email <> '' and clean_email !~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$' then
    raise exception 'Invalid contact email address' using errcode = '22023';
  end if;
  if clean_website <> '' and clean_website !~* '^https?://[^[:space:]]+$' then
    raise exception 'Website must start with http:// or https://' using errcode = '22023';
  end if;

  update public.institutions
  set name = clean_name, contact_person = clean_person, contact_email = clean_email,
      contact_phone = clean_phone, city = clean_city, district = clean_district,
      address = clean_address, website = clean_website, updated_at = now()
  where id = p_institution_id;
  if not found then raise exception 'Institution not found' using errcode = 'P0002'; end if;

  insert into public.platform_audit_logs(actor_user_id, action, target_type, target_id, metadata)
  values (auth.uid(), 'institution.profile_updated', 'institution', p_institution_id,
    jsonb_build_object('updated_fields', jsonb_build_array(
      'name','contact_person','contact_email','contact_phone','city','district','address','website'
    )));

  return jsonb_build_object('id', p_institution_id, 'name', clean_name,
    'contact_person', clean_person, 'contact_email', clean_email,
    'contact_phone', clean_phone, 'city', clean_city, 'district', clean_district,
    'address', clean_address, 'website', clean_website);
end;
$$;

revoke all on function public.get_platform_admin_institutions() from public, anon;
grant execute on function public.get_platform_admin_institutions() to authenticated;
revoke all on function public.update_platform_admin_institution(uuid, text, text, text, text, text, text, text, text) from public, anon;
grant execute on function public.update_platform_admin_institution(uuid, text, text, text, text, text, text, text, text) to authenticated;
