import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const navy = Color(0xFF102B54);
const blue = Color(0xFF1677FF);
const pale = Color(0xFFF5F8FD);

void main() => runApp(const KocioApp());

class KocioApp extends StatelessWidget {
  const KocioApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'KOCIO',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: pale,
      colorScheme: ColorScheme.fromSeed(seedColor: blue, primary: blue),
      fontFamily: 'Roboto',
      appBarTheme: const AppBarTheme(backgroundColor: Colors.white, foregroundColor: navy, elevation: 0, centerTitle: false),
      cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0xFFE5EAF1)))),
    ),
    home: const StudentHome(),
  );
}

class StudyTask {
  StudyTask(this.title, this.subject, this.minutes, {this.done = false});
  String title, subject;
  int minutes;
  bool done;
  Map<String, dynamic> toJson() => {'title': title, 'subject': subject, 'minutes': minutes, 'done': done};
  factory StudyTask.fromJson(Map<String, dynamic> j) => StudyTask(j['title'], j['subject'], j['minutes'], done: j['done'] ?? false);
}

class ExamRecord {
  ExamRecord(this.name, this.date, this.correct, this.wrong, this.empty);
  String name, date;
  int correct, wrong, empty;
  double get net => correct - wrong / 4;
  Map<String, dynamic> toJson() => {'name': name, 'date': date, 'correct': correct, 'wrong': wrong, 'empty': empty};
  factory ExamRecord.fromJson(Map<String, dynamic> j) => ExamRecord(j['name'], j['date'], j['correct'], j['wrong'], j['empty']);
}

