-- KOCIO platform-level administrator foundation.
-- Additive migration: existing institution memberships and RLS remain unchanged.

create table if not exists public.platform_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  admin_role text not null default 'super_admin'
    check (admin_role in ('owner', 'super_admin', 'support')),
  status text not null default 'active'
    check (status in ('active', 'suspended')),
  created_at timestamptz not null default now(),
  created_by uuid references auth.users(id),
  updated_at timestamptz not null default now()
);

create table if not exists public.platform_audit_logs (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid references auth.users(id),
  action text not null check (length(trim(action)) between 1 and 120),
  target_type text not null check (length(trim(target_type)) between 1 and 80),
  target_id text,
  metadata jsonb not null default '{}'::jsonb
    check (jsonb_typeof(metadata) = 'object'),
  occurred_at timestamptz not null default now()
);

alter table public.platform_admins enable row level security;
alter table public.platform_audit_logs enable row level security;

create or replace function public.is_platform_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.platform_admins pa
    where pa.user_id = (select auth.uid())
      and pa.status = 'active'
      and pa.admin_role in ('owner', 'super_admin', 'support')
  );
$$;

revoke all on function public.is_platform_admin() from public;
grant execute on function public.is_platform_admin() to authenticated;

drop policy if exists "platform admins read admin directory" on public.platform_admins;
create policy "platform admins read admin directory"
on public.platform_admins for select to authenticated
using (public.is_platform_admin());

drop policy if exists "platform admins read platform audit logs" on public.platform_audit_logs;
create policy "platform admins read platform audit logs"
on public.platform_audit_logs for select to authenticated
using (public.is_platform_admin());

revoke all on public.platform_admins from anon, authenticated;
grant select on public.platform_admins to authenticated;
revoke all on public.platform_audit_logs from anon, authenticated;
grant select on public.platform_audit_logs to authenticated;

-- Bootstrap the first platform owner account.
insert into public.platform_admins (user_id, admin_role, status, created_by)
values ('27180d58-c3cb-4e21-9b17-d8839bdfc208'::uuid, 'owner', 'active',
        '27180d58-c3cb-4e21-9b17-d8839bdfc208'::uuid)
on conflict (user_id) do update
set admin_role = 'owner', status = 'active', updated_at = now();
