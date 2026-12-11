-- Match the PostgREST upsert conflict target used by the Flutter client.
create unique index if not exists topic_progress_student_subject_topic_key
on public.topic_progress (student_user_id, subject, topic);