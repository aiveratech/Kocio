-- Track curriculum provenance and verification for every exam topic.
alter table public.exam_topics
  add column if not exists source_title text not null default '',
  add column if not exists source_url text not null default '',
  add column if not exists verified_at timestamptz,
  add column if not exists curriculum_year text not null default '',
  add column if not exists verification_status text not null default 'draft'
    check (verification_status in ('draft', 'verified', 'archived'));

create index if not exists exam_topics_verification_idx
  on public.exam_topics(verification_status, curriculum_year);

comment on column public.exam_topics.verification_status is
  'draft: not source-verified; verified: checked against the cited official source; archived: no longer current.';
