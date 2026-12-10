import { useEffect, useMemo, useState } from 'react';
import { Link } from 'react-router-dom';
import { ArrowLeft, BookOpen, CalendarDays, CheckCircle2, ClipboardList, GraduationCap, MessageCircle, Plus, Target, TrendingUp, BarChart3, Trophy, Trash2 } from 'lucide-react';

type Task = { id: number; subject: string; topic: string; minutes: number; done: boolean };
type SubjectResult = { subject: string; correct: number; wrong: number; empty: number };
type Exam = { id: number; title: string; date: string; subjects: SubjectResult[]; net: number };
const initialTasks: Task[] = [
  { id: 1, subject: 'Türkçe', topic: 'Paragrafta anlam', minutes: 40, done: true },
  { id: 2, subject: 'Matematik', topic: 'Problemler', minutes: 60, done: false },
  { id: 3, subject: 'Tarih', topic: 'Osmanlı kültür ve medeniyet', minutes: 35, done: false },
  { id: 4, subject: 'Coğrafya', topic: 'Türkiye’nin iklimi', minutes: 30, done: false },
];
const subjects = ['Türkçe', 'Matematik', 'Tarih', 'Coğrafya', 'Vatandaşlık', 'Eğitim Bilimleri', 'Fen Bilimleri'];
const blankResults = (): SubjectResult[] => subjects.map(subject => ({ subject, correct: 0, wrong: 0, empty: 0 }));
const netOf = (s: SubjectResult) => Math.max(0, s.correct - s.wrong / 4);
const fmt = (n: number) => Number(n.toFixed(2)).toLocaleString('tr-TR');
function readDemo<T>(key: string, fallback: T): T {
  try {
    if (typeof window === 'undefined') return fallback;
    const saved = window.localStorage.getItem('kocio-demo-v1-' + key);
    return saved ? JSON.parse(saved) as T : fallback;
  } catch { return fallback; }
}

