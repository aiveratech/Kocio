-- Ensure every authenticated account has a profile row.
-- Institution rosters read public.profiles; older signup flows could otherwise
-- create an active membership without a usable profile display name.
--
-- Replace the existing auth trigger function instead of adding a second
-- trigger. The on_auth_user_created trigger is installed by migration 0002.
create or replace function public.handle_new_auth_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  resolved_name text;
begin
  resolved_name := coalesce(
    nullif(btrim(new.raw_user_meta_data ->> 'display_name'), ''),
    nullif(btrim(new.raw_user_meta_data ->> 'full_name'), ''),
    nullif(btrim(split_part(coalesce(new.email, ''), '@', 1)), ''),
    'Kullanıcı'
  );

  insert into public.profiles (id, display_name)
  values (new.id, resolved_name)
  on conflict (id) do update
    set display_name = excluded.display_name,
        updated_at = now()
    where btrim(coalesce(public.profiles.display_name, '')) = '';

  return new;
end;
$$;

-- Repair accounts that were created before the profile-name fallback existed.
-- Existing non-empty profile names are deliberately preserved.
insert into public.profiles (id, display_name)
select
  u.id,
  coalesce(
    nullif(btrim(u.raw_user_meta_data ->> 'display_name'), ''),
    nullif(btrim(u.raw_user_meta_data ->> 'full_name'), ''),
    nullif(btrim(split_part(coalesce(u.email, ''), '@', 1)), ''),
    'Kullanıcı'
  )
from auth.users u
on conflict (id) do update
  set display_name = excluded.display_name,
      updated_at = now()
  where btrim(coalesce(public.profiles.display_name, '')) = '';

revoke all on function public.handle_new_auth_user() from public, anon, authenticated;
