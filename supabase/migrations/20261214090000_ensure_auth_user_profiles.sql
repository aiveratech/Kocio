-- Ensure every authenticated account has a profile row.
-- Institution rosters read public.profiles; accounts created through invite
-- redemption or older signup flows could otherwise appear as "unnamed".
create or replace function public.handle_new_auth_user_profile()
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

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
  after insert on auth.users
  for each row execute function public.handle_new_auth_user_profile();

-- Repair accounts that were created before the profile trigger existed.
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

revoke all on function public.handle_new_auth_user_profile() from public, anon, authenticated;
