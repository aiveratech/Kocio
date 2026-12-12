-- Flexible national exam catalog and multi-exam student profiles.
create table public.exam_catalog (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (length(trim(code)) between 2 and 80),
  name text not null check (length(trim(name)) between 2 and 160),
  category text not null check (length(trim(category)) between 2 and 100),
  education_level text not null default 'Genel' check (length(education_level) <= 80),
  description text not null default '' check (length(description) <= 500),
  is_active boolean not null default true,
  sort_order integer not null default 100,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.student_exam_profiles (
  id uuid primary key default gen_random_uuid(),
  student_user_id uuid not null references auth.users(id) on delete cascade,
  exam_id uuid not null references public.exam_catalog(id) on delete restrict,
  is_primary boolean not null default false,
  target_date date,
  target_note text not null default '' check (length(target_note) <= 500),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(student_user_id, exam_id)
);

create index student_exam_profiles_student_idx
  on public.student_exam_profiles(student_user_id, is_primary desc);

create trigger exam_catalog_updated_at before update on public.exam_catalog
for each row execute function public.set_updated_at();
create trigger student_exam_profiles_updated_at before update on public.student_exam_profiles
for each row execute function public.set_updated_at();

alter table public.exam_catalog enable row level security;
alter table public.student_exam_profiles enable row level security;

create policy "authenticated users read active exam catalog"
on public.exam_catalog for select to authenticated
using (is_active = true);

create policy "students and assigned coaches read exam profiles"
on public.student_exam_profiles for select to authenticated
using (student_user_id = (select auth.uid()) or public.is_assigned_coach(student_user_id));

create policy "students manage own exam profiles"
on public.student_exam_profiles for all to authenticated
using (student_user_id = (select auth.uid()))
with check (student_user_id = (select auth.uid()));

grant select on public.exam_catalog to authenticated;
grant select, insert, update, delete on public.student_exam_profiles to authenticated;
revoke all on public.exam_catalog, public.student_exam_profiles from anon;

insert into public.exam_catalog (code,name,category,education_level,description,sort_order) values
('ILKOKUL_OKUL','İlkokul ders ve kazanım takibi','Okul sınavları','İlkokul','1-4. sınıf ders, kazanım ve yazılı takibi',10),
('ORTAOKUL_OKUL','Ortaokul ders ve yazılıları','Okul sınavları','Ortaokul','5-8. sınıf ders, kazanım ve yazılı takibi',20),
('LGS','LGS','Ortaöğretime geçiş','Ortaokul','Liselere Geçiş Sistemi',21),
('IOKBS','İOKBS Bursluluk','Bursluluk','İlkokul / Ortaokul','MEB bursluluk sınavı',22),
('BILSEM','BİLSEM','Yetenek ve özel eğitim','İlkokul','Bilim ve sanat merkezleri öğrenci tanılama',23),
('TYT','TYT','Yükseköğretime geçiş','Lise','Temel Yeterlilik Testi',30),
('AYT','AYT','Yükseköğretime geçiş','Lise','Alan Yeterlilik Testleri',31),
('YDT','YDT','Yükseköğretime geçiş','Lise','Yabancı Dil Testi',32),
('YKS_OZEL_YETENEK','YKS Özel Yetenek','Yükseköğretime geçiş','Lise','Özel yetenek programları için hazırlık',33),
('MSU','MSÜ','Askerî öğrenci seçimi','Lise','Millî Savunma Üniversitesi aday belirleme',34),
('KPSS_LISANS','KPSS Lisans','Kamu personeli','Lisans','Genel Yetenek-Genel Kültür ve alan oturumları',40),
('KPSS_ONLISANS','KPSS Ön Lisans','Kamu personeli','Ön lisans','Ön lisans düzeyi kamu personeli seçme',41),
('KPSS_ORTAOGRETIM','KPSS Ortaöğretim','Kamu personeli','Ortaöğretim','Ortaöğretim düzeyi kamu personeli seçme',42),
('KPSS_DHBT','KPSS DHBT','Kamu personeli','Çeşitli','Din Hizmetleri Alan Bilgisi Testi',43),
('AGS','MEB-AGS','Öğretmenlik','Lisans','Millî Eğitim Akademisi Giriş Sınavı',44),
('OABT','ÖABT','Öğretmenlik','Lisans','Öğretmenlik Alan Bilgisi Testi',45),
('ALES','ALES','Akademik','Lisans / Lisansüstü','Akademik Personel ve Lisansüstü Eğitimi Giriş Sınavı',50),
('YDS','YDS','Yabancı dil','Lisans','Yabancı Dil Bilgisi Seviye Tespit Sınavı',51),
('E_YDS','e-YDS','Yabancı dil','Lisans','Elektronik Yabancı Dil Sınavı',52),
('YOKDIL','YÖKDİL','Akademik yabancı dil','Lisans / Lisansüstü','Yükseköğretim Kurumları Yabancı Dil Sınavı',53),
('E_TEP','e-TEP','Yabancı dil','Lisans','Elektronik İngilizce Yeterlik Sınavı',54),
('TR_YOS','TR-YÖS','Uluslararası öğrenci','Lise','Türkiye Yurt Dışından Öğrenci Kabul Sınavı',55),
('TUS','TUS','Sağlık uzmanlık','Tıp','Tıpta Uzmanlık Eğitimi Giriş Sınavı',60),
('DUS','DUS','Sağlık uzmanlık','Diş hekimliği','Diş Hekimliğinde Uzmanlık Eğitimi Giriş Sınavı',61),
('EUS','EUS','Sağlık uzmanlık','Eczacılık','Eczacılıkta Uzmanlık Eğitimi Giriş Sınavı',62),
('STS','STS','Denklik','Çeşitli','Seviye Tespit Sınavları',63),
('HMGS','HMGS','Mesleki yeterlik','Hukuk','Hukuk Mesleklerine Giriş Sınavı',64),
('SAYISTAY','Sayıştay sınavları','Kamu ve mesleki','Lisans','Sayıştay denetçi yardımcılığı ve ilgili sınavlar',65),
('GOREVDE_YUKSELME','Görevde Yükselme','Kurum içi sınav','Çeşitli','Kurumların görevde yükselme sınavları',70),
('UNVAN_DEGISIKLIGI','Unvan Değişikliği','Kurum içi sınav','Çeşitli','Kurumların unvan değişikliği sınavları',71),
('EHLIYET','Ehliyet sınavı','Sürücü sınavları','Genel','Teorik ve uygulamalı sürücü sınavı',80),
('USTALIK_KALFALIK','Ustalık ve kalfalık','Mesleki yeterlik','Mesleki eğitim','Mesleki eğitim ve beceri sınavları',81),
('ACIK_LISE','Açık Öğretim Lisesi','Okul sınavları','Lise','Açık lise dönem sınavları',82),
('UNIVERSITE_HAZIRLIK','Üniversite hazırlık / yeterlik','Üniversite sınavları','Üniversite','Üniversitelerin hazırlık atlama ve yeterlik sınavları',83)
on conflict (code) do update set
  name = excluded.name,
  category = excluded.category,
  education_level = excluded.education_level,
  description = excluded.description,
  sort_order = excluded.sort_order,
  updated_at = now();

