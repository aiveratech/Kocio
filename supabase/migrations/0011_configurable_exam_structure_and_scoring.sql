-- Configurable exam structure: sessions, subjects, topics and versioned scoring rules.
create table public.exam_sessions (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exam_catalog(id) on delete cascade,
  code text not null check (length(trim(code)) between 1 and 80),
  name text not null check (length(trim(name)) between 1 and 160),
  duration_minutes integer check (duration_minutes between 1 and 1440),
  question_count integer check (question_count between 1 and 1000),
  valid_from date,
  valid_until date,
  is_active boolean not null default true,
  sort_order integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(exam_id, code),
  check (valid_until is null or valid_from is null or valid_until >= valid_from)
);

create table public.exam_subjects (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exam_catalog(id) on delete cascade,
  session_id uuid references public.exam_sessions(id) on delete cascade,
  code text not null check (length(trim(code)) between 1 and 80),
  name text not null check (length(trim(name)) between 1 and 160),
  question_count integer check (question_count between 1 and 1000),
  sort_order integer not null default 100,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(exam_id, session_id, code)
);

create table public.exam_topics (
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null references public.exam_subjects(id) on delete cascade,
  parent_topic_id uuid references public.exam_topics(id) on delete cascade,
  code text not null check (length(trim(code)) between 1 and 100),
  name text not null check (length(trim(name)) between 1 and 240),
  sort_order integer not null default 100,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(subject_id, code)
);

create table public.exam_scoring_rules (
  id uuid primary key default gen_random_uuid(),
  exam_id uuid not null references public.exam_catalog(id) on delete cascade,
  session_id uuid references public.exam_sessions(id) on delete cascade,
  rule_code text not null check (length(trim(rule_code)) between 1 and 100),
  version_label text not null check (length(trim(version_label)) between 1 and 80),
  effective_from date,
  effective_until date,
  rules jsonb not null default '{}'::jsonb check (jsonb_typeof(rules) = 'object'),
  source_title text not null default '',
  source_url text not null default '',
  verified_at timestamptz,
  is_active boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(exam_id, session_id, rule_code, version_label),
  check (effective_until is null or effective_from is null or effective_until >= effective_from)
);

create index exam_sessions_exam_idx on public.exam_sessions(exam_id, sort_order);
create index exam_subjects_exam_idx on public.exam_subjects(exam_id, sort_order);
create index exam_topics_subject_idx on public.exam_topics(subject_id, sort_order);
create index exam_scoring_rules_exam_idx on public.exam_scoring_rules(exam_id, effective_from desc);

create trigger exam_sessions_updated_at before update on public.exam_sessions
for each row execute function public.set_updated_at();
create trigger exam_subjects_updated_at before update on public.exam_subjects
for each row execute function public.set_updated_at();
create trigger exam_topics_updated_at before update on public.exam_topics
for each row execute function public.set_updated_at();
create trigger exam_scoring_rules_updated_at before update on public.exam_scoring_rules
for each row execute function public.set_updated_at();

alter table public.exam_sessions enable row level security;
alter table public.exam_subjects enable row level security;
alter table public.exam_topics enable row level security;
alter table public.exam_scoring_rules enable row level security;

create policy "authenticated users read active exam sessions"
on public.exam_sessions for select to authenticated
using (is_active = true and exists (select 1 from public.exam_catalog e where e.id = exam_id and e.is_active = true));

create policy "authenticated users read active exam subjects"
on public.exam_subjects for select to authenticated
using (is_active = true and exists (select 1 from public.exam_catalog e where e.id = exam_id and e.is_active = true));

create policy "authenticated users read active exam topics"
on public.exam_topics for select to authenticated
using (is_active = true and exists (
  select 1 from public.exam_subjects s join public.exam_catalog e on e.id = s.exam_id
  where s.id = subject_id and s.is_active = true and e.is_active = true
));

create policy "authenticated users read active scoring rules"
on public.exam_scoring_rules for select to authenticated
using (is_active = true and exists (select 1 from public.exam_catalog e where e.id = exam_id and e.is_active = true));

grant select on public.exam_sessions, public.exam_subjects, public.exam_topics, public.exam_scoring_rules to authenticated;
revoke all on public.exam_sessions, public.exam_subjects, public.exam_topics, public.exam_scoring_rules from anon;
