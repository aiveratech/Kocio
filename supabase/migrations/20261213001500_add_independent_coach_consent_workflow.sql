create table if not exists public.independent_coach_invites (
  id uuid primary key default gen_random_uuid(),
  coach_user_id uuid not null references auth.users(id) on delete cascade,
  code_hash bytea not null,
  status text not null default 'pending' check (status in ('pending','accepted','revoked','expired')),
  expires_at timestamptz not null default (now() + interval '7 days'),
  accepted_by uuid references auth.users(id) on delete set null,
  accepted_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.independent_coach_consents (
  id uuid primary key default gen_random_uuid(),
  coach_user_id uuid not null references auth.users(id) on delete cascade,
  student_user_id uuid not null references auth.users(id) on delete cascade,
  status text not null default 'active' check (status in ('active','revoked')),
  created_at timestamptz not null default now(),
  revoked_at timestamptz,
  constraint independent_coach_consents_pair_unique unique (coach_user_id, student_user_id),
  constraint independent_coach_consents_no_self_link check (coach_user_id <> student_user_id)
);

create index if not exists independent_coach_invites_owner_idx
  on public.independent_coach_invites(coach_user_id, created_at desc);
create index if not exists independent_coach_consents_student_idx
  on public.independent_coach_consents(student_user_id, status);
create index if not exists independent_coach_consents_coach_idx
  on public.independent_coach_consents(coach_user_id, status);

alter table public.independent_coach_invites enable row level security;
alter table public.independent_coach_consents enable row level security;

drop policy if exists independent_coach_invites_read_owner on public.independent_coach_invites;
create policy independent_coach_invites_read_owner
  on public.independent_coach_invites for select to authenticated
  using (coach_user_id = (select auth.uid()));

drop policy if exists independent_coach_consents_read_parties on public.independent_coach_consents;
create policy independent_coach_consents_read_parties
  on public.independent_coach_consents for select to authenticated
  using (coach_user_id = (select auth.uid()) or student_user_id = (select auth.uid()));

create or replace function public.create_independent_coach_invite()
returns text
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_code text;
begin
  if v_user_id is null then raise exception 'Authentication required'; end if;
  v_code := upper(encode(extensions.gen_random_bytes(6), 'hex'));
  insert into public.independent_coach_invites(coach_user_id, code_hash)
  values (v_user_id, extensions.digest(v_code, 'sha256'));
  return v_code;
end;
$function$;

create or replace function public.accept_independent_coach_invite(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_user_id uuid := auth.uid();
  v_invite public.independent_coach_invites%rowtype;
begin
  if v_user_id is null then raise exception 'Authentication required'; end if;
  if p_code is null or length(trim(p_code)) <> 12 then raise exception 'Invalid invitation code'; end if;
  select * into v_invite from public.independent_coach_invites
  where code_hash = extensions.digest(upper(trim(p_code)), 'sha256')
    and status = 'pending' and expires_at > now()
  for update;
  if not found then raise exception 'Invitation is invalid, expired, or already used'; end if;
  if v_invite.coach_user_id = v_user_id then raise exception 'Self connection is not allowed'; end if;
  insert into public.independent_coach_consents(coach_user_id, student_user_id, status)
  values (v_invite.coach_user_id, v_user_id, 'active')
  on conflict (coach_user_id, student_user_id) do update
    set status = 'active', revoked_at = null, created_at = now();
  update public.independent_coach_invites
    set status = 'accepted', accepted_by = v_user_id, accepted_at = now()
    where id = v_invite.id;
  return v_invite.coach_user_id;
end;
$function$;

create or replace function public.revoke_independent_coach_consent(p_coach_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  update public.independent_coach_consents
  set status = 'revoked', revoked_at = now()
  where coach_user_id = p_coach_user_id
    and student_user_id = auth.uid()
    and status = 'active';
  if not found then raise exception 'Active coach connection not found'; end if;
end;
$function$;

create or replace function public.get_independent_coach_students()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $function$
  select coalesce(jsonb_agg(jsonb_build_object(
    'student_id', c.student_user_id,
    'student_name', coalesce(p.display_name, 'Öğrenci'),
    'exam_goal', p.exam_goal,
    'target_note', p.target_note
  ) order by p.display_name), '[]'::jsonb)
  from public.independent_coach_consents c
  join public.profiles p on p.id = c.student_user_id
  where c.coach_user_id = auth.uid() and c.status = 'active';
$function$;

revoke all on function public.create_independent_coach_invite() from public, anon;
revoke all on function public.accept_independent_coach_invite(text) from public, anon;
revoke all on function public.revoke_independent_coach_consent(uuid) from public, anon;
revoke all on function public.get_independent_coach_students() from public, anon;
grant execute on function public.create_independent_coach_invite() to authenticated;
grant execute on function public.accept_independent_coach_invite(text) to authenticated;
grant execute on function public.revoke_independent_coach_consent(uuid) to authenticated;
grant execute on function public.get_independent_coach_students() to authenticated;