class StudentHome extends StatefulWidget {
  const StudentHome({super.key});
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> {
  int tab = 0;
  String student = 'Demo Öğrenci';
  List<StudyTask> tasks = [
    StudyTask('Paragrafta anlam', 'Türkçe', 40, done: true),
    StudyTask('Problemler', 'Matematik', 60),
    StudyTask('Osmanlı kültür ve medeniyet', 'Tarih', 35),
    StudyTask('Türkiye’nin iklimi', 'Coğrafya', 30),
  ];
  List<String> notes = ['Bugün hedefim 3 saat verimli çalışmak.'];
  List<ExamRecord> exams = [];
  final noteController = TextEditingController();
  final examController = TextEditingController(text: 'Haftalık Genel Deneme');
  final correctController = TextEditingController();
  final wrongController = TextEditingController();
  final emptyController = TextEditingController();
  bool loaded = false;

  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      student = p.getString('student') ?? student;
      final t = p.getString('tasks');
      if (t != null) tasks = (jsonDecode(t) as List).map((e) => StudyTask.fromJson(e)).toList();
      final n = p.getString('notes');
      if (n != null) notes = List<String>.from(jsonDecode(n));
      final e = p.getString('exams');
      if (e != null) exams = (jsonDecode(e) as List).map((x) => ExamRecord.fromJson(x)).toList();
      loaded = true;
    });
  }
  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('student', student);
    await p.setString('tasks', jsonEncode(tasks.map((e) => e.toJson()).toList()));
    await p.setString('notes', jsonEncode(notes));
    await p.setString('exams', jsonEncode(exams.map((e) => e.toJson()).toList()));
  }
  int get completed => tasks.where((e) => e.done).length;
  int get minutes => tasks.where((e) => e.done).fold(0, (s, e) => s + e.minutes);
  double get progress => tasks.isEmpty ? 0 : completed / tasks.length;

  @override
  void dispose() {
    noteController.dispose(); examController.dispose(); correctController.dispose(); wrongController.dispose(); emptyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_dashboard(), _plan(), _analysis(), _notes()];
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(14)), child: const Center(child: Text('K', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)))),
          const SizedBox(width: 12),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('KOCIO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1, color: navy)), Text('Öğrenci çalışma merkezi', style: TextStyle(fontSize: 11, color: Colors.blueGrey))]),
        ]),
      ),
      body: SafeArea(child: loaded ? IndexedStack(index: tab, children: pages) : const Center(child: CircularProgressIndicator())),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Ana sayfa'),
          NavigationDestination(icon: Icon(Icons.checklist_rtl), label: 'Planım'),
          NavigationDestination(icon: Icon(Icons.analytics_outlined), label: 'Denemeler'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Koç notları'),
        ],
      ),
    );
  }

  Widget _dashboard() => ListView(padding: const EdgeInsets.all(16), children: [
    Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy, Color(0xFF1677FF)], begin: Alignment.topLeft, end: Alignment.bottomRight), borderRadius: BorderRadius.circular(28), boxShadow: [BoxShadow(color: blue.withValues(alpha: .18), blurRadius: 24, offset: const Offset(0, 10))]), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('Merhaba,', style: TextStyle(color: Colors.white70)),
      Text(student, style: const TextStyle(color: Colors.white, fontSize: 27, fontWeight: FontWeight.w900)),
      const SizedBox(height: 8),
      const Text('Bugünkü küçük adımların, büyük hedeflerine ulaşmanı sağlayacak.', style: TextStyle(color: Colors.white70)),
      const SizedBox(height: 24),
      Row(children: [const Icon(Icons.track_changes, color: Colors.white, size: 34), const SizedBox(width: 14), Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${(progress * 100).round()}%', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900)), const Text('Günlük plan tamamlandı', style: TextStyle(color: Colors.white70))])]),
      const SizedBox(height: 14),
      ClipRRect(borderRadius: BorderRadius.circular(20), child: LinearProgressIndicator(value: progress, minHeight: 9, backgroundColor: Colors.white24, color: const Color(0xFF63BDFF))),
    ])),
    const SizedBox(height: 14),
    GridView.count(crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 1.45, children: [
      _stat(Icons.check_circle_outline, '$completed/${tasks.length}', 'Tamamlanan görev'),
      _stat(Icons.trending_up, '$minutes dk', 'Çalışma süresi'),
      _stat(Icons.calendar_month, '24 saat', 'Haftalık hedef'),
      _stat(Icons.school_outlined, 'KPSS', 'Hedef sınav'),
    ]),
    const SizedBox(height: 16),
    _sectionTitle('Bugünün çalışma planı', onTap: () => setState(() => tab = 1)),
    ...tasks.take(3).map((t) => _taskTile(t)),
    const SizedBox(height: 12),
    _sectionTitle('Son deneme', onTap: () => setState(() => tab = 2)),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: exams.isEmpty ? const Text('Henüz deneme kaydı yok. İlk denemeni ekleyebilirsin.') : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(exams.first.name, style: const TextStyle(fontWeight: FontWeight.bold)), Text('${exams.first.net.toStringAsFixed(2)} net', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 20))]))),
  ]);

  Widget _stat(IconData icon, String value, String label) => Card(clipBehavior: Clip.antiAlias, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, color: blue, size: 23), const SizedBox(height: 6), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, maxLines: 1, style: const TextStyle(color: navy, fontSize: 22, fontWeight: FontWeight.w900))), const SizedBox(height: 2), Flexible(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.blueGrey, fontSize: 11, height: 1.1)))])));
  Widget _sectionTitle(String title, {VoidCallback? onTap}) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 18)), if (onTap != null) TextButton(onPressed: onTap, child: const Text('Tümünü gör'))]));
  Widget _taskTile(StudyTask task) => Card(child: CheckboxListTile(value: task.done, activeColor: blue, onChanged: (v) { setState(() => task.done = v ?? false); _save(); }, title: Text(task.title, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${task.subject} · ${task.minutes} dakika'), controlAffinity: ListTileControlAffinity.leading, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2)));

  Widget _plan() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Çalışma planım'),
    const Text('Görevleri tamamladıkça işaretle. İlerlemen otomatik kaydedilir.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    ...tasks.map((t) => _taskTile(t)),
    const SizedBox(height: 10),
    OutlinedButton.icon(onPressed: () { setState(() => tasks.add(StudyTask('Yeni çalışma görevi', 'Genel', 30))); _save(); }, icon: const Icon(Icons.add), label: const Text('Görev ekle')),
  ]);

  Widget _analysis() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Deneme analizi'),
    const Text('Doğru, yanlış ve boş sayılarını gir. Net hesabı 4 yanlış = 1 doğru götürür kuralıyla yapılır.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    TextField(controller: examController, decoration: const InputDecoration(labelText: 'Deneme adı', border: OutlineInputBorder())),
    const SizedBox(height: 10),
    Row(children: [
      Expanded(child: TextField(controller: correctController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Doğru', border: OutlineInputBorder()))),
      const SizedBox(width: 8),
      Expanded(child: TextField(controller: wrongController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Yanlış', border: OutlineInputBorder()))),
      const SizedBox(width: 8),
      Expanded(child: TextField(controller: emptyController, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boş', border: OutlineInputBorder()))),
    ]),
    const SizedBox(height: 12),
    FilledButton.icon(onPressed: () {
      final c = int.tryParse(correctController.text) ?? 0, w = int.tryParse(wrongController.text) ?? 0, e = int.tryParse(emptyController.text) ?? 0;
      if (c+w+e == 0) return;
      setState(() { exams.insert(0, ExamRecord(examController.text.trim().isEmpty ? 'Deneme sınavı' : examController.text.trim(), DateTime.now().toLocal().toString().substring(0, 10), c, w, e)); });
      correctController.clear(); wrongController.clear(); emptyController.clear(); _save();
    }, icon: const Icon(Icons.save_outlined), label: const Text('Denemeyi kaydet')),
    const SizedBox(height: 16),
    _sectionTitle('Deneme geçmişim'),
    if (exams.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Henüz deneme kaydı yok.'))),
    ...exams.map((e) => Card(child: ListTile(title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('${e.date} · D ${e.correct} / Y ${e.wrong} / B ${e.empty}'), trailing: Text(e.net.toStringAsFixed(2), style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 18))))),
  ]);

  Widget _notes() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Koç notlarım'),
    TextField(controller: noteController, minLines: 2, maxLines: 4, decoration: const InputDecoration(hintText: 'Yeni notunu yaz...', border: OutlineInputBorder())),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: () { if (noteController.text.trim().isEmpty) return; setState(() { notes.insert(0, noteController.text.trim()); noteController.clear(); }); _save(); }, icon: const Icon(Icons.add), label: const Text('Not ekle')),
    const SizedBox(height: 12),
    ...notes.map((n) => Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(n)))),
  ]);
}
