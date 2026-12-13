-- Institution classes, sections, and class-level student/coach membership.
create table public.institution_classes (
  id uuid primary key default gen_random_uuid(),
  institution_id uuid not null references public.institutions(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 120),
  grade_level text not null default '' check (length(grade_level) <= 40),
  section text not null default '' check (length(section) <= 40),
  academic_year text not null check (length(btrim(academic_year)) between 4 and 20),
  status text not null default 'active' check (status in ('active','archived')),
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, institution_id),
  unique (institution_id, academic_year, grade_level, section)
);

create table public.institution_class_members (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null,
  institution_id uuid not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('student','coach')),
  created_at timestamptz not null default now(),
  foreign key (class_id, institution_id)
    references public.institution_classes(id, institution_id) on delete cascade,
  unique (class_id, user_id)
);

create index institution_classes_institution_idx
  on public.institution_classes(institution_id, status, academic_year);
create index institution_class_members_user_idx
  on public.institution_class_members(user_id, role);

create trigger institution_classes_updated_at
before update on public.institution_classes
for each row execute function public.set_updated_at();

alter table public.institution_classes enable row level security;
alter table public.institution_class_members enable row level security;

create policy institution_classes_read_member
on public.institution_classes for select to authenticated
using (
  exists (
    select 1 from public.memberships m
    where m.institution_id = institution_classes.institution_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and m.role in ('institution_admin','coach','student')
  )
);

create policy institution_classes_admin_insert
on public.institution_classes for insert to authenticated
with check (
  created_by = (select auth.uid())
  and exists (
    select 1 from public.memberships m
    where m.institution_id = institution_classes.institution_id
      and m.user_id = (select auth.uid())
      and m.role = 'institution_admin'
      and m.status = 'active'
  )
);

create policy institution_classes_admin_update
on public.institution_classes for update to authenticated
using (
  exists (
    select 1 from public.memberships m
    where m.institution_id = institution_classes.institution_id
      and m.user_id = (select auth.uid())
      and m.role = 'institution_admin'
      and m.status = 'active'
  )
)
with check (
  exists (
    select 1 from public.memberships m
    where m.institution_id = institution_classes.institution_id
      and m.user_id = (select auth.uid())
      and m.role = 'institution_admin'
      and m.status = 'active'
  )
);

create policy institution_classes_admin_delete
on public.institution_classes for delete to authenticated
using (
  exists (
    select 1 from public.memberships m
    where m.institution_id = institution_classes.institution_id
      and m.user_id = (select auth.uid())
      and m.role = 'institution_admin'
      and m.status = 'active'
  )
);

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
  or exists (
    select 1 from public.institution_class_members coach_link
    join public.memberships coach_member
      on coach_member.institution_id = coach_link.institution_id
     and coach_member.user_id = coach_link.user_id
     and coach_member.role = 'coach'
     and coach_member.status = 'active'
    where coach_link.class_id = institution_class_members.class_id
      and coach_link.user_id = (select auth.uid())
      and coach_link.role = 'coach'
  )
);

create policy institution_class_members_admin_insert
on public.institution_class_members for insert to authenticated
with check (
  exists (
    select 1 from public.memberships admin
    where admin.institution_id = institution_class_members.institution_id
      and admin.user_id = (select auth.uid())
      and admin.role = 'institution_admin'
      and admin.status = 'active'
  )
  and exists (
    select 1 from public.memberships member
    where member.institution_id = institution_class_members.institution_id
      and member.user_id = institution_class_members.user_id
      and member.role::text = institution_class_members.role
      and member.status = 'active'
  )
);

create policy institution_class_members_admin_delete
on public.institution_class_members for delete to authenticated
using (
  exists (
    select 1 from public.memberships admin
    where admin.institution_id = institution_class_members.institution_id
      and admin.user_id = (select auth.uid())
      and admin.role = 'institution_admin'
      and admin.status = 'active'
  )
);