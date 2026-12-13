create or replace function public.is_institution_class_coach(p_class_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.institution_class_members cm
    join public.memberships m
      on m.institution_id = cm.institution_id
     and m.user_id = cm.user_id
     and m.role = 'coach'
     and m.status = 'active'
    where cm.class_id = p_class_id
      and cm.user_id = (select auth.uid())
      and cm.role = 'coach'
  );
$$;

revoke all on function public.is_institution_class_coach(uuid) from public, anon;
grant execute on function public.is_institution_class_coach(uuid) to authenticated;

drop policy if exists institution_class_members_read on public.institution_class_members;
create policy institution_class_members_read
on public.institution_class_members for select to authenticated
using (
  user_id = (select auth.uid())
  or exists (
    select 1 from public.memberships admin
    where admin.institution_id = institution_class_members.institution_id
      and admin.user_id = (select auth.uid())
      and admin.status = 'active'
      and admin.role = 'institution_admin'
  )
  or public.is_institution_class_coach(class_id)
);