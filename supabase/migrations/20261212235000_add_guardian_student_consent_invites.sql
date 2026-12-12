-- Secure student-initiated guardian linking for institution and independent accounts.
create table if not exists public.guardian_link_invites (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  code_hash text not null unique,
  status text not null default 'pending' check (status in ('pending','accepted','revoked','expired')),
  expires_at timestamptz not null default (now() + interval '7 days'),
  accepted_by uuid references auth.users(id) on delete set null,
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.guardian_link_invites enable row level security;
drop policy if exists guardian_invite_student_read on public.guardian_link_invites;
create policy guardian_invite_student_read on public.guardian_link_invites
for select to authenticated using (student_user_id = (select auth.uid()));
revoke all on public.guardian_link_invites from anon, authenticated;
grant select on public.guardian_link_invites to authenticated;

create table if not exists public.guardian_student_consents (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  parent_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('active','revoked')),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  unique(student_user_id,parent_user_id),
  check(student_user_id <> parent_user_id)
);
alter table public.guardian_student_consents enable row level security;
drop policy if exists guardian_consent_read_parties on public.guardian_student_consents;
create policy guardian_consent_read_parties on public.guardian_student_consents
for select to authenticated using (student_user_id = (select auth.uid()) or parent_user_id = (select auth.uid()));
grant select on public.guardian_student_consents to authenticated;
revoke insert,update,delete on public.guardian_student_consents from anon,authenticated;

create or replace function public.create_guardian_link_invite()
returns text language plpgsql security definer set search_path = '' as $$
declare v_student uuid := auth.uid(); v_code text;
begin
  if v_student is null then raise exception 'Authentication required'; end if;
  v_code := upper(substr(encode(extensions.gen_random_bytes(8),'hex'),1,12));
  insert into public.guardian_link_invites(student_user_id,code_hash)
  values(v_student, encode(extensions.digest(v_code,'sha256'),'hex'));
  return v_code;
end; $$;

create or replace function public.accept_guardian_link_invite(p_code text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_parent uuid := auth.uid(); v_invite public.guardian_link_invites%rowtype;
begin
  if v_parent is null then raise exception 'Authentication required'; end if;
  if p_code is null or length(trim(p_code)) <> 12 then raise exception 'Invalid invite code'; end if;
  select * into v_invite from public.guardian_link_invites
  where code_hash = encode(extensions.digest(upper(trim(p_code)),'sha256'),'hex')
    and status='pending' and expires_at > now() for update;
  if not found then raise exception 'Invite code is invalid or expired'; end if;
  if v_invite.student_user_id = v_parent then raise exception 'Cannot link account to itself'; end if;
  insert into public.guardian_student_consents(student_user_id,parent_user_id,status)
  values(v_invite.student_user_id,v_parent,'active')
  on conflict(student_user_id,parent_user_id) do update set status='active',revoked_at=null;
  update public.guardian_link_invites set status='accepted',accepted_by=v_parent,accepted_at=now() where id=v_invite.id;
  return v_invite.student_user_id;
end; $$;

create or replace function public.revoke_guardian_student_consent(p_parent_user_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.guardian_student_consents set status='revoked',revoked_at=now()
  where student_user_id=auth.uid() and parent_user_id=p_parent_user_id and status='active';
  return found;
end; $$;

revoke all on function public.create_guardian_link_invite() from public,anon;
revoke all on function public.accept_guardian_link_invite(text) from public,anon;
revoke all on function public.revoke_guardian_student_consent(uuid) from public,anon;
grant execute on function public.create_guardian_link_invite() to authenticated;
grant execute on function public.accept_guardian_link_invite(text) to authenticated;
grant execute on function public.revoke_guardian_student_consent(uuid) to authenticated;

drop policy if exists profiles_read_guardian_consented_student on public.profiles;
create policy profiles_read_guardian_consented_student on public.profiles
for select to authenticated using (exists (
  select 1 from public.guardian_student_consents g
  where g.student_user_id=profiles.id and g.parent_user_id=(select auth.uid()) and g.status='active'
));
