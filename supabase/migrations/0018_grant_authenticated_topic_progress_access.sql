-- The topic progress table is protected by row-level security policies.
-- Grant only the table operations required by authenticated student sync.
grant select, insert, update on table public.student_topic_progress to authenticated;
revoke all on table public.student_topic_progress from anon;
