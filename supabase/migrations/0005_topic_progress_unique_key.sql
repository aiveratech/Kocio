-- Allow one topic progress row per student, subject, and topic.
create unique index if not exists topic_progress_student_subject_topic_uidx
on public.topic_progress (student_user_id, lower(subject), lower(topic));