create table if not exists public.guardian_student_links (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  parent_user_id uuid not null references auth.users(id) on delete cascade,
  student_user_id uuid not null references auth.users(id) on delete cascade,
  status public.membership_status not null default 'active',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  unique (institution_id,parent_user_id,student_user_id),
  check (parent_user_id <> student_user_id)
);
alter table public.guardian_student_links enable row level security;
revoke all on public.guardian_student_links from anon, authenticated;
grant select on public.guardian_student_links to authenticated;
create policy guardian_link_read_self on public.guardian_student_links
for select to authenticated using (
  parent_user_id = (select auth.uid()) or student_user_id = (select auth.uid())
  or exists (select 1 from public.memberships m
    where m.institution_id = guardian_student_links.institution_id
      and m.user_id = (select auth.uid())
      and m.role = 'institution_admin' and m.status = 'active')
);
create policy guardian_link_admin_insert on public.guardian_student_links
for insert to authenticated with check (
  created_by = (select auth.uid()) and exists (select 1 from public.memberships m
    where m.institution_id = guardian_student_links.institution_id
      and m.user_id = (select auth.uid())
      and m.role = 'institution_admin' and m.status = 'active')
);
create policy guardian_link_admin_update on public.guardian_student_links
for update to authenticated using (
  exists (select 1 from public.memberships m where m.institution_id = guardian_student_links.institution_id and m.user_id = (select auth.uid()) and m.role = 'institution_admin' and m.status = 'active')
) with check (
  exists (select 1 from public.memberships m where m.institution_id = guardian_student_links.institution_id and m.user_id = (select auth.uid()) and m.role = 'institution_admin' and m.status = 'active')
);
create or replace function public.create_institution_invite(p_role public.membership_role)
returns text language plpgsql security definer set search_path = '' as $$
declare v_user uuid := (select auth.uid()); v_institution uuid; v_code text;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_role not in ('student','coach','parent') then raise exception 'Only student, coach or parent invitations are allowed'; end if;
  select m.institution_id into v_institution from public.memberships m
  where m.user_id=v_user and m.role='institution_admin' and m.status='active'
  order by m.created_at asc limit 1;
  if v_institution is null then raise exception 'Active institution administrator membership required'; end if;
  v_code := upper(encode(extensions.gen_random_bytes(6),'hex'));
  insert into public.institution_invites(institution_id,role,code_hash,created_by,expires_at)
  values(v_institution,p_role,encode(extensions.digest(v_code,'sha256'),'hex'),v_user,now()+interval '7 days');
  return v_code;
end; $$;
