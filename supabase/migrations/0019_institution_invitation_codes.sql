-- One-time institution invitations. Codes are stored only as SHA-256 hashes.
create table if not exists public.institution_invites (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  role public.membership_role not null check (role in ('student','coach')),
  code_hash text not null unique,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  redeemed_by uuid references auth.users(id),
  redeemed_at timestamptz,
  revoked_at timestamptz,
  check (expires_at > created_at)
);
alter table public.institution_invites enable row level security;
revoke all on public.institution_invites from anon, authenticated;

create or replace function public.create_institution_invite(p_role public.membership_role)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_institution uuid;
  v_code text;
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_role not in ('student','coach') then raise exception 'Only student or coach invitations are allowed'; end if;
  select m.institution_id into v_institution
  from public.memberships m
  where m.user_id = v_user and m.role = 'institution_admin' and m.status = 'active'
  order by m.created_at asc limit 1;
  if v_institution is null then raise exception 'Active institution administrator membership required'; end if;
  v_code := upper(encode(extensions.gen_random_bytes(6), 'hex'));
  insert into public.institution_invites(institution_id, role, code_hash, created_by, expires_at)
  values (v_institution, p_role, encode(extensions.digest(v_code, 'sha256'), 'hex'), v_user, now() + interval '7 days');
  return v_code;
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
begin
  if v_user is null then raise exception 'Authentication required'; end if;
  if p_code is null or length(trim(p_code)) < 8 or length(trim(p_code)) > 32 then raise exception 'Invalid invitation code'; end if;
  update public.institution_invites
  set redeemed_by = v_user, redeemed_at = now()
  where code_hash = encode(extensions.digest(upper(trim(p_code)), 'sha256'), 'hex')
    and redeemed_at is null and revoked_at is null and expires_at > now()
  returning * into v_invite;
  if not found then raise exception 'Invitation code is invalid, expired, or already used'; end if;
  if exists (select 1 from public.memberships m where m.institution_id = v_invite.institution_id and m.user_id = v_user) then
    raise exception 'You are already a member of this institution';
  end if;
  insert into public.memberships(institution_id,user_id,role,status)
  values (v_invite.institution_id,v_user,v_invite.role,'active');
  return jsonb_build_object('institution_id',v_invite.institution_id,'role',v_invite.role);
exception when others then
  if v_invite.id is not null then
    update public.institution_invites set redeemed_by = null, redeemed_at = null where id = v_invite.id;
  end if;
  raise;
end;
$$;

revoke all on function public.create_institution_invite(public.membership_role) from public, anon;
revoke all on function public.redeem_institution_invite(text) from public, anon;
grant execute on function public.create_institution_invite(public.membership_role) to authenticated;
grant execute on function public.redeem_institution_invite(text) to authenticated;