export default function DemoMode() {
  const [name, setName] = useState(() => readDemo('name', 'Demo Öğrenci'));
  const [tasks, setTasks] = useState(() => readDemo('tasks', initialTasks));
  const [note, setNote] = useState('');
  const [notes, setNotes] = useState<string[]>(() => readDemo('notes', ['Bugün hedefim 3 saat verimli çalışmak.']));
  const [active, setActive] = useState('plan');
  const [examTitle, setExamTitle] = useState('Haftalık Genel Deneme');
  const [examResults, setExamResults] = useState<SubjectResult[]>(() => readDemo('examResults', blankResults()));
  const [exams, setExams] = useState<Exam[]>(() => readDemo('exams', []));
  useEffect(() => {
    try {
      window.localStorage.setItem('kocio-demo-v1-name', JSON.stringify(name));
      window.localStorage.setItem('kocio-demo-v1-tasks', JSON.stringify(tasks));
      window.localStorage.setItem('kocio-demo-v1-notes', JSON.stringify(notes));
      window.localStorage.setItem('kocio-demo-v1-examResults', JSON.stringify(examResults));
      window.localStorage.setItem('kocio-demo-v1-exams', JSON.stringify(exams));
    } catch { /* Device storage may be unavailable; demo remains usable in memory. */ }
  }, [name, tasks, notes, examResults, exams]);
  const completed = tasks.filter(task => task.done).length;
  const progress = Math.round((completed / tasks.length) * 100);
  const totalMinutes = useMemo(() => tasks.filter(task => task.done).reduce((sum, task) => sum + task.minutes, 0), [tasks]);
  const totalNet = examResults.reduce((sum, s) => sum + netOf(s), 0);
  const latest = exams[0];
  const bestSubject = useMemo(() => subjects.map(subject => ({ subject, net: exams.reduce((sum, exam) => sum + (exam.subjects.find(s => s.subject === subject) ? netOf(exam.subjects.find(s => s.subject === subject)!) : 0), 0) })).sort((a,b)=>b.net-a.net)[0], [exams]);

  const updateResult = (subject: string, key: 'correct'|'wrong'|'empty', value: number) => {
    setExamResults(prev => prev.map(item => item.subject === subject ? { ...item, [key]: Math.max(0, Math.min(200, value)) } : item));
  };
  const saveExam = () => {
    const record: Exam = { id: Date.now(), title: examTitle.trim() || 'Deneme sınavı', date: new Date().toLocaleDateString('tr-TR'), subjects: examResults.map(s => ({...s})).filter(s => s.correct+s.wrong+s.empty > 0), net: totalNet };
    if (!record.subjects.length) return;
    setExams(prev => [record, ...prev]);
    setExamResults(blankResults());
  };

  return (
    <main className="min-h-screen bg-[#F5F8FD] text-slate-900">
      <header style={{ paddingTop: 'env(safe-area-inset-top)' }} className="sticky top-0 z-20 border-b border-slate-200/80 bg-white/95 shadow-sm backdrop-blur">
        <div className="mx-auto flex max-w-6xl items-center justify-between px-4 py-3">
          <div className="flex items-center gap-3"><div className="grid h-11 w-11 place-items-center rounded-2xl bg-[#102B54] text-white text-xl font-black shadow-lg shadow-blue-950/15">K</div><div><div className="font-black tracking-wide text-[#102B54]">KOCIO</div><div className="text-xs text-slate-500">Öğrenci çalışma merkezi</div></div></div>
          <Link to="/" className="flex items-center gap-2 text-sm font-semibold text-slate-600"><ArrowLeft size={16}/> Ana sayfa</Link>
        </div>
      </header>
      <div className="mx-auto max-w-6xl px-4 py-6 sm:px-6 sm:py-8">
        <div className="mb-6 rounded-2xl border border-blue-200 bg-gradient-to-r from-blue-50 to-white p-4 text-sm leading-6 text-blue-950"><b>Demo modu:</b> Bu sürüm sunucu veya ücretli yapay zekâ bağlantısı olmadan çalışır. Girdiğin görevler ve deneme kayıtları bu oturumda tutulur; gerçek hesap/veri senkronizasyonu değildir.</div>
        <section className="mb-6 grid gap-4 md:grid-cols-[1.5fr_1fr]">
          <div className="relative overflow-hidden rounded-[28px] bg-gradient-to-br from-[#102B54] via-[#153D70] to-[#1677FF] p-6 text-white shadow-xl shadow-blue-950/15 sm:p-7"><div className="absolute -right-12 -top-16 h-48 w-48 rounded-full bg-white/10 blur-2xl"/><div className="relative"><div className="text-sm text-blue-200">Merhaba,</div><input value={name} onChange={e=>setName(e.target.value)} aria-label="Öğrenci adı" className="mt-1 w-full max-w-md border-b border-blue-200/40 bg-transparent text-2xl font-bold outline-none"/><p className="mt-3 text-sm text-blue-100">Bugünkü küçük adımların, büyük hedeflerine ulaşmanı sağlayacak.</p><div className="mt-6 flex items-center gap-3"><div className="grid h-12 w-12 place-items-center rounded-2xl bg-white/10"><Target/></div><div><div className="text-2xl font-black">{progress}%</div><div className="text-xs text-blue-200">Günlük plan tamamlandı</div></div></div><div className="mt-3 h-2 overflow-hidden rounded-full bg-white/15"><div className="h-full rounded-full bg-[#55B3FF] transition-all" style={{width:`${progress}%`}}/></div></div></div>
          <div className="grid grid-cols-2 gap-3"><Stat icon={<CheckCircle2/>} label="Tamamlanan görev" value={`${completed}/${tasks.length}`}/><Stat icon={<TrendingUp/>} label="Çalışma süresi" value={`${totalMinutes} dk`}/><Stat icon={<CalendarDays/>} label="Haftalık hedef" value="24 saat"/><Stat icon={<GraduationCap/>} label="Hedef sınav" value="KPSS"/></div>
        </section>
        <nav className="mb-5 flex flex-wrap gap-2">{[{id:'plan',label:'Çalışma planım',icon:<ClipboardList size={17}/>},{id:'notes',label:'Koç notlarım',icon:<MessageCircle size={17}/>},{id:'analysis',label:'Deneme analizi',icon:<BarChart3 size={17}/>},{id:'progress',label:'Gelişimim',icon:<Trophy size={17}/>},{id:'resources',label:'Ders alanım',icon:<BookOpen size={17}/>}].map(tab=><button key={tab.id} onClick={()=>setActive(tab.id)} className={`flex items-center gap-2 rounded-xl px-4 py-3 text-sm font-bold shadow-sm transition ${active===tab.id?'bg-[#1677FF] text-white shadow-blue-500/20':'border border-slate-200 bg-white text-slate-600 hover:border-blue-200 hover:text-blue-700'}`}>{tab.icon}{tab.label}</button>)}</nav>
        {active==='plan' && <section className="rounded-3xl border border-slate-200/80 bg-white p-5 shadow-sm"><div className="mb-4 flex items-center justify-between"><div><h2 className="text-lg font-extrabold text-[#102B54]">Bugünün çalışma programı</h2><p className="text-xs text-slate-500">Görevleri tamamladıkça işaretle.</p></div><span className="rounded-full bg-blue-50 px-3 py-1 text-xs font-bold text-blue-700">Demo plan</span></div><div className="space-y-3">{tasks.map(task=><label key={task.id} className={`flex cursor-pointer items-center gap-3 rounded-2xl border p-4 transition ${task.done?'border-emerald-200 bg-emerald-50/60':'border-slate-200 hover:border-blue-200'}`}><input type="checkbox" checked={task.done} onChange={e=>setTasks(prev=>prev.map(item=>item.id===task.id?{...item,done:e.target.checked}:item))} className="h-5 w-5 accent-blue-600"/><div className="min-w-0 flex-1"><div className={`font-bold ${task.done?'text-emerald-800':'text-[#102B54]'}`}>{task.subject} · {task.topic}</div><div className="mt-1 text-xs text-slate-500">{task.minutes} dakika</div></div>{task.done&&<CheckCircle2 className="text-emerald-600" size={20}/>}</label>)}</div></section>}
        {active==='notes' && <section className="rounded-3xl border border-slate-200/80 bg-white p-5 shadow-sm"><h2 className="mb-3 text-lg font-extrabold text-[#102B54]">Koç notları</h2><form onSubmit={e=>{e.preventDefault();if(note.trim()){setNotes(prev=>[note.trim(),...prev]);setNote('');}}} className="mb-4 flex gap-2"><input value={note} onChange={e=>setNote(e.target.value)} placeholder="Yeni notunu yaz..." className="min-w-0 flex-1 rounded-xl border border-slate-200 px-4 py-3 outline-none focus:border-blue-500"/><button aria-label="Not ekle" className="rounded-xl bg-[#1677FF] px-4 text-white"><Plus/></button></form><div className="space-y-2">{notes.map((item,index)=><div key={`${index}-${item}`} className="rounded-xl bg-slate-50 p-4 text-sm">{item}</div>)}</div></section>}
        {active==='analysis' && <section className="space-y-4">
          <div className="rounded-3xl border border-slate-200/80 bg-white p-5 shadow-sm"><div className="mb-4 flex flex-wrap items-center justify-between gap-3"><div><h2 className="text-xl font-black text-[#102B54]">Deneme sonuçlarını gir</h2><p className="mt-1 text-sm text-slate-500">Her ders için doğru, yanlış ve boş sayısını yaz.</p></div><span className="rounded-full bg-blue-50 px-3 py-1.5 text-xs font-bold text-blue-700">4 yanlış = 1 doğru götürür</span></div><input value={examTitle} onChange={e=>setExamTitle(e.target.value)} className="mb-4 w-full rounded-xl border border-slate-200 px-4 py-3 font-semibold outline-none focus:border-blue-500" placeholder="Deneme adı"/><div className="space-y-3">{examResults.map(item=><div key={item.subject} className="grid grid-cols-[1fr_repeat(3, minmax(54px,76px))] items-center gap-2 rounded-2xl bg-slate-50 p-3"><div className="min-w-0"><div className="truncate text-sm font-bold text-[#102B54]">{item.subject}</div><div className="text-xs text-slate-500">Net: <b className="text-blue-700">{fmt(netOf(item))}</b></div></div>{(['correct','wrong','empty'] as const).map((key,i)=><label key={key} className="text-center text-[10px] font-semibold text-slate-500">{['Doğru','Yanlış','Boş'][i]}<input type="number" min="0" max="200" value={item[key]} onChange={e=>updateResult(item.subject,key,Number(e.target.value))} className="mt-1 w-full rounded-lg border border-slate-200 bg-white px-1 py-2 text-center text-sm font-bold text-slate-800 outline-none focus:border-blue-500"/></label>)}</div>)}</div><div className="mt-5 flex flex-wrap items-center justify-between gap-3 rounded-2xl bg-[#102B54] p-4 text-white"><div><div className="text-xs text-blue-200">Toplam deneme neti</div><div className="text-3xl font-black">{fmt(totalNet)}</div></div><button onClick={saveExam} disabled={!examResults.some(s=>s.correct+s.wrong+s.empty>0)} className="rounded-xl bg-[#1677FF] px-5 py-3 text-sm font-bold text-white disabled:opacity-40">Denemeyi kaydet</button></div></div>
          <div className="rounded-3xl border border-slate-200/80 bg-white p-5 shadow-sm"><h3 className="mb-3 font-extrabold text-[#102B54]">Kayıtlı denemeler</h3>{exams.length===0?<p className="rounded-xl bg-slate-50 p-4 text-sm text-slate-500">Henüz deneme kaydı yok. İlk denemeni yukarıdan ekleyebilirsin.</p>:<div className="space-y-2">{exams.map(exam=><div key={exam.id} className="flex items-center justify-between gap-3 rounded-xl border border-slate-100 p-4"><div><div className="font-bold text-[#102B54]">{exam.title}</div><div className="text-xs text-slate-500">{exam.date} · {exam.subjects.length} ders</div></div><div className="text-right"><div className="text-xl font-black text-[#1677FF]">{fmt(exam.net)}</div><div className="text-[10px] text-slate-500">NET</div></div></div>)}</div>}</div>
        </section>}
        {active==='progress' && <section className="space-y-4"><div className="grid gap-3 sm:grid-cols-3"><ProgressCard label="Çalışma planı" value={`${progress}%`} detail={`${completed} / ${tasks.length} görev`}/><ProgressCard label="Toplam deneme" value={String(exams.length)} detail="Kaydedilen sınav"/><ProgressCard label="Son deneme neti" value={latest?fmt(latest.net):'—'} detail={latest?.title || 'Henüz kayıt yok'}/></div><div className="rounded-3xl border border-slate-200/80 bg-white p-5 shadow-sm"><h2 className="mb-4 text-lg font-extrabold text-[#102B54]">Ders bazlı başarı haritası</h2>{subjects.map(subject=>{const net=exams.reduce((sum,exam)=>sum+(exam.subjects.find(s=>s.subject===subject)?netOf(exam.subjects.find(s=>s.subject===subject)!):0),0);const pct=Math.min(100,Math.round(net/40*100));return <div key={subject} className="mb-4 last:mb-0"><div className="mb-1 flex justify-between text-sm"><span className="font-semibold text-slate-700">{subject}</span><span className="font-bold text-[#1677FF]">{fmt(net)} net</span></div><div className="h-2.5 overflow-hidden rounded-full bg-slate-100"><div className="h-full rounded-full bg-gradient-to-r from-[#55B3FF] to-[#1677FF]" style={{width:`${pct}%`}}/></div></div>})}{exams.length===0&&<p className="mt-3 text-xs text-slate-500">Başarı haritası, deneme sonuçlarını kaydettikçe dolacak.</p>}</div><div className="rounded-3xl bg-gradient-to-br from-[#102B54] to-[#1677FF] p-5 text-white shadow-lg"><div className="flex items-center gap-2"><Trophy/><h3 className="font-extrabold">Gelişim özeti</h3></div><p className="mt-2 text-sm leading-6 text-blue-100">{exams.length? `En yüksek toplam netin ${fmt(Math.max(...exams.map(e=>e.net)))}. ${bestSubject?.net? `Toplam kayıtlarında ${bestSubject.subject} öne çıkıyor.`:''}`:'İlk denemeni kaydet. KOCIO ders bazlı güçlü ve gelişime açık alanlarını burada gösterecek.'}</p></div></section>}
        {active==='resources' && <section className="grid gap-3 sm:grid-cols-2"><Resource title="Konu takip" detail="Çalışma planındaki konuları tamamladıkça işaretle. İlerleme göstergen anında güncellenir."/><Resource title="Deneme analizi" detail="Doğru, yanlış ve boş sayılarını gir; netlerin otomatik hesaplansın ve deneme geçmişine kaydedilsin."/><Resource title="Yapay zekâ koçu" detail="Bu demo sürümünde canlı yapay zekâ bağlantısı yok. Gerçek API bağlandığında kişisel öneriler burada sunulacak."/><Resource title="Veli görünümü" detail="Veli hesabı ve güvenli veri paylaşımı sunucu aşamasında etkinleştirilecek."/></section>}
        <p className="mt-6 text-center text-xs text-slate-400">KOCIO · Demo ön sürüm · Veriler bu oturumda tutulur; gerçek öğrenci verisi girmeyin.</p>
      </div>
    </main>
  );
}
function Stat({icon,label,value}:{icon:React.ReactNode;label:string;value:string}) { return <div className="rounded-2xl border border-slate-200/80 bg-white p-4 shadow-sm shadow-slate-900/[0.03]"><div className="mb-3 text-[#1677FF]">{icon}</div><div className="text-xl font-black text-[#102B54]">{value}</div><div className="mt-1 text-xs text-slate-500">{label}</div></div>; }
function Resource({title,detail}:{title:string;detail:string}) { return <div className="rounded-2xl border border-slate-200/80 bg-white p-5 shadow-sm"><div className="mb-2 font-bold text-[#102B54]">{title}</div><p className="text-sm leading-6 text-slate-500">{detail}</p></div>; }
function ProgressCard({label,value,detail}:{label:string;value:string;detail:string}) { return <div className="rounded-2xl border border-slate-200/80 bg-white p-4 shadow-sm"><div className="text-xs font-semibold text-slate-500">{label}</div><div className="mt-2 text-2xl font-black text-[#102B54]">{value}</div><div className="mt-1 text-xs text-slate-500">{detail}</div></div>; }
