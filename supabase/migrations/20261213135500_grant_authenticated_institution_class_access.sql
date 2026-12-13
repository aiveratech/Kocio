-- Restore table privileges for authenticated users; row-level security policies
-- remain the authorization boundary for institution class data.
grant select, insert, update, delete on table public.institution_classes to authenticated;
grant select, insert, update, delete on table public.institution_class_members to authenticated;
