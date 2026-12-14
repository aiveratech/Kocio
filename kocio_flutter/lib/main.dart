import 'dart:async';
import 'dart:convert';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

const navy = Color(0xFF102B54);
const blue = Color(0xFF1677FF);
const pale = Color(0xFFF5F8FD);

const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://csqhvfgpashptzztdstv.supabase.co',
);
const supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_7vvnr7zE30eAXwC3yb-Y_g_pMD69aGG',
);
bool get supabaseConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

bool hasActivePlatformAdminAccess(Map<String, dynamic>? admin) =>
    admin != null &&
    admin['status'] == 'active' &&
    const ['owner', 'super_admin', 'support'].contains(admin['admin_role']?.toString());

final _notificationPlugin = FlutterLocalNotificationsPlugin();

Future<void> _initializeNotifications() async {
  try {
    tzdata.initializeTimeZones();
    try {
      tz.setLocalLocation(tz.getLocation('Europe/Istanbul'));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initializationSettings = InitializationSettings(android: androidSettings);
    await _notificationPlugin.initialize(initializationSettings);
    await _notificationPlugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  } catch (_) {
    // Tests and unsupported platforms may not expose notification channels.
  }
}

Future<void> _scheduleDailyReminder(int hour, int minute) async {
  try {
    await _notificationPlugin.cancel(1001);
    var scheduled = tz.TZDateTime(
      tz.local,
      tz.TZDateTime.now(tz.local).year,
      tz.TZDateTime.now(tz.local).month,
      tz.TZDateTime.now(tz.local).day,
      hour,
      minute,
    );
    if (scheduled.isBefore(tz.TZDateTime.now(tz.local))) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    await _notificationPlugin.zonedSchedule(
      1001,
      'KOCIO çalışma zamanı',
      'Bugünkü konu ve deneme hedeflerine bir adım daha yaklaş.',
      scheduled,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'kocio_daily',
          'Günlük çalışma hatırlatıcıları',
          channelDescription: 'KOCIO çalışma ve tekrar hatırlatıcıları',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  } catch (_) {
    // Scheduling is unavailable on unsupported platforms or test hosts.
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initializeNotifications();
  if (supabaseConfigured) {
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  }
  runApp(const KocioApp());
}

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
    home: const KocioEntryGate(),
  );
}

class StudyTask {
  StudyTask(this.title, this.subject, this.minutes, {this.done = false, String? id})
      : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();
  final String id;
  String title, subject;
  int minutes;
  bool done;
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'subject': subject, 'minutes': minutes, 'done': done};
  factory StudyTask.fromJson(Map<String, dynamic> j) => StudyTask(
    j['title'], j['subject'], j['minutes'], done: j['done'] ?? false, id: j['id']?.toString(),
  );
}

class TopicExamBreakdown {
  TopicExamBreakdown(this.topic, this.correct, this.wrong, this.empty);
  String topic;
  int correct, wrong, empty;
  double get net => correct - wrong / 4;
  Map<String, dynamic> toJson() => {'topic': topic, 'correct': correct, 'wrong': wrong, 'empty': empty};
  factory TopicExamBreakdown.fromJson(Map<String, dynamic> j) => TopicExamBreakdown(
    (j['topic'] ?? 'Konu').toString(),
    (j['correct'] as num?)?.toInt() ?? 0,
    (j['wrong'] as num?)?.toInt() ?? 0,
    (j['empty'] as num?)?.toInt() ?? 0,
  );
}

class SubjectExamResult {
  SubjectExamResult(this.subject, this.correct, this.wrong, this.empty, {this.topicResults = const []});
  String subject;
  int correct, wrong, empty;
  List<TopicExamBreakdown> topicResults;
  double get net => correct - wrong / 4;
  Map<String, dynamic> toJson() => {
    'subject': subject, 'correct': correct, 'wrong': wrong, 'empty': empty,
    'topicResults': topicResults.map((e) => e.toJson()).toList(),
  };
  factory SubjectExamResult.fromJson(Map<String, dynamic> j) => SubjectExamResult(
    j['subject'] ?? 'Ders', j['correct'] ?? 0, j['wrong'] ?? 0, j['empty'] ?? 0,
    topicResults: ((j['topicResults'] as List?) ?? [])
      .map((item) => TopicExamBreakdown.fromJson(Map<String, dynamic>.from(item as Map))).toList(),
  );
}

class ExamRecord {
  ExamRecord(this.name, this.date, this.correct, this.wrong, this.empty, {this.subjectResults = const []});
  String name, date;
  int correct, wrong, empty;
  List<SubjectExamResult> subjectResults;
  double get net => correct - wrong / 4;
  Map<String, dynamic> toJson() => {'name': name, 'date': date, 'correct': correct, 'wrong': wrong, 'empty': empty, 'subjectResults': subjectResults.map((e) => e.toJson()).toList()};
  factory ExamRecord.fromJson(Map<String, dynamic> j) => ExamRecord(j['name'], j['date'], j['correct'], j['wrong'], j['empty'], subjectResults: ((j['subjectResults'] as List?) ?? []).map((e) => SubjectExamResult.fromJson(Map<String, dynamic>.from(e))).toList());
}

class SubjectTrend {
  SubjectTrend(this.subject, this.latest, this.previous, this.examCount);
  final String subject;
  final double latest, previous;
  final int examCount;
  double get change => latest - previous;
  String get direction => change > 0.005 ? 'Yükseliş' : change < -0.005 ? 'Düşüş' : 'Yatay';
  double get percent => change * 100;
}

class TopicProgress {
  TopicProgress(this.subject, this.topic, this.percent, {this.completed = false, this.topicId, this.questionsSolved = 0, this.correctCount = 0, this.wrongCount = 0, this.emptyCount = 0, this.lastStudiedAt});
  String subject, topic;
  int percent, questionsSolved, correctCount, wrongCount, emptyCount;
  bool completed;
  String? topicId, lastStudiedAt;
  Map<String, dynamic> toJson() => {'subject': subject, 'topic': topic, 'percent': percent, 'completed': completed, 'topicId': topicId, 'questionsSolved': questionsSolved, 'correctCount': correctCount, 'wrongCount': wrongCount, 'emptyCount': emptyCount, 'lastStudiedAt': lastStudiedAt};
  factory TopicProgress.fromJson(Map<String, dynamic> j) => TopicProgress(
    (j['subject'] ?? 'Genel').toString(), (j['topic'] ?? 'Konu').toString(),
    (j['percent'] as num?)?.toInt() ?? 0, completed: j['completed'] == true,
    topicId: j['topicId']?.toString(),
    questionsSolved: (j['questionsSolved'] as num?)?.toInt() ?? 0,
    correctCount: (j['correctCount'] as num?)?.toInt() ?? 0,
    wrongCount: (j['wrongCount'] as num?)?.toInt() ?? 0,
    emptyCount: (j['emptyCount'] as num?)?.toInt() ?? 0,
    lastStudiedAt: j['lastStudiedAt']?.toString(),
  );
}

class FocusSession {
  FocusSession(this.date, this.minutes, {String? id})
      : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();
  final String id;
  String date;
  int minutes;
  Map<String, dynamic> toJson() => {'id': id, 'date': date, 'minutes': minutes};
  factory FocusSession.fromJson(Map<String, dynamic> j) => FocusSession(
    j['date'], j['minutes'], id: j['id']?.toString(),
  );
}

class StudentNote {
  StudentNote(this.content, {String? id})
      : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();
  final String id;
  String content;
  Map<String, dynamic> toJson() => {'id': id, 'content': content};
  factory StudentNote.fromJson(Map<String, dynamic> j) => StudentNote(
    j['content']?.toString() ?? '', id: j['id']?.toString(),
  );
}

class WeekPlanEntry {
  WeekPlanEntry(this.day, this.subject, this.task, this.minutes, {this.done = false, String? id})
      : id = id ?? DateTime.now().microsecondsSinceEpoch.toString();
  final String id;
  String day, subject, task;
  int minutes;
  bool done;
  Map<String, dynamic> toJson() => {'id': id, 'day': day, 'subject': subject, 'task': task, 'minutes': minutes, 'done': done};
  factory WeekPlanEntry.fromJson(Map<String, dynamic> j) => WeekPlanEntry(
    j['day'], j['subject'], j['task'], j['minutes'],
    done: j['done'] ?? false, id: j['id']?.toString(),
  );
}

class CoachFeedback {
  CoachFeedback(this.coach, this.feedback, this.nextAction, this.date, [this.actionDone = false]);
  String coach, feedback, nextAction, date;
  bool actionDone;
  Map<String, dynamic> toJson() => {
    'coach': coach, 'feedback': feedback, 'nextAction': nextAction,
    'date': date, 'actionDone': actionDone,
  };
  factory CoachFeedback.fromJson(Map<String, dynamic> json) => CoachFeedback(
    json['coach'] ?? 'Koç', json['feedback'] ?? '', json['nextAction'] ?? '',
    json['date'] ?? '', json['actionDone'] ?? false,
  );
}

class CoachAssignment {
  CoachAssignment(
    this.title, this.subject, this.minutes, this.dueDate, this.assignedBy, {
    this.done = false,
    String? id,
    String? assignedAt,
    this.completedAt,
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        assignedAt = assignedAt ?? DateTime.now().toIso8601String();

  final String id;
  String title, subject, dueDate, assignedBy, assignedAt;
  int minutes;
  bool done;
  String? completedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subject': subject,
    'minutes': minutes,
    'dueDate': dueDate,
    'assignedBy': assignedBy,
    'assignedAt': assignedAt,
    'done': done,
    'completedAt': completedAt,
  };

  factory CoachAssignment.fromJson(Map<String, dynamic> json) {
    final isDone = json['done'] == true;
    return CoachAssignment(
      json['title'] ?? '',
      json['subject'] ?? 'Genel',
      json['minutes'] ?? 30,
      json['dueDate'] ?? '',
      json['assignedBy'] ?? 'Koç',
      done: isDone,
      id: json['id']?.toString(),
      assignedAt: json['assignedAt']?.toString(),
      completedAt: json['completedAt']?.toString(),
    );
  }
}

class KocioEntryGate extends StatefulWidget {
  const KocioEntryGate({super.key});
  @override
  State<KocioEntryGate> createState() => _KocioEntryGateState();
}
class _KocioEntryGateState extends State<KocioEntryGate> {
  StreamSubscription<AuthState>? subscription;
  bool resolving = true;
  bool recoveryMode = false;
  bool hasPlatformAdminAccess = false;
  String? activeRole;
  List<Map<String, String>> availableWorkspaces = [];
  String? selectedInstitutionId;
  Future<void> _resolveSession() async {
    final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
    if (user == null) {
      if (mounted) setState(() { activeRole = null; hasPlatformAdminAccess = false; resolving = false; });
      return;
    }
    try {
      // Platform-level authority is checked independently from institution memberships.
      final platformAdmin = await Supabase.instance.client
          .from('platform_admins')
          .select('admin_role,status')
          .eq('user_id', user.id)
          .maybeSingle();
      final isOwner = hasActivePlatformAdminAccess(
        platformAdmin == null ? null : Map<String, dynamic>.from(platformAdmin),
      );
      // Platform owners must never be downgraded to a learner workspace by
      // failures in unrelated membership, guardian, or coach lookups.
      if (isOwner) {
        if (mounted) setState(() {
          hasPlatformAdminAccess = true;
          availableWorkspaces = [];
          activeRole = null;
          selectedInstitutionId = null;
          resolving = false;
        });
        return;
      }
      final rows = await Supabase.instance.client.from('memberships')
          .select('role,institution_id')
          .eq('user_id', user.id).eq('status', 'active');
      final memberships = List<Map<String, dynamic>>.from(rows)
          .where((row) => const ['institution_admin', 'coach', 'parent', 'student']
              .contains(row['role']?.toString()))
          .toList();
      final institutionIds = memberships
          .map((row) => row['institution_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty).toSet().toList();
      final institutionRows = institutionIds.isEmpty
          ? <dynamic>[]
          : await Supabase.instance.client.from('institutions')
              .select('id,name').inFilter('id', institutionIds);
      final institutionNames = {
        for (final item in institutionRows)
          item['id'].toString(): item['name']?.toString() ?? 'Kurum'
      };
      const priority = ['institution_admin', 'coach', 'parent', 'student'];
      memberships.sort((a, b) => priority.indexOf(a['role'].toString())
          .compareTo(priority.indexOf(b['role'].toString())));
      final workspaces = memberships.map((row) => <String, String>{
        'role': row['role'].toString(),
        'institutionId': row['institution_id'].toString(),
        'institutionName': institutionNames[row['institution_id'].toString()] ?? 'Kurum',
      }).toList();
      // Independent parent access is granted only by a student's explicit consent.
      final guardianRows = await Supabase.instance.client
          .from('guardian_student_consents')
          .select('id')
          .eq('parent_user_id', user.id)
          .eq('status', 'active')
          .limit(1);
      if ((guardianRows as List).isNotEmpty &&
          !workspaces.any((workspace) => workspace['role'] == 'parent')) {
        workspaces.add({
          'role': 'parent',
          'institutionId': '',
          'institutionName': 'Bireysel Veli Hesabı',
        });
      }
      // Independent coach workspace is available only while at least one
      // student has actively consented to connect.
      final coachRows = await Supabase.instance.client
          .from('independent_coach_consents').select('id')
          .eq('coach_user_id', user.id).eq('status', 'active').limit(1);
      if ((coachRows as List).isNotEmpty &&
          !workspaces.any((workspace) => workspace['role'] == 'coach' && workspace['institutionId'] == '')) {
        workspaces.add({
          'role': 'coach',
          'institutionId': '',
          'institutionName': 'Bireysel Koç Hesabı',
        });
      }
      // A profile without an institution membership is a valid independent
      // learner account. Membership roles still take precedence for institution
      // workspaces; platform admins are routed separately below.
      final profile = await Supabase.instance.client.from('profiles')
          .select('id').eq('id', user.id).maybeSingle();
      // A profile row is shared by every account type; it does not mean
      // the user also owns an independent student/coach workspace.
      // Only offer the standalone learner workspace when there is no active
      // institution membership and no explicit parent/coach consent workspace.
      if (profile != null && memberships.isEmpty && workspaces.isEmpty) {
        workspaces.add({
          'role': 'student',
          'institutionId': '',
          'institutionName': 'Bireysel Öğrenci Hesabı',
        });
      }
      String? resolvedRole = workspaces.isNotEmpty ? workspaces.first['role'] : null;
      if (resolvedRole == null) {
        resolvedRole = profile != null ? 'student' : 'unassigned';
      }
      if (mounted) setState(() {
        hasPlatformAdminAccess = isOwner;
        availableWorkspaces = workspaces;
        activeRole = workspaces.length > 1 ? null : resolvedRole;
        selectedInstitutionId = workspaces.length == 1 ? workspaces.first['institutionId'] : null;
        resolving = false;
      });
    } catch (_) {
      // Keep a valid authenticated session alive if an optional workspace lookup
      // fails (for example, a policy/query issue in a secondary table). A profile
      // is sufficient for the independent student workspace; never send a
      // signed-in user back to the login form just because role discovery failed.
      final signedInUser = supabaseConfigured
          ? Supabase.instance.client.auth.currentUser
          : null;
      if (signedInUser != null) {
        // Retry the authoritative institution membership lookup before using
        // the independent-student fallback. A secondary lookup (guardian/coach)
        // must never downgrade an institution administrator to a student.
        List<Map<String, String>> recoveredWorkspaces = [];
        try {
          final retryRows = await Supabase.instance.client.from('memberships')
              .select('role,institution_id')
              .eq('user_id', signedInUser.id).eq('status', 'active');
          const retryPriority = ['institution_admin', 'coach', 'parent', 'student'];
          final retryMemberships = List<Map<String, dynamic>>.from(retryRows)
              .where((row) => retryPriority.contains(row['role']?.toString()))
              .toList()
            ..sort((a, b) => retryPriority.indexOf(a['role'].toString())
                .compareTo(retryPriority.indexOf(b['role'].toString())));
          recoveredWorkspaces = retryMemberships.map((row) => <String, String>{
            'role': row['role'].toString(),
            'institutionId': row['institution_id']?.toString() ?? '',
            'institutionName': 'Kurum',
          }).toList();
        } catch (_) {
          // Continue to the restricted profile fallback only if membership
          // discovery itself is unavailable.
        }
        var hasProfile = false;
        try {
          final fallbackProfile = await Supabase.instance.client
              .from('profiles').select('id')
              .eq('id', signedInUser.id).maybeSingle();
          hasProfile = fallbackProfile != null;
        } catch (_) {
          // Fall through to a restricted, authenticated account state below.
        }
        if (recoveredWorkspaces.isEmpty && hasProfile) {
          recoveredWorkspaces.add({
            'role': 'student',
            'institutionId': '',
            'institutionName': 'Bireysel Öğrenci Hesabı',
          });
        }
        if (mounted) setState(() {
          hasPlatformAdminAccess = false;
          availableWorkspaces = recoveredWorkspaces;
          activeRole = recoveredWorkspaces.length == 1
              ? recoveredWorkspaces.first['role']
              : recoveredWorkspaces.isEmpty ? 'unassigned' : null;
          selectedInstitutionId = recoveredWorkspaces.length == 1
              ? recoveredWorkspaces.first['institutionId']
              : null;
          resolving = false;
        });
      } else if (mounted) {
        setState(() {
          activeRole = null;
          hasPlatformAdminAccess = false;
          resolving = false;
        });
      }
    }
  }
  void _handleAuthState(AuthState state) {
    if (state.event == AuthChangeEvent.passwordRecovery) {
      if (mounted) setState(() { recoveryMode = true; resolving = false; });
    } else {
      _resolveSession();
    }
  }
  @override
  void initState() {
    super.initState();
    _resolveSession();
    if (supabaseConfigured) subscription = Supabase.instance.client.auth.onAuthStateChange.listen(_handleAuthState);
  }
  @override
  void dispose() { subscription?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (resolving) return const Scaffold(backgroundColor: navy, body: Center(child: CircularProgressIndicator(color: Colors.white)));
    if (recoveryMode) return KocioPasswordRecoveryScreen(onComplete: () {
      if (mounted) setState(() => recoveryMode = false);
      _resolveSession();
    });
    final role = activeRole;
    if (hasPlatformAdminAccess) return const KocioPlatformAdminHome();
    if (role == null && availableWorkspaces.length > 1) {
      return KocioWorkspaceRoleChooser(
        workspaces: availableWorkspaces,
        onSelected: (selected) => setState(() {
          activeRole = selected['role'];
          selectedInstitutionId = selected['institutionId'];
        }),
      );
    }
    if (role == null) return KocioLoginScreen(onAuthenticated: _resolveSession);
    if (role == 'unassigned') return const KocioUnassignedScreen();
    return StudentHome(
      initialRole: role,
      initialInstitutionId: selectedInstitutionId,
    );
  }
}

class KocioWorkspaceRoleChooser extends StatelessWidget {
  const KocioWorkspaceRoleChooser({
    super.key,
    required this.workspaces,
    required this.onSelected,
  });

  final List<Map<String, String>> workspaces;
  final ValueChanged<Map<String, String>> onSelected;

  String _label(String role) => switch (role) {
    'student' => 'Öğrenci hesabı',
    'coach' => 'Koç çalışma alanı',
    'parent' => 'Veli hesabı',
    'institution_admin' => 'Kurum yönetimi',
    _ => 'Çalışma alanı',
  };

  IconData _icon(String role) => switch (role) {
    'student' => Icons.school_outlined,
    'coach' => Icons.workspace_premium_outlined,
    'parent' => Icons.family_restroom_outlined,
    'institution_admin' => Icons.apartment_outlined,
    _ => Icons.dashboard_outlined,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7FB),
    appBar: AppBar(
      backgroundColor: navy,
      foregroundColor: Colors.white,
      title: const Text('Çalışma alanını seç'),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 20),
        const Text(
          'Hangi hesapla devam etmek istiyorsun?',
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: navy),
        ),
        const SizedBox(height: 8),
        const Text('Hesabına tanımlı yetkili çalışma alanlarından birini seç.'),
        const SizedBox(height: 20),
        ...workspaces.map((workspace) {
          final role = workspace['role'] ?? '';
          final institutionName = workspace['institutionName'] ?? 'Kurum';
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              leading: CircleAvatar(
                backgroundColor: blue.withValues(alpha: .10),
                child: Icon(_icon(role), color: blue),
              ),
              title: Text(_label(role), style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text(institutionName),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onSelected(workspace),
            ),
          );
        }),
      ],
    ),
  );
}

class KocioPlatformAdminHome extends StatefulWidget {
  const KocioPlatformAdminHome({super.key});
  @override
  State<KocioPlatformAdminHome> createState() => _KocioPlatformAdminHomeState();
}

class _KocioPlatformAdminHomeState extends State<KocioPlatformAdminHome> {
  late Future<Map<String, dynamic>> overview;

  @override
  void initState() {
    super.initState();
    overview = _loadOverview();
  }

  Future<Map<String, dynamic>> _loadOverview() async {
    final result = await Supabase.instance.client.rpc('get_platform_admin_overview');
    if (result is Map) return Map<String, dynamic>.from(result);
    throw const FormatException('Platform overview response is invalid.');
  }

  void _refresh() {
    setState(() => overview = _loadOverview());
  }

  Future<void> _signOut(BuildContext context) async {
    await Supabase.instance.client.auth.signOut();
  }

  Widget _metric(String label, String key, IconData icon, Map<String, dynamic> data) {
    final value = data[key] ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Row(children: [
          CircleAvatar(
            backgroundColor: blue.withValues(alpha: .10),
            child: Icon(icon, color: blue, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
              const SizedBox(height: 3),
              Text('$value', style: const TextStyle(color: navy, fontSize: 22, fontWeight: FontWeight.w900)),
            ],
          )),
        ]),
      ),
    );
  }

  Widget _adminTile(IconData icon, String title, String subtitle, {VoidCallback? onTap}) => Card(
    child: ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: blue.withValues(alpha: .10),
        child: Icon(icon, color: blue),
      ),
      title: Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7FB),
    appBar: AppBar(
      backgroundColor: navy,
      foregroundColor: Colors.white,
      title: const Text('KOCIO Sistem Yönetimi'),
      actions: [
        IconButton(
          tooltip: 'Verileri yenile',
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: 'Güvenli çıkış',
          onPressed: () => _signOut(context),
          icon: const Icon(Icons.logout),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: navy,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              const CircleAvatar(
                radius: 27,
                backgroundColor: Colors.white,
                child: Icon(Icons.admin_panel_settings, color: navy, size: 30),
              ),
              const SizedBox(width: 14),
              const Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('KOCIO PLATFORM', style: TextStyle(color: Color(0xFFB9CBE5), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
                  SizedBox(height: 4),
                  Text('Platform Yöneticisi', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
                  SizedBox(height: 3),
                  Text('Yetkili platform erişimi', style: TextStyle(color: Color(0xFFD8E3F2))),
                ],
              )),
              const Icon(Icons.verified_user, color: Color(0xFF7DD3A7), size: 25),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        const Text('PLATFORM ÖZETİ', style: TextStyle(color: navy, fontWeight: FontWeight.w900, letterSpacing: .8)),
        const SizedBox(height: 8),
        FutureBuilder<Map<String, dynamic>>(
          future: overview,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Card(child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Platform verileri yüklenemedi.', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(snapshot.error.toString(), style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
                  Align(alignment: Alignment.centerRight, child: TextButton.icon(
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tekrar dene'),
                  )),
                ]),
              ));
            }
            final data = snapshot.data ?? const <String, dynamic>{};
            return Column(children: [
              Row(children: [
                Expanded(child: _metric('Toplam hesap', 'total_users', Icons.people_alt_outlined, data)),
                Expanded(child: _metric('Aktif kurum', 'active_institutions', Icons.apartment, data)),
              ]),
              Row(children: [
                Expanded(child: _metric('Öğrenci', 'active_students', Icons.school_outlined, data)),
                Expanded(child: _metric('Koç', 'active_coaches', Icons.workspace_premium_outlined, data)),
              ]),
              Row(children: [
                Expanded(child: _metric('Veli', 'active_parents', Icons.family_restroom, data)),
                Expanded(child: _metric('Koç ataması', 'active_coach_assignments', Icons.assignment_ind_outlined, data)),
              ]),
              Row(children: [
                Expanded(child: _metric('Kurum yöneticisi', 'institution_admins', Icons.admin_panel_settings_outlined, data)),
                Expanded(child: _metric('Denetim kaydı', 'audit_events', Icons.fact_check_outlined, data)),
              ]),
            ]);
          },
        ),
        const SizedBox(height: 12),
        const Text('YÖNETİM MERKEZİ', style: TextStyle(color: navy, fontWeight: FontWeight.w900, letterSpacing: .8)),
        const SizedBox(height: 8),
        _adminTile(Icons.apartment, 'Kurumlar', 'Kurum kayıtları, onay ve erişim yönetimi', onTap: () {
          Navigator.of(context).push(MaterialPageRoute(builder: (_) => const KocioPlatformInstitutionsScreen()));
        }),
        _adminTile(Icons.groups_2_outlined, 'Kullanıcılar', 'Öğrenci, koç, veli ve yönetici hesapları'),
        _adminTile(Icons.workspace_premium_outlined, 'Koçlar', 'Bağımsız koçlar ve kurum koçları'),
        _adminTile(Icons.payments_outlined, 'Abonelikler ve paketler', 'Paket yapısı ve ödeme yönetimi'),
        _adminTile(Icons.auto_awesome, 'KOCIO AI', 'Yapay zekâ servisleri ve kullanım denetimi'),
        _adminTile(Icons.menu_book_outlined, 'Sınav ve içerik yönetimi', 'Sınav katalogları ve eğitim içerikleri'),
        _adminTile(Icons.support_agent, 'Destek merkezi', 'Destek talepleri ve kullanıcı bildirimleri'),
        _adminTile(Icons.security, 'Güvenlik ve işlem kayıtları', 'Yönetici işlemleri ve denetim izi'),
      ],
    ),
  );
}


class KocioPlatformInstitutionsScreen extends StatefulWidget {
  const KocioPlatformInstitutionsScreen({super.key});

  @override
  State<KocioPlatformInstitutionsScreen> createState() => _KocioPlatformInstitutionsScreenState();
}

class _KocioPlatformInstitutionsScreenState extends State<KocioPlatformInstitutionsScreen> {
  late Future<List<Map<String, dynamic>>> institutions;
  final searchController = TextEditingController();
  String filter = 'all';

  @override
  void initState() {
    super.initState();
    institutions = _loadInstitutions();
    searchController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _loadInstitutions() async {
    final result = await Supabase.instance.client.rpc('get_platform_admin_institutions');
    if (result is List) {
      return result.map((row) => Map<String, dynamic>.from(row as Map)).toList();
    }
    throw const FormatException('Kurum listesi yanıtı geçersiz.');
  }


  Future<void> _createInstitution() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yeni kurum oluştur'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 160,
          decoration: const InputDecoration(labelText: 'Kurum adı', hintText: 'Örn. KOCIO Eğitim Kurumları'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Oluştur')),
        ],
      ),
    );
    final cleanName = name?.trim() ?? '';
    controller.dispose();
    if (cleanName.isEmpty) return;
    if (cleanName.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kurum adı en az 2 karakter olmalı.')));
      return;
    }
    try {
      await Supabase.instance.client.rpc('create_platform_admin_institution', params: {'p_name': cleanName});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kurum oluşturuldu.')));
      _refresh();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Kurum oluşturulamadı: $error')));
    }
  }


  Future<void> _createAdminInvite(Map<String, dynamic> item) async {
    if (item['status'] != 'active') {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Askıdaki kurum için yönetici daveti oluşturulamaz.')));
      return;
    }
    try {
      final code = await Supabase.instance.client.rpc(
        'create_platform_admin_institution_admin_invite',
        params: {'p_institution_id': item['id']},
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Kurum yöneticisi daveti hazır'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${item['name']} kurumuna yönetici daveti oluşturuldu.'),
            const SizedBox(height: 12),
            SelectableText(code.toString(), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: navy)),
            const SizedBox(height: 8),
            const Text('Bu kod 7 gün geçerlidir ve yalnızca bir kez kullanılabilir. Kodu güvenli şekilde davet edeceğin kişiyle paylaş.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code.toString()));
                Navigator.pop(dialogContext);
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodu kopyalandı.')));
              },
              icon: const Icon(Icons.copy),
              label: const Text('Kodu kopyala'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yönetici daveti oluşturulamadı: $error')));
    }
  }

  Future<void> _editInstitution(Map<String, dynamic> item) async {
    final controllers = <String, TextEditingController>{
      'name': TextEditingController(text: item['name']?.toString() ?? ''),
      'contact_person': TextEditingController(text: item['contact_person']?.toString() ?? ''),
      'contact_email': TextEditingController(text: item['contact_email']?.toString() ?? ''),
      'contact_phone': TextEditingController(text: item['contact_phone']?.toString() ?? ''),
      'city': TextEditingController(text: item['city']?.toString() ?? ''),
      'district': TextEditingController(text: item['district']?.toString() ?? ''),
      'address': TextEditingController(text: item['address']?.toString() ?? ''),
      'website': TextEditingController(text: item['website']?.toString() ?? ''),
    };
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Kurum bilgilerini düzenle'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: controllers['name'], maxLength: 160, decoration: const InputDecoration(labelText: 'Kurum adı')),
                TextField(controller: controllers['contact_person'], maxLength: 160, decoration: const InputDecoration(labelText: 'Yetkili kişi')),
                TextField(controller: controllers['contact_email'], maxLength: 254, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-posta')),
                TextField(controller: controllers['contact_phone'], maxLength: 40, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon')),
                Row(children: [
                  Expanded(child: TextField(controller: controllers['city'], maxLength: 100, decoration: const InputDecoration(labelText: 'İl'))),
                  const SizedBox(width: 10),
                  Expanded(child: TextField(controller: controllers['district'], maxLength: 100, decoration: const InputDecoration(labelText: 'İlçe'))),
                ]),
                TextField(controller: controllers['address'], maxLength: 500, maxLines: 2, decoration: const InputDecoration(labelText: 'Açık adres')),
                TextField(controller: controllers['website'], maxLength: 240, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Web sitesi', hintText: 'https://...')),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(
            onPressed: () async {
              final name = controllers['name']!.text.trim();
              if (name.length < 2) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kurum adı en az 2 karakter olmalı.')));
                return;
              }
              try {
                await Supabase.instance.client.rpc('update_platform_admin_institution', params: {
                  'p_institution_id': item['id'],
                  'p_name': name,
                  'p_contact_person': controllers['contact_person']!.text.trim(),
                  'p_contact_email': controllers['contact_email']!.text.trim(),
                  'p_contact_phone': controllers['contact_phone']!.text.trim(),
                  'p_city': controllers['city']!.text.trim(),
                  'p_district': controllers['district']!.text.trim(),
                  'p_address': controllers['address']!.text.trim(),
                  'p_website': controllers['website']!.text.trim(),
                });
                if (dialogContext.mounted) Navigator.pop(dialogContext, true);
              } catch (error) {
                if (dialogContext.mounted) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('Kurum bilgileri kaydedilemedi: $error')));
                }
              }
            },
            child: const Text('Değişiklikleri kaydet'),
          ),
        ],
      ),
    );
    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kurum bilgileri güncellendi.')));
      _refresh();
    }
  }

  Future<void> _changeInstitutionStatus(Map<String, dynamic> item) async {
    final currentlyActive = item['status'] == 'active';
    final nextStatus = currentlyActive ? 'suspended' : 'active';
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(currentlyActive ? 'Kurum askıya alınsın mı?' : 'Kurum yeniden etkinleştirilsin mi?'),
        content: Text(currentlyActive
          ? '${item['name']} kurumunun erişim durumu askıya alınacak. Bu işlem kurum üyeliklerini silmez.'
          : '${item['name']} kurumunun durumu yeniden aktif yapılacak.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(currentlyActive ? 'Askıya al' : 'Etkinleştir')),
        ],
      ),
    );
    if (approved != true) return;
    try {
      await Supabase.instance.client.rpc('set_platform_admin_institution_status', params: {
        'p_institution_id': item['id'],
        'p_status': nextStatus,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(currentlyActive ? 'Kurum askıya alındı.' : 'Kurum yeniden etkinleştirildi.')));
      _refresh();
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İşlem tamamlanamadı: $error')));
    }
  }

  void _refresh() => setState(() => institutions = _loadInstitutions());

  String _dateLabel(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '');
    if (date == null) return 'Tarih yok';
    return '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
  }

  Widget _count(String label, dynamic value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${value ?? 0}', style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 17)),
      Text(label, style: const TextStyle(color: Colors.blueGrey, fontSize: 10)),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F7FB),
    appBar: AppBar(
      backgroundColor: navy,
      foregroundColor: Colors.white,
      title: const Text('Kurum Yönetimi'),
      actions: [
        IconButton(tooltip: 'Listeyi yenile', onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _createInstitution,
      backgroundColor: blue,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.add_business),
      label: const Text('Kurum oluştur'),
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: institutions,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.error_outline, color: Colors.redAccent, size: 42),
              const SizedBox(height: 10),
              const Text('Kurumlar yüklenemedi.', style: TextStyle(color: navy, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(snapshot.error.toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
              const SizedBox(height: 12),
              FilledButton.icon(onPressed: _refresh, icon: const Icon(Icons.refresh), label: const Text('Tekrar dene')),
            ]),
          ));
        }
        final all = snapshot.data ?? [];
        final query = searchController.text.trim().toLowerCase();
        final visible = all.where((item) {
          final status = item['status']?.toString() ?? '';
          final name = item['name']?.toString().toLowerCase() ?? '';
          final matchesStatus = filter == 'all' || status == filter;
          return matchesStatus && (query.isEmpty || name.contains(query));
        }).toList();
        final active = all.where((e) => e['status'] == 'active').length;
        final suspended = all.where((e) => e['status'] == 'suspended').length;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(children: [
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('TOPLAM KURUM', style: TextStyle(color: Colors.blueGrey, fontSize: 10, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text('${all.length}', style: const TextStyle(color: navy, fontSize: 25, fontWeight: FontWeight.w900)),
              ])))),
              const SizedBox(width: 8),
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('AKTİF', style: TextStyle(color: Colors.blueGrey, fontSize: 10, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text('$active', style: const TextStyle(color: Colors.green, fontSize: 25, fontWeight: FontWeight.w900)),
              ])))),
              const SizedBox(width: 8),
              Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ASKIDA', style: TextStyle(color: Colors.blueGrey, fontSize: 10, fontWeight: FontWeight.w800)),
                const SizedBox(height: 5),
                Text('$suspended', style: const TextStyle(color: Colors.deepOrange, fontSize: 25, fontWeight: FontWeight.w900)),
              ])))),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: searchController,
              decoration: InputDecoration(
                hintText: 'Kurum adına göre ara',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: searchController.text.isEmpty ? null : IconButton(onPressed: searchController.clear, icon: const Icon(Icons.close)),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'all', label: Text('Tümü')),
                ButtonSegment(value: 'active', label: Text('Aktif')),
                ButtonSegment(value: 'suspended', label: Text('Askıda')),
              ],
              selected: {filter},
              onSelectionChanged: (value) => setState(() => filter = value.first),
            ),
            const SizedBox(height: 12),
            if (visible.isEmpty)
              Card(child: Padding(padding: const EdgeInsets.all(22), child: Column(children: [
                const Icon(Icons.apartment_outlined, color: Colors.blueGrey, size: 36),
                const SizedBox(height: 8),
                Text(all.isEmpty ? 'Henüz kayıtlı kurum yok.' : 'Bu filtreye uygun kurum bulunamadı.', style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                const Text('Yeni kurum kayıtları eklendiğinde bu listede görünecek.', textAlign: TextAlign.center, style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
              ])))
            else
              ...visible.map((item) {
                final isActive = item['status'] == 'active';
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const CircleAvatar(backgroundColor: Color(0xFFEAF2FF), child: Icon(Icons.apartment, color: blue)),
                        const SizedBox(width: 10),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(item['name']?.toString() ?? 'İsimsiz kurum', style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 16)),
                          Text(
                            [
                              if ((item['city'] ?? '').toString().isNotEmpty) (item['district'] ?? '').toString().isNotEmpty ? '${item['district']}, ${item['city']}' : item['city'].toString(),
                              if ((item['contact_phone'] ?? '').toString().isNotEmpty) item['contact_phone'].toString(),
                            ].join(' · ').isEmpty ? 'Kayıt: ${_dateLabel(item['created_at'])}' : [
                              if ((item['city'] ?? '').toString().isNotEmpty) (item['district'] ?? '').toString().isNotEmpty ? '${item['district']}, ${item['city']}' : item['city'].toString(),
                              if ((item['contact_phone'] ?? '').toString().isNotEmpty) item['contact_phone'].toString(),
                            ].join(' · '),
                            style: const TextStyle(color: Colors.blueGrey, fontSize: 11),
                          ),
                        ])),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: isActive ? const Color(0xFFE7F7EE) : const Color(0xFFFFF1E8),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(isActive ? 'AKTİF' : 'ASKIDA', style: TextStyle(color: isActive ? Colors.green.shade800 : Colors.deepOrange.shade800, fontSize: 10, fontWeight: FontWeight.w900)),
                        ),
                      ]),
                      const Divider(height: 22),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        _count('Üye', item['member_count']),
                        _count('Öğrenci', item['student_count']),
                        _count('Koç', item['coach_count']),
                        _count('Yönetici', item['admin_count']),
                        _count('Veli', item['parent_count']),
                      ]),
                      const SizedBox(height: 10),
                      Wrap(alignment: WrapAlignment.end, spacing: 6, children: [
                        TextButton.icon(
                          onPressed: () => _editInstitution(item),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Profili düzenle'),
                        ),
                        TextButton.icon(
                          onPressed: isActive ? () => _createAdminInvite(item) : null,
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('Yönetici daveti'),
                        ),
                        TextButton.icon(
                        onPressed: () => _changeInstitutionStatus(item),
                        icon: Icon(isActive ? Icons.pause_circle_outline : Icons.play_circle_outline),
                        label: Text(isActive ? 'Kurumu askıya al' : 'Yeniden etkinleştir'),
                        style: TextButton.styleFrom(foregroundColor: isActive ? Colors.deepOrange : Colors.green.shade700),
                      ),
                      ]),
                    ]),
                  ),
                );
              }),
          ],
        );
      },
    ),
  );
}

class KocioUnassignedScreen extends StatefulWidget {
  const KocioUnassignedScreen({super.key});
  @override
  State<KocioUnassignedScreen> createState() => _KocioUnassignedScreenState();
}
class _KocioUnassignedScreenState extends State<KocioUnassignedScreen> {
  final code = TextEditingController();
  bool busy = false;
  String? message;
  @override
  void dispose() { code.dispose(); super.dispose(); }
  Future<void> _join() async {
    if (code.text.trim().isEmpty) {
      setState(() => message = 'Kurum davet kodunu gir.');
      return;
    }
    setState(() { busy = true; message = null; });
    try {
      await Supabase.instance.client.rpc('redeem_institution_invite', params: {'p_code': code.text.trim()});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Kurum üyeliğin etkinleştirildi. Panelin açılıyor.')));
      await Supabase.instance.client.auth.refreshSession();
    } on PostgrestException catch (e) {
      if (mounted) setState(() => message = e.message);
    } catch (_) {
      if (mounted) setState(() => message = 'Davet kodu doğrulanamadı. Tekrar dene.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> _signOut() async { await Supabase.instance.client.auth.signOut(); }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: navy,
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Card(
        child: Padding(padding: const EdgeInsets.all(24), child: Column(
          mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Icon(Icons.verified_user_outlined, size: 48, color: blue),
            const SizedBox(height: 16),
            const Text('Hesabın henüz bir role bağlanmadı', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: navy)),
            const SizedBox(height: 10),
            const Text('Güvenliğin için hiçbir panel açılmadı. Kurumundan öğrenci, koç veya veli rolüne uygun davet kodunu alıp aşağıya gir.', textAlign: TextAlign.center),
            const SizedBox(height: 18),
            TextField(controller: code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Kurum davet kodu', border: OutlineInputBorder())),
            const SizedBox(height: 10),
            if (message != null) Text(message!, style: const TextStyle(color: Colors.red)),
            FilledButton.icon(onPressed: busy ? null : _join, icon: busy ? const SizedBox(width: 18,height: 18,child: CircularProgressIndicator(strokeWidth: 2,color: Colors.white)) : const Icon(Icons.group_add_outlined), label: const Text('Kuruma katıl')),
            TextButton.icon(onPressed: busy ? null : _signOut, icon: const Icon(Icons.logout), label: const Text('Oturumu kapat')),
          ],
        )),
      )),
    ))),
  );
}

class KocioPasswordRecoveryScreen extends StatefulWidget {
  const KocioPasswordRecoveryScreen({super.key, required this.onComplete});
  final VoidCallback onComplete;
  @override
  State<KocioPasswordRecoveryScreen> createState() => _KocioPasswordRecoveryScreenState();
}
class _KocioPasswordRecoveryScreenState extends State<KocioPasswordRecoveryScreen> {
  final password = TextEditingController();
  final confirm = TextEditingController();
  bool busy = false;
  String? error, info;
  @override
  void dispose() { password.dispose(); confirm.dispose(); super.dispose(); }
  Future<void> savePassword() async {
    if (password.text.length < 8) {
      setState(() => error = 'Yeni şifren en az 8 karakter olmalı.');
      return;
    }
    if (password.text != confirm.text) {
      setState(() => error = 'Şifreler birbiriyle eşleşmiyor.');
      return;
    }
    setState(() { busy = true; error = null; info = null; });
    try {
      await Supabase.instance.client.auth.updateUser(UserAttributes(password: password.text));
      if (!mounted) return;
      setState(() => info = 'Şifren başarıyla güncellendi. KOCIO hesabına yönlendiriliyorsun.');
      await Future<void>.delayed(const Duration(milliseconds: 700));
      widget.onComplete();
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Şifre güncellenemedi. Bağlantını kontrol edip tekrar dene.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: navy,
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: Card(
        child: Padding(padding: const EdgeInsets.all(24), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_reset_rounded, size: 48, color: blue),
            const SizedBox(height: 14),
            const Text('Yeni şifreni belirle', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: navy)),
            const SizedBox(height: 8),
            const Text('KOCIO hesabın için yeni bir şifre oluştur.', textAlign: TextAlign.center),
            const SizedBox(height: 20),
            TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'Yeni şifre', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            TextField(controller: confirm, obscureText: true, decoration: const InputDecoration(labelText: 'Yeni şifre tekrar', border: OutlineInputBorder())),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(error!, style: const TextStyle(color: Colors.red))),
            if (info != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(info!, style: const TextStyle(color: Colors.green))),
            const SizedBox(height: 18),
            FilledButton(onPressed: busy ? null : savePassword, child: busy ? const CircularProgressIndicator() : const Text('Şifremi Güncelle')),
          ],
        )),
      )),
    ))),
  );
}

class KocioLoginScreen extends StatefulWidget {
  const KocioLoginScreen({super.key, this.onAuthenticated});
  final Future<void> Function()? onAuthenticated;
  @override
  State<KocioLoginScreen> createState() => _KocioLoginScreenState();
}
class _KocioLoginScreenState extends State<KocioLoginScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  bool registering = false, busy = false, hidePassword = true;
  String? error, info;
  @override
  void dispose() { email.dispose(); password.dispose(); name.dispose(); super.dispose(); }

  Future<void> submit() async {
    if (!supabaseConfigured) { setState(() => error = 'Hesap bağlantısı kullanılamıyor.'); return; }
    if (!email.text.trim().contains('@') || password.text.length < 6 || (registering && name.text.trim().isEmpty)) {
      setState(() => error = 'E-posta, ad soyad ve en az 6 karakterli şifre bilgilerini kontrol et.'); return;
    }
    setState(() { busy = true; error = null; info = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (registering) {
        final result = await auth.signUp(email: email.text.trim(), password: password.text,
          data: {'display_name': name.text.trim()},
          emailRedirectTo: 'com.kocio.app://login-callback');
        if (result.session == null) {
          setState(() => info = 'Kayıt isteğin alındı. E-posta doğrulamasından sonra giriş yap. Kurum hesabı için kurum daveti gerekir.');
        }
      } else {
        final result = await auth.signInWithPassword(email: email.text.trim(), password: password.text);
        final user = result.user;
        if (user == null) throw const AuthException('Hesap bilgisi doğrulanamadı.');
        final rows = await Supabase.instance.client.from('memberships')
            .select('role').eq('user_id', user.id).eq('status', 'active');
        final roles = (rows as List).map((row) => row['role']?.toString() ?? '').toSet();
        final profile = await Supabase.instance.client.from('profiles')
            .select('id').eq('id', user.id).maybeSingle();
        final platformAdmin = await Supabase.instance.client.from('platform_admins')
            .select('admin_role,status').eq('user_id', user.id).maybeSingle();
        final hasPlatformAccess = hasActivePlatformAdminAccess(
          platformAdmin == null ? null : Map<String, dynamic>.from(platformAdmin),
        );
        if (roles.isEmpty && profile == null && !hasPlatformAccess) {
          await auth.signOut();
          if (mounted) setState(() => error = 'Bu hesap için aktif kurum üyeliği veya öğrenci profili bulunamadı. Kurum davetiyle hesabını etkinleştir.');
        } else {
          // Do not rely only on the asynchronous auth-state listener to leave
          // the login screen. Resolve and route the freshly authenticated user
          // immediately after sign-in succeeds.
          await widget.onAuthenticated?.call();
        }
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } on PostgrestException catch (e) {
      await Supabase.instance.client.auth.signOut();
      if (mounted) setState(() => error = 'Rol doğrulaması yapılamadı: ' + e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'İşlem tamamlanamadı. İnternet bağlantını kontrol et.');
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> google() async {
    setState(() { busy = true; error = null; info = null; });
    try {
      await Supabase.instance.client.auth.signInWithOAuth(OAuthProvider.google, redirectTo: 'com.kocio.app://login-callback');
    } on AuthException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'Google ile giriş başlatılamadı.');
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> resetPassword() async {
    if (!email.text.trim().contains('@')) { setState(() => error = 'Önce e-posta adresini gir.'); return; }
    setState(() { busy = true; error = null; info = null; });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(
        email.text.trim(),
        redirectTo: 'com.kocio.app://login-callback',
      );
      setState(() => info = 'Şifre yenileme bağlantısı gönderildiyse e-posta kutunu kontrol et.');
    } on AuthException catch (e) { setState(() => error = e.message); }
    catch (_) { setState(() => error = 'Şifre yenileme isteği gönderilemedi.'); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 380;
    return Scaffold(
      backgroundColor: navy,
      body: SafeArea(child: Center(child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24),
            boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 32, offset: Offset(0, 16))]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: double.infinity, padding: const EdgeInsets.fromLTRB(24, 30, 24, 28),
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF183B6D), Color(0xFF0B2143)])),
              child: Column(children: [
                Container(width: 58, height: 58, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(17)),
                  child: const Center(child: Text('K', style: TextStyle(color: navy, fontSize: 38, fontWeight: FontWeight.w900)))),
                const SizedBox(height: 12),
                const Text('KOCIO', style: TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2)),
                const SizedBox(height: 3),
                const Text('AI EĞİTİM KOÇU', style: TextStyle(color: Color(0xFFB9CBE5), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 2)),
                const SizedBox(height: 13),
                const Text('Geleceği Birlikte Planlayalım', style: TextStyle(color: Color(0xFFD8E3F2), fontSize: 13)),
              ])),
            Padding(padding: EdgeInsets.fromLTRB(compact ? 17 : 24, 24, compact ? 17 : 24, 25),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 8),
                if (registering) ...[
                  const _LoginFieldLabel('AD SOYAD'), const SizedBox(height: 7),
                  TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: _loginInputDecoration('Adını ve soyadını gir', Icons.person_outline)),
                  const SizedBox(height: 16),
                ],
                const _LoginFieldLabel('E-POSTA'), const SizedBox(height: 7),
                TextField(controller: email, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: _loginInputDecoration('E-posta adresin', Icons.mail_outline)),
                const SizedBox(height: 16),
                const _LoginFieldLabel('ŞİFRE'), const SizedBox(height: 7),
                TextField(controller: password, obscureText: hidePassword,
                  autofillHints: [registering ? AutofillHints.newPassword : AutofillHints.password],
                  decoration: _loginInputDecoration('Şifren', Icons.lock_outline).copyWith(
                    suffixIcon: IconButton(onPressed: () => setState(() => hidePassword = !hidePassword),
                      icon: Icon(hidePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined)))),
                if (!registering) Align(alignment: Alignment.centerRight,
                  child: TextButton(onPressed: busy ? null : resetPassword, child: const Text('Şifremi unuttum')))
                else const SizedBox(height: 12),
                if (info != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(info!, style: const TextStyle(color: Color(0xFF16804A), fontSize: 12))),
                if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: const TextStyle(color: Color(0xFFB42318), fontSize: 12))),
                SizedBox(height: 54, child: FilledButton(
                  onPressed: busy ? null : submit,
                  style: FilledButton.styleFrom(backgroundColor: navy, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                  child: busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(registering ? 'Hesap Oluştur' : 'Giriş Yap', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)), const SizedBox(width: 9), const Icon(Icons.arrow_forward_rounded, size: 19)]))),
                const SizedBox(height: 19),
                const Row(children: [Expanded(child: Divider()), Padding(padding: EdgeInsets.symmetric(horizontal: 12), child: Text('VEYA', style: TextStyle(color: Colors.blueGrey, fontSize: 11, fontWeight: FontWeight.w800))), Expanded(child: Divider())]),
                const SizedBox(height: 17),
                OutlinedButton.icon(onPressed: busy ? null : google,
                  icon: const Text('G', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Color(0xFF4285F4))),
                  label: const Text('Google ile Giriş Yap', style: TextStyle(color: navy, fontWeight: FontWeight.w800)),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), side: const BorderSide(color: Color(0xFFE0E5EB)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)))),
                const SizedBox(height: 15),
                TextButton(onPressed: busy ? null : () => setState(() { registering = !registering; error = null; info = null; }),
                  child: Text(registering ? 'Zaten hesabın var mı? Giriş yap' : 'Hesabın yok mu? Kayıt ol', style: const TextStyle(color: Colors.blueGrey, fontWeight: FontWeight.w600))),
              ])),
          ]),
        )),
      ))),
    );
  }
}

class _LoginFieldLabel extends StatelessWidget {
  const _LoginFieldLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Text(label, style: const TextStyle(fontSize: 11, color: navy, fontWeight: FontWeight.w900, letterSpacing: .5));
}
InputDecoration _loginInputDecoration(String hint, IconData icon) => InputDecoration(
  hintText: hint, prefixIcon: Icon(icon, color: Colors.blueGrey, size: 19), filled: true, fillColor: Colors.white,
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE3E8EF))),
  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: Color(0xFFE3E8EF))),
  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: const BorderSide(color: blue, width: 1.5)),
);

class AccountAccessDialog extends StatefulWidget {
  const AccountAccessDialog({super.key, this.onAuthenticated, this.onSignedOut});
  final Future<void> Function()? onAuthenticated;
  final Future<void> Function()? onSignedOut;
  @override
  State<AccountAccessDialog> createState() => _AccountAccessDialogState();
}

class _AccountAccessDialogState extends State<AccountAccessDialog> {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final nameController = TextEditingController();
  bool registering = false;
  bool busy = false;
  String? errorText;
  String? infoText;

  @override
  void dispose() { emailController.dispose(); passwordController.dispose(); nameController.dispose(); super.dispose(); }

  Future<void> submit() async {
    if (!supabaseConfigured) return;
    if (emailController.text.trim().isEmpty || passwordController.text.length < 6) {
      setState(() => errorText = 'E-posta gir ve en az 6 karakterli bir şifre kullan.');
      return;
    }
    setState(() { busy = true; errorText = null; infoText = null; });
    try {
      final auth = Supabase.instance.client.auth;
      if (registering) {
        final response = await auth.signUp(email: emailController.text.trim(), password: passwordController.text, data: {'display_name': nameController.text.trim()}, emailRedirectTo: 'com.kocio.app://login-callback');
        if (response.session == null) {
          setState(() => infoText = 'Kayıt isteği alındı. E-posta doğrulamasını tamamla, ardından giriş yap.');
        } else if (mounted) { await widget.onAuthenticated?.call(); Navigator.of(context).pop(); }
      } else {
        await auth.signInWithPassword(email: emailController.text.trim(), password: passwordController.text);
        await widget.onAuthenticated?.call();
        if (mounted) Navigator.of(context).pop();
      }
    } on AuthException catch (e) {
      setState(() => errorText = e.message);
    } catch (_) {
      setState(() => errorText = 'İşlem tamamlanamadı. Bağlantını ve Supabase ayarlarını kontrol et.');
    } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> resetPassword() async {
    if (!supabaseConfigured || emailController.text.trim().isEmpty) {
      setState(() => errorText = 'Önce e-posta adresini gir.');
      return;
    }
    setState(() { busy = true; errorText = null; infoText = null; });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(emailController.text.trim(), redirectTo: 'com.kocio.app://login-callback');
      setState(() => infoText = 'Şifre yenileme bağlantısı e-posta adresine gönderildiyse gelen kutunu kontrol et.');
    } on AuthException catch (e) {
      setState(() => errorText = e.message);
    } catch (_) {
      setState(() => errorText = 'Şifre yenileme isteği gönderilemedi. Tekrar dene.');
    } finally { if (mounted) setState(() => busy = false); }
  }
  Future<void> signOut() async {
    setState(() => busy = true);
    try {
      await Supabase.instance.client.auth.signOut();
      await widget.onSignedOut?.call();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) setState(() => errorText = 'Oturum kapatılamadı. Tekrar dene.');
    }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final configured = supabaseConfigured;
    final session = configured ? Supabase.instance.client.auth.currentSession : null;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      title: const Row(children: [
        CircleAvatar(backgroundColor: Color(0xFFEAF2FF), child: Icon(Icons.shield_outlined, color: navy)),
        SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Hesap ve güvenlik', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
          SizedBox(height: 2),
          Text('Oturum ve erişim bilgilerini yönet', style: TextStyle(fontSize: 11, color: Colors.blueGrey, fontWeight: FontWeight.normal)),
        ])),
      ]),
      content: SizedBox(height: MediaQuery.of(context).size.height * .42, child: SingleChildScrollView(child: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!configured) ...[
          const Icon(Icons.cloud_off_outlined, color: blue, size: 38),
          const SizedBox(height: 10),
          const Text('Hesap bağlantısı henüz yapılandırılmadı.', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
          const SizedBox(height: 6),
          const Text('Supabase projesi oluşturulduğunda SUPABASE_URL ve SUPABASE_ANON_KEY derleme değişkenleri tanımlanacak. Yerel çalışma verilerin cihazında kalır.', style: TextStyle(color: Colors.blueGrey)),
        ] else if (session != null) ...[
          const Icon(Icons.verified_user_outlined, color: blue, size: 38),
          const SizedBox(height: 10),
          const Text('Oturum açık', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
          Text(session.user.email ?? 'E-posta bilgisi yok'),
          const SizedBox(height: 14),
          FilledButton.icon(onPressed: busy ? null : signOut, icon: const Icon(Icons.logout), label: const Text('Oturumu kapat')),
        ] else ...[
          Text(registering ? 'Yeni öğrenci hesabı oluştur' : 'Hesabına giriş yap', style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
          if (registering) ...[const SizedBox(height: 10), TextField(controller: nameController, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Ad soyad', border: OutlineInputBorder()))],
          const SizedBox(height: 10),
          TextField(controller: emailController, keyboardType: TextInputType.emailAddress, autofillHints: const [AutofillHints.email], decoration: const InputDecoration(labelText: 'E-posta', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: passwordController, obscureText: true, autofillHints: [registering ? AutofillHints.newPassword : AutofillHints.password], decoration: const InputDecoration(labelText: 'Şifre (en az 6 karakter)', border: OutlineInputBorder())),
          const SizedBox(height: 8),
          TextButton(onPressed: busy ? null : () => setState(() { registering = !registering; errorText = null; infoText = null; }), child: Text(registering ? 'Zaten hesabın var mı? Giriş yap' : 'Hesabın yok mu? Kayıt ol')),
          if (!registering) TextButton(onPressed: busy ? null : resetPassword, child: const Text('Şifremi unuttum')),
          if (infoText != null) Text(infoText!, style: const TextStyle(color: Colors.green)),
          if (errorText != null) Text(errorText!, style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 8),
          FilledButton(onPressed: busy ? null : submit, child: busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(registering ? 'Hesap oluştur' : 'Giriş yap')),
        ],
      ])))),
      actions: [TextButton(onPressed: busy ? null : () => Navigator.of(context).pop(), child: const Text('Kapat'))],
    );
  }
}
String _formatCumulativeExamAnalysis(List<Map<String, dynamic>> exams) {
  final subjects = <String, Map<String, int>>{};
  final topicTotals = <String, Map<String, Map<String, int>>>{};
  for (final exam in exams) {
    final rows = (exam['subject_results'] as List?) ?? const [];
    for (final rawSubject in rows) {
      if (rawSubject is! Map) continue;
      final subject = Map<String, dynamic>.from(rawSubject);
      final name = (subject['subject'] ?? 'Ders').toString();
      final correct = (subject['correct'] as num?)?.toInt() ?? 0;
      final wrong = (subject['wrong'] as num?)?.toInt() ?? 0;
      final empty = (subject['empty'] as num?)?.toInt() ?? 0;
      final total = subjects.putIfAbsent(name, () => {'correct': 0, 'wrong': 0, 'empty': 0});
      total['correct'] = total['correct']! + correct;
      total['wrong'] = total['wrong']! + wrong;
      total['empty'] = total['empty']! + empty;
      final topicRows = (subject['topicResults'] as List?) ?? const [];
      for (final rawTopic in topicRows) {
        if (rawTopic is! Map) continue;
        final topic = Map<String, dynamic>.from(rawTopic);
        final topicName = (topic['topic'] ?? 'Konu').toString();
        final topicMap = topicTotals.putIfAbsent(name, () => {});
        final counts = topicMap.putIfAbsent(topicName, () => {'correct': 0, 'wrong': 0, 'empty': 0});
        counts['correct'] = counts['correct']! + ((topic['correct'] as num?)?.toInt() ?? 0);
        counts['wrong'] = counts['wrong']! + ((topic['wrong'] as num?)?.toInt() ?? 0);
        counts['empty'] = counts['empty']! + ((topic['empty'] as num?)?.toInt() ?? 0);
      }
    }
  }
  if (subjects.isEmpty) return 'Ders bazlı sonuç henüz bulunmuyor.';
  final lines = <String>[];
  for (final entry in subjects.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
    final counts = entry.value;
    final net = counts['correct']! - counts['wrong']! / 4;
    lines.add('${entry.key}: ${counts['correct']}D · ${counts['wrong']}Y · ${counts['empty']}B · ${net.toStringAsFixed(2)} net');
    final topics = topicTotals[entry.key];
    if (topics != null) {
      for (final topic in topics.entries.toList()..sort((a, b) => a.key.compareTo(b.key))) {
        final t = topic.value;
        final topicNet = t['correct']! - t['wrong']! / 4;
        lines.add('  • ${topic.key}: ${t['correct']}D · ${t['wrong']}Y · ${t['empty']}B · ${topicNet.toStringAsFixed(2)} net');
      }
    }
  }
  return lines.join('\\n');
}

String _formatExamReport(Map<String, dynamic> exam) {
  final lines = <String>[
    '${exam['name'] ?? 'Deneme'} · ${exam['correct'] ?? 0}D ${exam['wrong'] ?? 0}Y · ${exam['taken_at'] ?? ''}'.trim(),
  ];
  final subjectRows = (exam['subject_results'] as List?) ?? const [];
  for (final rawSubject in subjectRows) {
    if (rawSubject is! Map) continue;
    final subject = Map<String, dynamic>.from(rawSubject);
    final name = (subject['subject'] ?? 'Ders').toString();
    final correct = (subject['correct'] as num?)?.toInt() ?? 0;
    final wrong = (subject['wrong'] as num?)?.toInt() ?? 0;
    final empty = (subject['empty'] as num?)?.toInt() ?? 0;
    final net = correct - wrong / 4;
    lines.add('  $name: $correct D · $wrong Y · $empty B · ${net.toStringAsFixed(2)} net');
    final topicRows = (subject['topicResults'] as List?) ?? const [];
    for (final rawTopic in topicRows) {
      if (rawTopic is! Map) continue;
      final topic = Map<String, dynamic>.from(rawTopic);
      final topicCorrect = (topic['correct'] as num?)?.toInt() ?? 0;
      final topicWrong = (topic['wrong'] as num?)?.toInt() ?? 0;
      final topicEmpty = (topic['empty'] as num?)?.toInt() ?? 0;
      final topicNet = topicCorrect - topicWrong / 4;
      lines.add('    • ${topic['topic'] ?? 'Konu'}: $topicCorrect D · $topicWrong Y · $topicEmpty B · ${topicNet.toStringAsFixed(2)} net');
    }
  }
  return lines.join('\\n');
}

class StudentHome extends StatefulWidget {
  const StudentHome({
    super.key,
    this.initialRole = 'student',
    this.initialInstitutionId,
  });
  final String initialRole;
  final String? initialInstitutionId;
  @override
  State<StudentHome> createState() => _StudentHomeState();
}

class _StudentHomeState extends State<StudentHome> {
  String _storageScope = 'guest';
  String _storageKey(String key) => 'kocio.$_storageScope.$key';
  int tab = 0;
  bool _parentReportOpened = false;
  String student = 'Demo Öğrenci';
  String studentId = '';
  String institutionName = '';
  String coachName = '';
  String examGoal = '';
  List<String> examGoals = [];
  List<Map<String, dynamic>> examCatalog = [];
  bool examCatalogLoading = false;
  String? examCatalogError;
  bool examStructureLoading = false;
  String? examStructureError;
  List<Map<String, dynamic>> studentExamStructures = [];
  String targetNote = 'Hedefini belirle';
  List<StudyTask> tasks = [
    StudyTask('Paragrafta anlam', 'Türkçe', 40, done: true),
    StudyTask('Problemler', 'Matematik', 60),
    StudyTask('Osmanlı kültür ve medeniyet', 'Tarih', 35),
    StudyTask('Türkiye’nin iklimi', 'Coğrafya', 30),
  ];
  List<StudentNote> notes = [StudentNote('Bugün hedefim 3 saat verimli çalışmak.')];
  List<String> coachingHistory = [];
  List<String> coachAgenda = [ ];
  List<CoachFeedback> coachFeedbacks = [];
  List<CoachAssignment> coachAssignments = [];
  List<ExamRecord> exams = [];
  List<TopicProgress> topics = [
    TopicProgress('Türkçe', 'Paragrafta anlam', 70),
    TopicProgress('Matematik', 'Problemler', 35),
    TopicProgress('Tarih', 'Osmanlı kültür ve medeniyet', 55),
    TopicProgress('Coğrafya', 'Türkiye’nin iklimi', 20),
  ];
  final noteController = TextEditingController();
  final coachAgendaController = TextEditingController();
  final examController = TextEditingController(text: 'Haftalık Genel Deneme');
  final correctController = TextEditingController();
  final wrongController = TextEditingController();
  final emptyController = TextEditingController();
  bool loaded = false;
  int focusSeconds = 25 * 60;
  bool focusRunning = false;
  Timer? focusTicker;
  int weeklyGoalHours = 24;
  bool dailyReminderEnabled = false;
  int dailyReminderHour = 20;
  int dailyReminderMinute = 0;
  List<FocusSession> focusSessions = [];
  List<WeekPlanEntry> weekPlan = [];
  String selectedDay = 'Pazartesi';
  bool coachStudentsLoading = false;
  String? coachStudentsError;
  List<Map<String, dynamic>> cloudCoachStudents = [];
  bool institutionLoading = false;
  String? institutionError;
  String? adminInstitutionId;
  String adminInstitutionName = '';
  List<Map<String, dynamic>> institutionCoaches = [];
  List<Map<String, dynamic>> institutionStudents = [];
  List<Map<String, dynamic>> institutionParents = [];
  List<Map<String, dynamic>> institutionAssignments = [];
  List<Map<String, dynamic>> institutionInvites = [];
  List<Map<String, dynamic>> institutionClasses = [];
  bool _studentExcelLoading = false;
  List<Map<String, dynamic>> _studentExcelRows = [];

  @override
  void initState() {
    super.initState();
    tab = (widget.initialRole == 'coach' || widget.initialRole == 'institution_admin') ? 7 : 0;
    _load();
    if (widget.initialRole == 'institution_admin') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadInstitutionAdminData();
      });
    }
  }

  void _resetAccountData() {
    student = 'Demo Öğrenci';
    studentId = '';
    institutionName = '';
    coachName = '';
    examGoal = '';
    examGoals = [];
    targetNote = 'Hedefini belirle';
    tasks = [];
    notes = [];
    coachingHistory = [];
    coachAgenda = [];
    coachFeedbacks = [];
    coachAssignments = [];
    exams = [];
    topics = [];
    focusSessions = [];
    weekPlan = [];
    weeklyGoalHours = 24;
    dailyReminderEnabled = false;
    dailyReminderHour = 20;
    dailyReminderMinute = 0;
    tab = 0;
    focusRunning = false;
    focusSeconds = 25 * 60;
    cloudCoachStudents = [];
    coachStudentsError = null;
    institutionLoading = false;
    institutionError = null;
    adminInstitutionId = null;
    adminInstitutionName = '';
    institutionCoaches = [];
    institutionStudents = [];
    institutionParents = [];
    institutionAssignments = [];
    institutionInvites = [];
    institutionClasses = [];
    _studentExcelLoading = false;
    _studentExcelRows = [];
    loaded = false;
  }

  Future<void> _activateAccountStorage() async {
    final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
    if (user == null) return;
    final nextScope = 'user_${user.id}';
    if (_storageScope == nextScope) return;
    await _notificationPlugin.cancel(1001);
    if (!mounted) return;
    setState(() {
      _storageScope = nextScope;
      _resetAccountData();
    });
    await _load();
    if (dailyReminderEnabled) {
      await _scheduleDailyReminder(dailyReminderHour, dailyReminderMinute);
    }
  }

  Future<void> _handleSignedOut() async {
    // Keep the previous account's namespaced data; only clear the visible session.
    focusTicker?.cancel();
    await _notificationPlugin.cancel(1001);
    if (!mounted) return;
    setState(() {
      _storageScope = 'guest';
      _resetAccountData();
    });
    await _load();
  }

  Future<void> _load() async {
    final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
    _storageScope = user == null ? 'guest' : 'user_${user.id}';
    final p = await SharedPreferences.getInstance();
    if (_storageScope == 'guest') {
      const legacyKeys = [
        'student', 'studentId', 'institutionName', 'coachName', 'examGoal',
        'examGoals', 'targetNote', 'tasks', 'notes', 'coachingHistory',
        'coachAgenda', 'coachFeedbacks', 'coachAssignments', 'exams', 'topics',
        'weeklyGoalHours', 'dailyReminderEnabled', 'dailyReminderHour',
        'dailyReminderMinute', 'focusSessions', 'weekPlan',
      ];
      for (final key in legacyKeys) {
        final scopedKey = _storageKey(key);
        if (p.containsKey(scopedKey) || !p.containsKey(key)) continue;
        final value = p.get(key);
        if (value is String) await p.setString(scopedKey, value);
        else if (value is int) await p.setInt(scopedKey, value);
        else if (value is bool) await p.setBool(scopedKey, value);
        else if (value is double) await p.setDouble(scopedKey, value);
        else if (value is List<String>) await p.setStringList(scopedKey, value);
      }
    }
    if (!mounted) return;
    final storedStudentId = p.getString(_storageKey('studentId'));
    final resolvedStudentId = storedStudentId ??
        'stu_${DateTime.now().microsecondsSinceEpoch}';
    if (storedStudentId == null) {
      await p.setString(_storageKey('studentId'), resolvedStudentId);
    }
    if (!mounted) return;
    var needsStableIdMigration = false;
    setState(() {
      student = p.getString(_storageKey('student')) ?? student;
      studentId = resolvedStudentId;
      institutionName = p.getString(_storageKey('institutionName')) ?? institutionName;
      coachName = p.getString(_storageKey('coachName')) ?? coachName;
      examGoal = p.getString(_storageKey('examGoal')) ?? '';
      final savedExamGoals = p.getString(_storageKey('examGoals'));
      if (savedExamGoals != null) examGoals = List<String>.from(jsonDecode(savedExamGoals));
      if (examGoals.isEmpty && examGoal.isNotEmpty) examGoals = [examGoal];
      targetNote = p.getString(_storageKey('targetNote')) ?? targetNote;
      final t = p.getString(_storageKey('tasks'));
      if (t != null) tasks = (jsonDecode(t) as List).map((e) => StudyTask.fromJson(e)).toList();
      final n = p.getString(_storageKey('notes'));
      if (n != null) notes = (jsonDecode(n) as List).map((item) {
        if (item is Map) {
          final noteJson = Map<String, dynamic>.from(item);
          if ((noteJson['id'] ?? '').toString().isEmpty) {
            needsStableIdMigration = true;
          }
          return StudentNote.fromJson(noteJson);
        }
        needsStableIdMigration = true;
        return StudentNote(item.toString());
      }).toList();
      final ch = p.getString(_storageKey('coachingHistory'));
      if (ch != null) coachingHistory = List<String>.from(jsonDecode(ch));
      final ca = p.getString(_storageKey('coachAgenda'));
      if (ca != null) coachAgenda = List<String>.from(jsonDecode(ca));
      final cf = p.getString(_storageKey('coachFeedbacks'));
      if (cf != null) coachFeedbacks = (jsonDecode(cf) as List).map((e) => CoachFeedback.fromJson(Map<String, dynamic>.from(e))).toList();
      final cas = p.getString(_storageKey('coachAssignments'));
      if (cas != null) coachAssignments = (jsonDecode(cas) as List).map((e) => CoachAssignment.fromJson(Map<String, dynamic>.from(e))).toList();
      final e = p.getString(_storageKey('exams'));
      if (e != null) exams = (jsonDecode(e) as List).map((x) => ExamRecord.fromJson(x)).toList();
      final tp = p.getString(_storageKey('topics'));
      if (tp != null) topics = (jsonDecode(tp) as List).map((x) => TopicProgress.fromJson(x)).toList();
      weeklyGoalHours = p.getInt(_storageKey('weeklyGoalHours')) ?? weeklyGoalHours;
      dailyReminderEnabled = p.getBool(_storageKey('dailyReminderEnabled')) ?? false;
      dailyReminderHour = (p.getInt(_storageKey('dailyReminderHour')) ?? 20).clamp(0, 23).toInt();
      dailyReminderMinute = (p.getInt(_storageKey('dailyReminderMinute')) ?? 0).clamp(0, 59).toInt();
      final fs = p.getString(_storageKey('focusSessions'));
      if (fs != null) focusSessions = (jsonDecode(fs) as List).map((x) {
        final sessionJson = Map<String, dynamic>.from(x);
        if ((sessionJson['id'] ?? '').toString().isEmpty) {
          needsStableIdMigration = true;
        }
        return FocusSession.fromJson(sessionJson);
      }).toList();
      final wp = p.getString(_storageKey('weekPlan'));
      if (wp != null) weekPlan = (jsonDecode(wp) as List).map((x) => WeekPlanEntry.fromJson(x)).toList();
      loaded = true;
      if (widget.initialRole == 'parent' && !_parentReportOpened) {
        _parentReportOpened = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openParentReports();
        });
      }
    });
    // Persist generated IDs for legacy records once so they remain stable
    // across restarts and cannot create duplicate cloud rows on each sync.
    if (needsStableIdMigration) await _save();

    // Load the authenticated user's cloud profile before showing the dashboard.
    // Local demo defaults must never mask a real account profile.
    if (user != null && supabaseConfigured) {
      try {
        final remote = await Supabase.instance.client
            .from('profiles')
            .select('display_name, exam_goal, target_note')
            .eq('id', user.id)
            .maybeSingle();
        if (remote != null && mounted) {
          setState(() {
            final remoteName = (remote['display_name'] ?? '').toString().trim();
            final remoteGoal = (remote['exam_goal'] ?? '').toString().trim();
            final remoteTarget = (remote['target_note'] ?? '').toString().trim();
            if (remoteName.isNotEmpty) student = remoteName;
            if (remoteGoal.isNotEmpty) {
              examGoal = remoteGoal;
              if (examGoals.isEmpty) {
                examGoals = [remoteGoal];
              }
            }
            if (remoteTarget.isNotEmpty) targetNote = remoteTarget;
          });
        }
      } on PostgrestException catch (e) {
        debugPrint('KOCIO profile load failed: ${e.message}');
      } catch (e) {
        debugPrint('KOCIO profile load failed: $e');
      }
    }
  }
  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_storageKey('student'), student);
    await p.setString(_storageKey('studentId'), studentId);
    await p.setString(_storageKey('institutionName'), institutionName);
    await p.setString(_storageKey('coachName'), coachName);
    await p.setString(_storageKey('examGoal'), examGoal);
    await p.setString(_storageKey('examGoals'), jsonEncode(examGoals));
    await p.setString(_storageKey('targetNote'), targetNote);
    await p.setString(_storageKey('tasks'), jsonEncode(tasks.map((e) => e.toJson()).toList()));
    await p.setString(_storageKey('notes'), jsonEncode(notes.map((e) => e.toJson()).toList()));
    await p.setString(_storageKey('coachingHistory'), jsonEncode(coachingHistory));
    await p.setString(_storageKey('coachAgenda'), jsonEncode(coachAgenda));
    await p.setString(_storageKey('coachFeedbacks'), jsonEncode(coachFeedbacks.map((e) => e.toJson()).toList()));
    await p.setString(_storageKey('coachAssignments'), jsonEncode(coachAssignments.map((e) => e.toJson()).toList()));
    await p.setString(_storageKey('exams'), jsonEncode(exams.map((e) => e.toJson()).toList()));
    await p.setString(_storageKey('topics'), jsonEncode(topics.map((e) => e.toJson()).toList()));
    await p.setInt(_storageKey('weeklyGoalHours'), weeklyGoalHours);
    await p.setBool(_storageKey('dailyReminderEnabled'), dailyReminderEnabled);
    await p.setInt(_storageKey('dailyReminderHour'), dailyReminderHour);
    await p.setInt(_storageKey('dailyReminderMinute'), dailyReminderMinute);
    await p.setString(_storageKey('focusSessions'), jsonEncode(focusSessions.map((e) => e.toJson()).toList()));
    await p.setString(_storageKey('weekPlan'), jsonEncode(weekPlan.map((e) => e.toJson()).toList()));
  }
  int get completed => tasks.where((e) => e.done).length;
  int get minutes => tasks.where((e) => e.done).fold(0, (s, e) => s + e.minutes);
  double get progress => tasks.isEmpty ? 0 : completed / tasks.length;
  int get pendingTasks => tasks.where((e) => !e.done).length;
  int get pendingWeekEntries => weekPlan.where((e) => !e.done).length;
  TopicProgress? get criticalTopic {
    final active = topics.where((t) => !t.completed && t.percent < 40).toList()
      ..sort((a, b) => a.percent.compareTo(b.percent));
    return active.isEmpty ? null : active.first;
  }
  String get coachingIntervention {
    if (pendingTasks >= 3) return 'Günlük görev yükü birikiyor. Bugün önce en önemli iki görevi tamamla; kalanları gerçekçi sürelerle yeniden planla.';
    if (mostDecliningSubject != null) return '${mostDecliningSubject!.subject} dersinde düşüş var. Son deneme yanlışlarını incele ve bu derse kısa tekrar + hedefli soru çözümü ekle.';
    if (criticalTopic != null) return '${criticalTopic!.subject} dersindeki “${criticalTopic!.topic}” konusu kritik seviyede. Konu anlatımı sonrası temel seviye sorularla pekiştir.';
    if (pendingWeekEntries >= 3) return 'Haftalık programda tamamlanmamış görevler birikmiş. Programı gözden geçirip öncelikleri yeniden sırala.';
    if (pendingTasks > 0) return 'Bugün ${pendingTasks} tamamlanmamış görevin var. En kısa ve en önemli görevden başlayarak ilerle.';
    return 'Çalışma düzenin dengeli görünüyor. İstikrarı koru ve yeni deneme sonuçlarını düzenli kaydet.';
  }
  void _openDailyRecovery() {
    final pending = tasks.where((task) => !task.done).toList();
    int priorityScore(StudyTask task) {
      var score = 0;
      final subject = task.subject.trim().toLowerCase();
      if (mostDecliningSubject?.subject.toLowerCase() == subject) score += 100;
      if (criticalTopic?.subject.toLowerCase() == subject) score += 80;
      if (weakestTopic?.subject.toLowerCase() == subject) score += 50;
      final matchingTopic = topics.where((topic) =>
        topic.subject.toLowerCase() == subject &&
        task.title.toLowerCase().contains(topic.topic.toLowerCase())
      );
      if (matchingTopic.isNotEmpty) score += 40;
      return score;
    }
    pending.sort((a, b) {
      final byPriority = priorityScore(b).compareTo(priorityScore(a));
      return byPriority != 0 ? byPriority : a.minutes.compareTo(b.minutes);
    });
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Önceliklendirilecek bekleyen görev yok.')),
      );
      return;
    }
    setState(() {
      // Tamamlanan görevleri koru; akademik riski yüksek dersleri öncele,
      // eşit öncelikte kısa ve tamamlanabilir görevleri öne al.
      tasks = [...tasks.where((task) => task.done), ...pending];
      tab = 1;
      coachingHistory.insert(
        0,
        '${DateTime.now().toIso8601String()} · Günlük görevler yeniden sıralandı: önce en kısa ${pending.length >= 2 ? 2 : pending.length} görev',
      );
    });
    _save();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Akademik önceliklere göre sıralandı. Önce ${pending.take(2).map((task) => task.title).join(' ve ')} görevlerini tamamla.')),
    );
  }

  String get coachingImpact {
    if (pendingTasks >= 3) return 'Beklenen kazanım: görev birikimini azaltmak ve bugünkü çalışma yükünü kontrol altına almak.';
    if (mostDecliningSubject != null) return 'Beklenen kazanım: düşüş görülen derste yanlışları belirleyip net kaybını durdurmaya odaklanmak.';
    if (criticalTopic != null) return 'Beklenen kazanım: eksik konudaki temel kazanımları güçlendirerek yeni sorulara hazırlık yapmak.';
    if (pendingWeekEntries >= 3) return 'Beklenen kazanım: haftalık iş yükünü daha dengeli dağıtmak.';
    return 'Beklenen kazanım: çalışma düzenini korumak ve ilerlemeyi istikrarlı sürdürmek.';
  }

  void _addCoachingAction() {
    final trend = mostDecliningSubject;
    final topic = criticalTopic ?? weakestTopic;
    final subject = trend?.subject ?? topic?.subject ?? 'Genel';
    final title = trend != null
        ? '${trend.subject} son deneme yanlış analizi'
        : topic != null
            ? '${topic.topic} tekrar ve temel soru çözümü'
            : 'Haftalık hedef değerlendirmesi';
    if (tasks.any((t) => !t.done && t.title == title)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu koçluk önerisi planında zaten var.')));
      return;
    }
    setState(() {
      tasks.insert(0, StudyTask(title, subject, 35));
      coachingHistory.insert(0, '${DateTime.now().toIso8601String()} · $subject: $title (35 dk)');
    });
    _save();
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koçluk önerisi bugünkü planına eklendi.')));
  }
  TopicProgress? get weakestTopic {
    final active = topics.where((t) => !t.completed).toList()
      ..sort((a, b) => a.percent.compareTo(b.percent));
    return active.isEmpty ? null : active.first;
  }
  SubjectExamResult? get weakestExamSubject {
    if (exams.isEmpty) return null;
    final results = exams.first.subjectResults.where((r) => r.correct + r.wrong + r.empty > 0).toList();
    if (results.isEmpty) return null;
    results.sort((a, b) {
      final aRate = a.correct + a.wrong == 0 ? 0.0 : a.net / (a.correct + a.wrong);
      final bRate = b.correct + b.wrong == 0 ? 0.0 : b.net / (b.correct + b.wrong);
      return aRate.compareTo(bRate);
    });
    return results.first;
  }
  List<SubjectTrend> get subjectTrends {
    final grouped = <String, List<SubjectExamResult>>{};
    final names = <String, String>{};
    for (final exam in exams) {
      for (final result in exam.subjectResults) {
        if (result.correct + result.wrong + result.empty == 0) continue;
        final key = result.subject.trim().toLowerCase();
        if (key.isEmpty) continue;
        grouped.putIfAbsent(key, () => []).add(result);
        names.putIfAbsent(key, () => result.subject.trim());
      }
    }
    final trends = <SubjectTrend>[];
    for (final entry in grouped.entries) {
      if (entry.value.length < 2) continue;
      final latest = entry.value[0];
      final previous = entry.value[1];
      double rate(SubjectExamResult r) {
        final attempted = r.correct + r.wrong;
        return attempted == 0 ? 0 : r.net / attempted;
      }
      trends.add(SubjectTrend(names[entry.key]!, rate(latest), rate(previous), entry.value.length));
    }
    trends.sort((a, b) => a.change.compareTo(b.change));
    return trends;
  }
  SubjectTrend? get mostDecliningSubject {
    final declining = subjectTrends.where((t) => t.change < -0.005).toList();
    return declining.isEmpty ? null : declining.first;
  }
  double get averageTopicProgress => topics.isEmpty
      ? 0
      : topics.fold<int>(0, (sum, t) => sum + t.percent) / topics.length;
  double get averageRecentNet {
    if (exams.isEmpty) return 0;
    final recent = exams.take(3).toList();
    return recent.fold<double>(0, (sum, e) => sum + e.net) / recent.length;
  }

  int get weeklyFocusMinutes => focusSessions.where((e) { final d = DateTime.tryParse(e.date); return d != null && DateTime.now().difference(d).inDays < 7 && !d.isAfter(DateTime.now()); }).fold(0, (sum, e) => sum + e.minutes);

  @override
  void dispose() {
    focusTicker?.cancel();
    noteController.dispose();
    coachAgendaController.dispose(); examController.dispose(); correctController.dispose(); wrongController.dispose(); emptyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_dashboard(), _plan(), _analysis(), _notes(), _topics(), _focus(), _weeklyPlanner(), _coachPreview(), _examProgram()];
    final accountMenuItems = <PopupMenuEntry<String>>[
      if (widget.initialRole == 'student' || widget.initialRole == 'parent')
        PopupMenuItem(value: 'guardian', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.family_restroom_outlined), title: Text(widget.initialRole == 'student' ? 'Veli bağlantılarım' : 'Öğrenci davet kodu gir'))),
      if (widget.initialRole == 'student' || widget.initialRole == 'coach')
        PopupMenuItem(value: 'coach', child: ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.workspace_premium_outlined), title: Text(widget.initialRole == 'coach' ? 'Öğrenci davet et' : 'Koç bağlantılarım'))),
      if (widget.initialRole != 'parent')
        const PopupMenuItem(value: 'parent_reports', child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.family_restroom_outlined), title: Text('Veli paneli'))),
      const PopupMenuDivider(),
      const PopupMenuItem(value: 'profile', child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_outlined), title: Text('Profil ve hedefler'))),
      const PopupMenuItem(value: 'account', child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.manage_accounts_outlined), title: Text('Hesap ve güvenlik'))),
    ];
    if (widget.initialRole == 'institution_admin') {
      return Scaffold(
        backgroundColor: const Color(0xFFF4F7FB),
        appBar: AppBar(
          backgroundColor: Colors.white,
          foregroundColor: navy,
          elevation: 0,
          title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('KOCIO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1, color: navy)),
            Text('Kurum yönetim merkezi', style: TextStyle(fontSize: 11, color: Colors.blueGrey)),
          ]),
          actions: [
            IconButton(tooltip: 'Kurum verilerini yenile', onPressed: institutionLoading ? null : _loadInstitutionAdminData, icon: const Icon(Icons.refresh)),
            PopupMenuButton<String>(
              tooltip: 'Hesap ve güvenlik',
              icon: const Icon(Icons.account_circle_outlined),
              onSelected: (value) {
                if (value == 'profile') _editProfile();
                if (value == 'account') showDialog<void>(context: context, builder: (_) => AccountAccessDialog(onAuthenticated: _syncProfileToCloud, onSignedOut: _handleSignedOut));
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'profile', child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.edit_outlined), title: Text('Profil'))),
                PopupMenuItem(value: 'account', child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.security_outlined), title: Text('Hesap ve güvenlik'))),
              ],
            ),
          ],
        ),
        body: SafeArea(child: loaded ? _coachPreview() : const Center(child: CircularProgressIndicator())),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(14)), child: const Center(child: Text('K', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)))),
          const SizedBox(width: 12),
          const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('KOCIO', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1, color: navy)), Text('Öğrenci çalışma merkezi', style: TextStyle(fontSize: 11, color: Colors.blueGrey))]),
        ]),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Profil ve hesap menüsü',
            icon: const Icon(Icons.account_circle_outlined, color: navy),
            onSelected: (value) {
              switch (value) {
                case 'guardian':
                  _manageGuardianLink();
                  break;
                case 'coach':
                  if (widget.initialRole == 'student') {
                    _showIndependentCoachConnections();
                  } else {
                    _manageIndependentCoachLink();
                  }
                  break;
                case 'parent_reports':
                  _openParentReports();
                  break;
                case 'profile':
                  _editProfile();
                  break;
                case 'account':
                  showDialog<void>(context: context, builder: (_) => AccountAccessDialog(onAuthenticated: _syncProfileToCloud, onSignedOut: _handleSignedOut));
                  break;
              }
            },
            itemBuilder: (_) => accountMenuItems,
          ),
        ],
      ),
      body: SafeArea(child: loaded ? pages[tab] : const Center(child: CircularProgressIndicator())),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab < 4 ? tab : 4,
        onDestinationSelected: (v) { if (v < 4) { setState(() => tab = v); } else { _openMore(); } },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Ana sayfa'),
          NavigationDestination(icon: Icon(Icons.checklist_rtl), label: 'Planım'),
          NavigationDestination(icon: Icon(Icons.analytics_outlined), label: 'Denemeler'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Koç'),
          NavigationDestination(icon: Icon(Icons.more_horiz), label: 'Diğer'),
        ],
      ),
    );
  }

  Future<void> _openMore() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              minVerticalPadding: 14,
              leading: const CircleAvatar(backgroundColor: Color(0xFFE8F0FF), child: Icon(Icons.school_outlined, color: blue)),
              title: const Text('Sınav programım', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Hedef sınavların, oturumlar, dersler ve konular'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheetContext, 8),
            ),
            ListTile(
              minVerticalPadding: 14,
              leading: const CircleAvatar(backgroundColor: Color(0xFFE8F0FF), child: Icon(Icons.calendar_view_week, color: blue)),
              title: const Text('Haftalık program', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Günlere göre ders ve görev planla'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheetContext, 6),
            ),
            ListTile(
              minVerticalPadding: 14,
              leading: const CircleAvatar(backgroundColor: Color(0xFFE8F0FF), child: Icon(Icons.menu_book_outlined, color: blue)),
              title: const Text('Konu takibi'),
              subtitle: const Text('Ders ve konu ilerlemeni yönet'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheetContext, 4),
            ),
            ListTile(
              minVerticalPadding: 14,
              leading: const CircleAvatar(backgroundColor: Color(0xFFE8F0FF), child: Icon(Icons.timer_outlined, color: blue)),
              title: const Text('Odak sayacı'),
              subtitle: const Text('Pomodoro ve haftalık hedef'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(sheetContext, 5),
            ),
            if (widget.initialRole == 'coach' || widget.initialRole == 'institution_admin')
              ListTile(
                minVerticalPadding: 14,
                leading: const CircleAvatar(backgroundColor: Color(0xFFE8F0FF), child: Icon(Icons.supervisor_account_outlined, color: blue)),
                title: Text(widget.initialRole == 'institution_admin' ? 'Kurum yönetimi' : 'Koç paneli'),
                subtitle: Text(widget.initialRole == 'institution_admin' ? 'Kurum, sınıf, şube ve üyelik işlemlerini yönet' : 'Atanmış öğrencileri ve koçluk çalışmalarını yönet'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(sheetContext, 7),
              ),
          ]),
        ),
      ),
    );
    if (choice != null && mounted) {
      setState(() => tab = choice);
      if (choice == 8) await _loadStudentExamStructures();
    }
  }

  Future<void> _loadCoachStudents() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      setState(() => coachStudentsError = 'Koç hesabıyla giriş yapmalısın.');
      return;
    }
    setState(() { coachStudentsLoading = true; coachStudentsError = null; });
    try {
      final client = Supabase.instance.client;
      final userId = client.auth.currentUser!.id;
      final membership = await client.from('memberships').select('institution_id').eq('user_id', userId).eq('role', 'coach').eq('status', 'active');
      final institutionIds = (membership as List)
          .map((row) => row['institution_id'] as String).toSet().toList();
      final requestedInstitutionId = widget.initialInstitutionId;
      final scopedInstitutionIds = requestedInstitutionId != null &&
              institutionIds.contains(requestedInstitutionId)
          ? [requestedInstitutionId]
          : institutionIds;
      final independentWorkspace = widget.initialInstitutionId == null ||
          widget.initialInstitutionId!.isEmpty;
      final independentRows = independentWorkspace
          ? await client.rpc('get_independent_coach_students')
          : <dynamic>[];
      final independentStudents = List<Map<String, dynamic>>.from(
        (independentRows as List).map((row) => Map<String, dynamic>.from(row as Map)),
      );
      if (scopedInstitutionIds.isEmpty) {
        if (mounted) setState(() {
          cloudCoachStudents = independentStudents;
          coachStudentsError = independentStudents.isEmpty
              ? 'Henüz öğrencin yok. Öğrenci davet kodunu paylaşarak bağlantı kurabilirsin.'
              : null;
        });
        return;
      }
      final links = await client.from('coach_students')
          .select('student_user_id,institution_id,assigned_at')
          .eq('coach_user_id', userId)
          .eq('status', 'active')
          .inFilter('institution_id', scopedInstitutionIds);
      final studentIds = (links as List).map((row) => row['student_user_id'] as String).toSet().toList();
      final profiles = studentIds.isEmpty ? <dynamic>[] :
          await client.from('profiles').select('id,display_name,exam_goal,target_note').inFilter('id', studentIds);
      final combined = <String, Map<String, dynamic>>{
        for (final row in profiles) (row['id'] ?? '').toString(): Map<String, dynamic>.from(row),
        for (final row in independentStudents) (row['student_id'] ?? '').toString(): {
          'id': row['student_id'], 'display_name': row['student_name'],
          'exam_goal': row['exam_goal'], 'target_note': row['target_note'], 'independent_link': true,
        },
      };
      combined.remove('');
      if (mounted) setState(() {
        cloudCoachStudents = combined.values.toList();
        coachStudentsError = cloudCoachStudents.isEmpty
            ? 'Henüz bu koça atanmış öğrenci bulunmuyor.'
            : null;
      });
    } on PostgrestException catch (e) {
      if (mounted) setState(() => coachStudentsError = 'Öğrenci listesi alınamadı: ${e.message}');
    } catch (_) {
      if (mounted) setState(() => coachStudentsError = 'Öğrenci listesi alınamadı. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => coachStudentsLoading = false);
    }
  }

  Future<void> _showIndependentCoachStudentReport(Map<String, dynamic> studentItem) async {
    final client = Supabase.instance.client;
    try {
      final response = await client.rpc('get_independent_coach_student_reports');
      final reports = List<Map<String, dynamic>>.from(
        (response as List).map((row) => Map<String, dynamic>.from(row as Map)),
      );
      final studentId = (studentItem['id'] ?? '').toString();
      final matches = reports.where((row) => row['student_id'].toString() == studentId).toList();
      if (!mounted) return;
      if (matches.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu öğrenci için aktif koç erişimi veya rapor kaydı bulunamadı.')));
        return;
      }
      final report = matches.first;
      final exams = List<Map<String, dynamic>>.from((report['exams'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
      final topics = List<Map<String, dynamic>>.from((report['topics'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
      final tasks = List<Map<String, dynamic>>.from((report['tasks'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
      final weeks = List<Map<String, dynamic>>.from((report['week_plan'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
      final focus = List<Map<String, dynamic>>.from((report['focus_sessions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
      final totalFocus = focus.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('${report['student_name'] ?? 'Öğrenci'} · Akademik rapor'),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(title: const Text('Sınav hedefi'), subtitle: Text((report['exam_goal'] ?? 'Belirtilmedi').toString())),
                if ((report['target_note'] as String?)?.isNotEmpty == true)
                  ListTile(title: const Text('Öğrenci hedefi'), subtitle: Text(report['target_note'] as String)),
                ListTile(title: const Text('Tüm denemelerde ders ve konu toplamı'), subtitle: Text(_formatCumulativeExamAnalysis(exams))),
                ListTile(title: const Text('Deneme ve konu analizleri'), subtitle: Text(exams.isEmpty ? 'Henüz deneme kaydı yok.' : exams.take(10).map(_formatExamReport).join('\\n\\n'))),
                ListTile(title: const Text('Konu ilerlemesi'), subtitle: Text(topics.isEmpty ? 'Henüz konu kaydı yok.' : topics.take(20).map((e) => '${e['subject']}: ${e['topic']} · %${e['percent'] ?? 0}').join('\n'))),
                ListTile(title: const Text('Çalışma görevleri'), subtitle: Text(tasks.isEmpty ? 'Görev kaydı yok.' : tasks.take(20).map((e) => '${e['title']} · ${e['subject']} · ${e['minutes']} dk · ${e['status'] ?? ''}').join('\n'))),
                ListTile(title: const Text('Haftalık program'), subtitle: Text(weeks.isEmpty ? 'Program kaydı yok.' : weeks.take(20).map((e) => '${e['day']} · ${e['subject']} · ${e['task']} · ${e['done'] == true ? 'Tamamlandı' : 'Bekliyor'}').join('\n'))),
                ListTile(title: const Text('Odak çalışmaları'), subtitle: Text(focus.isEmpty ? 'Odak kaydı yok.' : '${focus.length} oturum · toplam ${totalFocus} dakika')),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Öğrenci raporu açılamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci raporu alınamadı. Bağlantını kontrol et.')));
    }
  }

  Future<void> _loadInstitutionAdminData() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      setState(() => institutionError = 'Kurum yöneticisi hesabıyla giriş yapmalısın.');
      return;
    }
    setState(() { institutionLoading = true; institutionError = null; });
    try {
      final adminRows = await client.from('memberships')
          .select('institution_id')
          .eq('user_id', user.id)
          .eq('role', 'institution_admin')
          .eq('status', 'active');
      final institutionIds = (adminRows as List)
          .map((row) => row['institution_id'] as String).toSet().toList();
      if (institutionIds.isEmpty) {
        if (mounted) setState(() {
          adminInstitutionId = null;
          adminInstitutionName = '';
          institutionCoaches = [];
          institutionStudents = [];
          institutionParents = [];
          institutionAssignments = [];
          institutionInvites = [];
          institutionClasses = [];
          institutionError = 'Bu hesapta aktif kurum yöneticisi yetkisi bulunamadı.';
        });
        return;
      }
      final requestedInstitutionId = widget.initialInstitutionId;
      final institutionId = requestedInstitutionId != null &&
              institutionIds.contains(requestedInstitutionId)
          ? requestedInstitutionId
          : institutionIds.first;
      final institutionRows = await client.from('institutions')
          .select('id,name').eq('id', institutionId).limit(1);
      final memberRows = await client.from('memberships')
          .select('user_id,role,status')
          .eq('institution_id', institutionId)
          .eq('status', 'active');
      final members = List<Map<String, dynamic>>.from(memberRows);
      final coachIds = members.where((row) => row['role'] == 'coach')
          .map((row) => row['user_id'] as String).toSet().toList();
      final studentIds = members.where((row) => row['role'] == 'student')
          .map((row) => row['user_id'] as String).toSet().toList();
      final parentIds = members.where((row) => row['role'] == 'parent')
          .map((row) => row['user_id'] as String).toSet().toList();
      final profileIds = {...coachIds, ...studentIds, ...parentIds}.toList();
      final profiles = profileIds.isEmpty ? <dynamic>[] : await client
          .from('profiles').select('id,display_name,exam_goal,target_note')
          .inFilter('id', profileIds);
      final profileMap = {for (final row in profiles) row['id'] as String: Map<String, dynamic>.from(row)};
      final coaches = coachIds.map((id) => profileMap[id] ?? {'id': id, 'display_name': 'İsimsiz koç'}).toList();
      final students = studentIds.map((id) => profileMap[id] ?? {'id': id, 'display_name': 'İsimsiz öğrenci'}).toList();
      final parents = parentIds.map((id) => profileMap[id] ?? {'id': id, 'display_name': 'İsimsiz veli'}).toList();
      final assignments = await client.from('coach_students')
          .select('id,coach_user_id,student_user_id,status,assigned_at')
          .eq('institution_id', institutionId).eq('status', 'active');
      final inviteRows = await client.rpc('get_institution_invites', params: {'p_institution_id': institutionId});
      final classRows = await client.from('institution_classes')
          .select('id,name,grade_level,section,academic_year,status,created_at')
          .eq('institution_id', institutionId)
          .order('academic_year', ascending: false)
          .order('grade_level')
          .order('section');
      final classMemberRows = await client.from('institution_class_members')
          .select('class_id,user_id,role')
          .eq('institution_id', institutionId);
      final classMembers = List<Map<String, dynamic>>.from(classMemberRows);
      final classes = List<Map<String, dynamic>>.from(classRows).map((item) {
        final members = classMembers.where((member) => member['class_id'] == item['id']).toList();
        return {
          ...Map<String, dynamic>.from(item),
          'student_count': members.where((m) => m['role'] == 'student').length,
          'coach_count': members.where((m) => m['role'] == 'coach').length,
        };
      }).toList();
      if (mounted) setState(() {
        adminInstitutionId = institutionId;
        adminInstitutionName = (institutionRows as List).isEmpty ? 'Kurum' : institutionRows.first['name'] as String;
        institutionCoaches = coaches;
        institutionStudents = students;
        institutionParents = parents;
        institutionAssignments = List<Map<String, dynamic>>.from(assignments);
        institutionInvites = List<Map<String, dynamic>>.from(inviteRows as List);
        institutionClasses = classes;
        institutionError = null;
      });
    } on PostgrestException catch (e) {
      if (mounted) setState(() => institutionError = 'Kurum verileri alınamadı: ${e.message}');
    } catch (_) {
      if (mounted) setState(() => institutionError = 'Kurum verileri alınamadı. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => institutionLoading = false);
    }
  }

  String _normalizeExcelHeader(String value) {
    return value.toLowerCase().trim()
      .replaceAll('ı', 'i').replaceAll('İ', 'i')
      .replaceAll('ş', 's').replaceAll('ğ', 'g')
      .replaceAll('ü', 'u').replaceAll('ö', 'o')
      .replaceAll('ç', 'c').replaceAll(RegExp(r'[^a-z0-9]'), '');
  }

  Future<void> _pickAndPreviewStudentExcel() async {
    if (adminInstitutionId == null || _studentExcelLoading) return;
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['xlsx'], withData: true);
      if (picked == null || picked.files.isEmpty) return;
      final bytes = picked.files.single.bytes;
      if (bytes == null) throw Exception('Excel dosyası okunamadı.');
      final book = Excel.decodeBytes(bytes);
      if (book.tables.isEmpty) throw Exception('Excel sayfası bulunamadı.');
      final sheet = book.tables.values.first;
      if (sheet.rows.length < 2) throw Exception('Başlık ve öğrenci satırları gerekli.');
      final headers = sheet.rows.first.map((c) => _normalizeExcelHeader(c?.value?.toString() ?? '')).toList();
      final nameIndex = headers.indexWhere((h) => ['adisoyadi','adsoyad','ogrenciadi','name'].contains(h));
      final emailIndex = headers.indexWhere((h) => ['eposta','email','mail'].contains(h));
      if (nameIndex < 0 || emailIndex < 0) throw Exception('AD SOYAD ve E-POSTA sütunlarını ekleyin.');
      final rows = <Map<String, dynamic>>[];
      final seen = <String>{};
      for (var i = 1; i < sheet.rows.length; i++) {
        final row = sheet.rows[i];
        final name = nameIndex < row.length ? (row[nameIndex]?.value?.toString().trim() ?? '') : '';
        final email = (emailIndex < row.length ? (row[emailIndex]?.value?.toString().trim().toLowerCase() ?? '') : '');
        if (name.isEmpty && email.isEmpty) continue;
        String? error;
        if (name.length < 2 || name.length > 160) {
          error = 'Ad soyad geçersiz';
        } else if (!email.contains('@') || !email.split('@').last.contains('.')) {
          error = 'E-posta geçersiz';
        } else if (!seen.add(email)) {
          error = 'Dosyada tekrar ediyor';
        }
        rows.add({'display_name': name, 'email': email, 'error': error});
      }
      if (rows.isEmpty) throw Exception('Öğrenci kaydı bulunamadı.');
      if (rows.length > 100) throw Exception('Tek seferde en fazla 100 öğrenci aktarılabilir.');
      if (!mounted) return;
      setState(() { _studentExcelRows = rows; });
      final valid = rows.where((r) => r['error'] == null).length;
      String? selectedClassId;
      final proceed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refreshDialog) => AlertDialog(
          title: const Text('Excel aktarım ön izlemesi'),
          content: SizedBox(width: 480, child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(valid.toString() + ' geçerli / ' + rows.length.toString() + ' toplam satır'),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: selectedClassId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Sınıf / şube (isteğe bağlı)'),
                items: [
                  const DropdownMenuItem<String>(value: '', child: Text('Sınıf atama')),
                  ...institutionClasses.map((item) => DropdownMenuItem<String>(
                    value: item['id'].toString(),
                    child: Text(item['name']?.toString() ?? 'Sınıf'),
                  )),
                ],
                onChanged: (value) => refreshDialog(() => selectedClassId = value),
              ),
              const SizedBox(height: 8),
              ...rows.take(25).map((r) => ListTile(
                dense: true,
                leading: Icon(r['error'] == null ? Icons.check_circle_outline : Icons.error_outline,
                  color: r['error'] == null ? Colors.green : Colors.red),
                title: Text(r['display_name'].toString()),
                subtitle: Text(r['error']?.toString() ?? r['email'].toString()),
              )),
              if (rows.length > 25) Text('İlk 25 satır gösteriliyor. Toplam: ' + rows.length.toString()),
              const Text('Davet kodları 7 gün geçerlidir ve yalnızca belirtilen e-posta hesabıyla kullanılabilir.'),
            ],
          ))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: valid == 0 ? null : () => Navigator.pop(dialogContext, true),
              child: Text(valid.toString() + ' öğrenciyi davet et')),
          ],
        ),
      ));
      if (proceed == true) await _submitStudentExcelInvites(
        selectedClassId == null || selectedClassId!.isEmpty ? null : selectedClassId);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Excel dosyası açılamadı: ' + e.toString())));
    }
  }

  Future<void> _addSingleInstitutionStudent() async {
    if (adminInstitutionId == null || _studentExcelLoading) return;
    final name = TextEditingController();
    final email = TextEditingController();
    String? selectedClassId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) => AlertDialog(
          title: const Text('Tek öğrenci ekle'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  textCapitalization: TextCapitalization.words,
                  maxLength: 160,
                  decoration: const InputDecoration(labelText: 'Öğrencinin adı soyadı'),
                ),
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'E-posta adresi'),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: selectedClassId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Sınıf / şube (isteğe bağlı)'),
                  items: [
                    const DropdownMenuItem<String>(value: '', child: Text('Sınıf atama')),
                    ...institutionClasses.map((item) => DropdownMenuItem<String>(
                      value: item['id'].toString(),
                      child: Text(item['name']?.toString() ?? 'Sınıf'),
                    )),
                  ],
                  onChanged: (value) => refreshDialog(() => selectedClassId = value),
                ),
                const SizedBox(height: 8),
                const Text('Öğrenciye özel davet kodu oluşturulur. Kod 7 gün geçerlidir ve yalnızca girilen e-posta hesabıyla kullanılabilir.'),
              ],
            )),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
            FilledButton(
              onPressed: name.text.trim().length < 2 ||
                  !RegExp(r'^[^\\s@]+@[^\\s@]+\\.[^\\s@]+
    if (adminInstitutionId == null) return;
    final rows = _studentExcelRows.where((r) => r['error'] == null).map((r) => {
      'email': r['email'], 'display_name': r['display_name'],
      if (classId != null) 'class_id': classId,
    }).toList();
    setState(() => _studentExcelLoading = true);
    try {
      final response = await Supabase.instance.client.rpc(
        'create_institution_student_invites',
        params: {'p_institution_id': adminInstitutionId, 'p_invites': rows});
      final results = List<Map<String, dynamic>>.from(response['results'] as List);
      if (!mounted) return;
      final codes = results.where((r) => r['status'] == 'created').map((r) =>
        r['display_name'].toString() + ' (' + r['email'].toString() + '): ' + r['invite_code'].toString()).join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Öğrenci davet sonuçları'),
          content: SizedBox(width: 480, child: SingleChildScrollView(child: SelectableText(
            codes.isEmpty ? 'Yeni davet oluşturulmadı. Bekleyen davetler zaten mevcut olabilir.' : codes))),
          actions: [
            if (codes.isNotEmpty) TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: codes));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet listesi kopyalandı.')));
              },
              child: const Text('Tüm kodları kopyala')),
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
          ],
        ),
      );
      await _loadInstitutionAdminData();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Toplu aktarım yapılamadı: ' + e.message)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Aktarım hatası: ' + e.toString())));
    } finally {
      if (mounted) setState(() => _studentExcelLoading = false);
    }
  }

  Future<void> _createInstitutionClass() async {
    final name = TextEditingController();
    final grade = TextEditingController();
    final section = TextEditingController();
    final year = TextEditingController(text: '2026-2027');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yeni sınıf / şube oluştur'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 120, decoration: const InputDecoration(labelText: 'Sınıf adı', hintText: 'Örn. 12. Sınıf TYT')),
            Row(children: [
              Expanded(child: TextField(controller: grade, maxLength: 40, decoration: const InputDecoration(labelText: 'Kademe / sınıf', hintText: '12. Sınıf'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: section, maxLength: 40, decoration: const InputDecoration(labelText: 'Şube', hintText: 'A'))),
            ]),
            TextField(controller: year, maxLength: 20, decoration: const InputDecoration(labelText: 'Eğitim öğretim yılı')),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            if (name.text.trim().isEmpty || year.text.trim().length < 4 || adminInstitutionId == null) {
              ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('Sınıf adı ve eğitim öğretim yılı zorunludur.')));
              return;
            }
            try {
              await Supabase.instance.client.from('institution_classes').insert({
                'institution_id': adminInstitutionId,
                'name': name.text.trim(),
                'grade_level': grade.text.trim(),
                'section': section.text.trim(),
                'academic_year': year.text.trim(),
                'created_by': Supabase.instance.client.auth.currentUser!.id,
              });
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            } on PostgrestException catch (e) {
              if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.code == '23505' ? 'Bu eğitim yılı için aynı sınıf ve şube zaten var.' : e.message)));
            }
          }, child: const Text('Sınıfı oluştur')),
        ],
      ),
    );
    name.dispose(); grade.dispose(); section.dispose(); year.dispose();
    if (saved == true && mounted) {
      await _loadInstitutionAdminData();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sınıf oluşturuldu.')));
    }
  }

  Future<void> _manageInstitutionClassMembers(Map<String, dynamic> classItem) async {
    final classId = classItem['id'] as String;
    final institutionId = adminInstitutionId;
    if (institutionId == null) return;
    final existingRows = await Supabase.instance.client.from('institution_class_members')
        .select('id,user_id,role').eq('class_id', classId);
    final existing = List<Map<String, dynamic>>.from(existingRows);
    final selectedStudents = existing.where((e) => e['role'] == 'student').map((e) => e['user_id'] as String).toSet();
    final selectedCoaches = existing.where((e) => e['role'] == 'coach').map((e) => e['user_id'] as String).toSet();
    final initialStudents = Set<String>.from(selectedStudents);
    final initialCoaches = Set<String>.from(selectedCoaches);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
        title: Text('${classItem['name']} · Üyeleri yönet'),
        content: SizedBox(
          width: 480,
          height: 460,
          child: ListView(children: [
            const Text('ÖĞRENCİLER', style: TextStyle(fontWeight: FontWeight.w900, color: navy)),
            ...institutionStudents.map((student) {
              final id = student['id'] as String;
              return CheckboxListTile(
                dense: true, value: selectedStudents.contains(id),
                title: Text(student['display_name']?.toString().isNotEmpty == true ? student['display_name'].toString() : 'İsimsiz öğrenci'),
                onChanged: (value) => refresh(() { if (value == true) { selectedStudents.add(id); } else { selectedStudents.remove(id); } }),
              );
            }),
            const Divider(),
            const Text('KOÇLAR', style: TextStyle(fontWeight: FontWeight.w900, color: navy)),
            ...institutionCoaches.map((coach) {
              final id = coach['id'] as String;
              return CheckboxListTile(
                dense: true, value: selectedCoaches.contains(id),
                title: Text(coach['display_name']?.toString().isNotEmpty == true ? coach['display_name'].toString() : 'İsimsiz koç'),
                onChanged: (value) => refresh(() { if (value == true) { selectedCoaches.add(id); } else { selectedCoaches.remove(id); } }),
              );
            }),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            try {
              final client = Supabase.instance.client;
              final removed = existing.where((e) =>
                (e['role'] == 'student' && !selectedStudents.contains(e['user_id'])) ||
                (e['role'] == 'coach' && !selectedCoaches.contains(e['user_id'])));
              for (final row in removed) {
                await client.from('institution_class_members').delete().eq('id', row['id']);
              }
              final additions = <Map<String, dynamic>>[
                ...selectedStudents.difference(initialStudents).map((id) => {'class_id': classId, 'institution_id': institutionId, 'user_id': id, 'role': 'student'}),
                ...selectedCoaches.difference(initialCoaches).map((id) => {'class_id': classId, 'institution_id': institutionId, 'user_id': id, 'role': 'coach'}),
              ];
              if (additions.isNotEmpty) await client.from('institution_class_members').insert(additions);
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            } catch (error) {
              if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('Sınıf üyeleri kaydedilemedi: $error')));
            }
          }, child: const Text('Üyeleri kaydet')),
        ],
      )),
    );
    if (saved == true && mounted) await _loadInstitutionAdminData();
  }

  Future<void> _createInstitutionInvite() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce kurum yöneticisi hesabıyla giriş yapmalısın.')));
      return;
    }
    String role = 'student';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
        title: const Text('Kurum davet kodu oluştur'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Kod 7 gün geçerlidir ve yalnızca bir kişi tarafından kullanılabilir.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: role,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Üye türü'),
            items: const [
              DropdownMenuItem(value: 'student', child: Text('Öğrenci')),
              DropdownMenuItem(value: 'coach', child: Text('Koç')),
              DropdownMenuItem(value: 'parent', child: Text('Veli')),
            ],
            onChanged: (value) => refresh(() => role = value ?? 'student'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            try {
              if (adminInstitutionId == null) throw Exception('Önce kurum verilerini yükle.');
              final code = await Supabase.instance.client.rpc('create_institution_invite_for_workspace', params: {'p_institution_id': adminInstitutionId, 'p_role': role});
              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              await _loadInstitutionAdminData();
              await showDialog<void>(context: context, builder: (codeContext) => AlertDialog(
                title: const Text('Davet kodun hazır'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText(code.toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
                  const SizedBox(height: 10),
                  const Text('Bu kodu ilgili kişiye gönder. Kod 7 gün sonra sona erer ve tek kullanımlıktır.'),
                ]),
                actions: [
                  TextButton(onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code.toString()));
                    if (codeContext.mounted) Navigator.pop(codeContext);
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodu kopyalandı.')));
                  }, child: const Text('Kodu kopyala')),
                  TextButton(onPressed: () => Navigator.pop(codeContext), child: const Text('Kapat')),
                ],
              ));
            } on PostgrestException catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet kodu oluşturulamadı: ${e.message}')));
            }
          }, child: const Text('Kod oluştur')),
        ],
      )),
    );
  }


  Future<void> _revokeInstitutionInvite(Map<String, dynamic> invite) async {
    final institutionId = adminInstitutionId;
    if (institutionId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Daveti iptal et?'),
        content: const Text('Bu kod artık kullanılamayacak. İşlem geri alınamaz.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('İptal et')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Supabase.instance.client.rpc('revoke_institution_invite', params: {
        'p_institution_id': institutionId,
        'p_invite_id': invite['id'],
      });
      await _loadInstitutionAdminData();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet iptal edildi.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet iptal edilemedi: ${e.message}')));
    }
  }

  Future<void> _redeemInstitutionInvite() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodunu kullanmak için önce hesabına giriş yap.')));
      return;
    }
    final controller = TextEditingController();
    try {
      final code = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Kurum davet koduna katıl'),
        content: TextField(controller: controller, textCapitalization: TextCapitalization.characters, maxLength: 32, decoration: const InputDecoration(labelText: 'Davet kodu', hintText: 'Örn. A1B2C3D4E5F6')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Katıl')),
        ],
      ));
      if (code == null || code.isEmpty) return;
      final result = await Supabase.instance.client.rpc('redeem_institution_invite', params: {'p_code': code});
      final role = (result is Map ? result['role'] : null)?.toString() ?? 'member';
      await _syncProfileToCloud();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Kuruma başarıyla katıldın. Rolün: ${role == 'coach' ? 'Koç' : role == 'parent' ? 'Veli' : 'Öğrenci'}')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet kodu kullanılamadı: ${e.message}')));
    } finally {
      controller.dispose();
    }
  }


  Future<void> _showIndependentCoachConnections() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final result = await client.rpc('get_independent_student_coaches');
      final coaches = (result as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Koç bağlantılarım'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Onay verdiğin bağımsız koçlar burada görünür. İstediğin koçun erişimini istediğin zaman iptal edebilirsin.'),
                const SizedBox(height: 10),
                if (coaches.isEmpty)
                  const Text('Henüz bağlı bir koçun yok.', style: TextStyle(color: Colors.blueGrey)),
                ...coaches.map((coach) {
                  final coachId = coach['coach_id'].toString();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(child: Icon(Icons.workspace_premium_outlined)),
                    title: Text((coach['coach_name'] ?? 'Koç').toString()),
                    trailing: IconButton(
                      tooltip: 'Erişimi iptal et',
                      icon: const Icon(Icons.link_off, color: Colors.redAccent),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: dialogContext,
                          builder: (confirmContext) => AlertDialog(
                            title: const Text('Koç erişimini iptal et?'),
                            content: const Text('Bu koç artık çalışma bilgilerine erişemez. Daha sonra yeniden davet koduyla bağlanabilirsin.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('Vazgeç')),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                                onPressed: () => Navigator.pop(confirmContext, true),
                                child: const Text('Erişimi iptal et'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) return;
                        try {
                          await client.rpc('revoke_independent_coach_consent', params: {'p_coach_user_id': coachId});
                          if (!mounted) return;
                          Navigator.pop(dialogContext);
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç erişimi iptal edildi.')));
                          _showIndependentCoachConnections();
                        } on PostgrestException catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erişim iptal edilemedi: ${e.message}')));
                        }
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                _manageIndependentCoachLink();
              },
              icon: const Icon(Icons.add_link),
              label: const Text('Koç ekle'),
            ),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koç bağlantıları yüklenemedi: ${e.message}')));
    }
  }

  Future<void> _manageIndependentCoachLink() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    if (widget.initialRole == 'coach') {
      try {
        final code = await client.rpc('create_independent_coach_invite');
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Öğrenci davet kodun hazır'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Kodu öğrenciyle paylaş. Öğrenci kabul etmeden hesabına erişemezsin.'),
              const SizedBox(height: 14),
              SelectableText(code.toString(), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
              const SizedBox(height: 8),
              const Text('Kod 7 gün geçerlidir ve tek kullanımlıktır.'),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: code.toString())),
                icon: const Icon(Icons.copy), label: const Text('Kodu kopyala'),
              ),
            ],
          ),
        );
      } on PostgrestException catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet oluşturulamadı: ${e.message}')));
      }
      return;
    }

    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Koç davet kodu'),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.characters,
          maxLength: 12,
          decoration: const InputDecoration(labelText: '12 karakterli kod', hintText: 'Örn. A1B2C3D4E5F6'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim().toUpperCase()), child: const Text('Bağlan')),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.length != 12) return;
    try {
      await client.rpc('accept_independent_coach_invite', params: {'p_code': code});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç bağlantısı onaylandı.')));
        _showIndependentCoachConnections();
      }
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koç bağlantısı kurulamadı: ${e.message}')));
    }
  }

  Future<void> _showGuardianConnections() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final consents = await client.from('guardian_student_consents')
          .select('parent_user_id,created_at')
          .eq('student_user_id', user.id)
          .eq('status', 'active');
      final parentIds = (consents as List).map((row) => row['parent_user_id'].toString()).toList();
      final profiles = parentIds.isEmpty ? <dynamic>[] :
          await client.from('profiles').select('id,display_name').inFilter('id', parentIds);
      final names = {for (final p in profiles) p['id'].toString(): (p['display_name'] ?? 'Veli').toString()};
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Veli bağlantılarım'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Bağlantı verdiğin veliler burada görünür. Erişimi istediğin zaman iptal edebilirsin.'),
              const SizedBox(height: 10),
              if (parentIds.isEmpty) const Text('Henüz onaylı veli bağlantın yok.', style: TextStyle(color: Colors.blueGrey)),
              ...parentIds.map((parentId) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.family_restroom)),
                title: Text(names[parentId] ?? 'Veli hesabı'),
                trailing: IconButton(
                  tooltip: 'Erişimi iptal et',
                  icon: const Icon(Icons.link_off, color: Colors.redAccent),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: dialogContext,
                      builder: (confirmContext) => AlertDialog(
                        title: const Text('Veli erişimini iptal et?'),
                        content: const Text('Bu veli artık öğrenci bilgilerine erişemez.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('Vazgeç')),
                          FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: const Text('Erişimi iptal et')),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                    try {
                      await client.rpc('revoke_guardian_student_consent', params: {'p_parent_user_id': parentId});
                      if (!dialogContext.mounted) return;
                      Navigator.pop(dialogContext);
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli erişimi iptal edildi.')));
                      await _showGuardianConnections();
                    } on PostgrestException catch (e) {
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erişim iptal edilemedi: ${e.message}')));
                    }
                  },
                ),
              )),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(
              onPressed: () async {
                try {
                  final code = await client.rpc('create_guardian_link_invite');
                  if (!dialogContext.mounted) return;
                  Navigator.pop(dialogContext);
                  await showDialog<void>(
                    context: context,
                    builder: (codeContext) => AlertDialog(
                      title: const Text('Veli davet kodun hazır'),
                      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Kodu veli hesabında kullanmasını istediğin kişiyle paylaş. Onay verilmeden bilgiler paylaşılmaz.'),
                        const SizedBox(height: 14),
                        SelectableText(code.toString(), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
                        const SizedBox(height: 8),
                        const Text('Kod 7 gün geçerlidir ve tek kullanımlıktır.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
                      ]),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(codeContext), child: const Text('Kapat')),
                        FilledButton.icon(onPressed: () {
                          Clipboard.setData(ClipboardData(text: code.toString()));
                          Navigator.pop(codeContext);
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodu kopyalandı.')));
                        }, icon: const Icon(Icons.copy), label: const Text('Kodu kopyala')),
                      ],
                    ),
                  );
                } on PostgrestException catch (e) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet oluşturulamadı: ${e.message}')));
                }
              },
              icon: const Icon(Icons.add_link),
              label: const Text('Veli davet et'),
            ),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Veli bağlantıları alınamadı: ${e.message}')));
    }
  }

  Future<void> _manageGuardianLink() async {
    final client = supabaseConfigured ? Supabase.instance.client : null;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    if (widget.initialRole == 'student') {
      await _showGuardianConnections();
      return;
    }
    if (widget.initialRole == 'parent') {
      final controller = TextEditingController();
      final code = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Öğrenci davet kodunu gir'),
          content: TextField(controller: controller, autofocus: true, maxLength: 12, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: '12 karakterli davet kodu')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim().toUpperCase()), child: const Text('Bağlan')),
          ],
        ),
      );
      controller.dispose();
      if (code == null || code.length != 12) return;
      try {
        await client.rpc('accept_guardian_link_invite', params: {'p_code': code});
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci bağlantısı onaylandı. Öğrencinin paylaştığı bilgilere erişebilirsin.')));
        await _openParentReports();
      } on PostgrestException catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bağlantı kurulamadı: ${e.message}')));
      }
    }
  }

  Future<void> _openParentReports() async {
    final client = supabaseConfigured ? Supabase.instance.client : null;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli raporlarını görmek için veli hesabınla giriş yapmalısın.')));
      return;
    }
    try {
      final parentMembership = await client
          .from('memberships')
          .select('id')
          .eq('user_id', user.id)
          .eq('role', 'parent')
          .eq('status', 'active')
          .limit(1);
      final isIndependentParent = (parentMembership as List).isEmpty;
      final response = isIndependentParent
          ? await client.rpc('get_consented_student_reports')
          : await client.rpc('get_guardian_student_reports');
      final reports = List<Map<String, dynamic>>.from((response as List).map((row) => Map<String, dynamic>.from(row as Map)));
      if (!mounted) return;
      if (reports.isEmpty) {
        final emptyMessage = isIndependentParent
            ? 'Henüz onaylı öğrenci bağlantın yok. Öğrenciden veli davet kodu iste.'
            : 'Kurumunda henüz sana eşleştirilmiş öğrenci yok. Kurum yöneticisinden eşleştirme iste.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(emptyMessage)));
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Veli paneli · Öğrenci raporları'),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: reports.map((report) {
                final exams = List<Map<String, dynamic>>.from((report['exams'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final topics = List<Map<String, dynamic>>.from((report['topics'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final tasks = List<Map<String, dynamic>>.from((report['tasks'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final weeks = List<Map<String, dynamic>>.from((report['week_plan'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final focus = List<Map<String, dynamic>>.from((report['focus_sessions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final totalFocus = focus.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
                return Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.school_outlined, color: blue),
                    title: Text((report['student_name'] ?? 'Öğrenci').toString(), style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                    subtitle: Text('Hedef: ${report['exam_goal'] ?? 'Belirtilmedi'} · Deneme: ${exams.length} · Odak: ${totalFocus} dk'),
                    children: [
                      if ((report['target_note'] as String?)?.isNotEmpty == true)
                        ListTile(title: const Text('Öğrenci hedefi'), subtitle: Text(report['target_note'] as String)),
                ListTile(title: const Text('Tüm denemelerde ders ve konu toplamı'), subtitle: Text(_formatCumulativeExamAnalysis(exams))),
                ListTile(title: const Text('Deneme ve konu analizleri'), subtitle: Text(exams.isEmpty ? 'Henüz deneme kaydı yok.' : exams.take(5).map(_formatExamReport).join('\\n\\n'))),
                      ListTile(title: const Text('Konu ilerlemesi'), subtitle: Text(topics.isEmpty ? 'Henüz konu kaydı yok.' : topics.take(12).map((e) => '${e['subject']}: ${e['topic']} · %${e['percent'] ?? 0}').join('\n'))),
                      ListTile(title: const Text('Çalışma görevleri'), subtitle: Text(tasks.isEmpty ? 'Görev kaydı yok.' : tasks.take(10).map((e) => '${e['title']} · ${e['subject']} · ${e['minutes']} dk').join('\n'))),
                      ListTile(title: const Text('Haftalık program'), subtitle: Text(weeks.isEmpty ? 'Program kaydı yok.' : weeks.take(10).map((e) => '${e['day']} · ${e['subject']} · ${e['task']} · ${e['done'] == true ? 'Tamamlandı' : 'Bekliyor'}').join('\n'))),
                      ListTile(title: const Text('Odak çalışmaları'), subtitle: Text(focus.isEmpty ? 'Odak kaydı yok.' : '${focus.length} oturum · toplam ${totalFocus} dakika')),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Veli raporları açılamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli raporları alınamadı. Bağlantını kontrol et.')));
    }
  }

  Future<void> _assignGuardianStudent() async {
    if (adminInstitutionId == null || institutionParents.isEmpty || institutionStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşleştirme için kurumda en az bir veli ve bir öğrenci bulunmalı.')));
      return;
    }
    String? parentId = institutionParents.first['id'] as String?;
    String? studentId = institutionStudents.first['id'] as String?;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
        title: const Text('Veli-öğrenci eşleştir'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: parentId, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Veli'),
            items: institutionParents.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'Veli'),
            )).toList(),
            onChanged: (value) => refresh(() => parentId = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: studentId, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Öğrenci'),
            items: institutionStudents.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'Öğrenci'),
            )).toList(),
            onChanged: (value) => refresh(() => studentId = value),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            if (parentId == null || studentId == null) return;
            try {
              await Supabase.instance.client.from('guardian_student_links').upsert({
                'institution_id': adminInstitutionId,
                'parent_user_id': parentId,
                'student_user_id': studentId,
                'created_by': Supabase.instance.client.auth.currentUser!.id,
                'status': 'active',
              }, onConflict: 'institution_id,parent_user_id,student_user_id');
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              await _loadInstitutionAdminData();
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli ve öğrenci eşleştirildi.')));
            } on PostgrestException catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Eşleştirme yapılamadı: ${e.message}')));
            }
          }, child: const Text('Eşleştir')),
        ],
      )),
    );
  }

  Future<void> _assignInstitutionStudent() async {
    if (adminInstitutionId == null || institutionCoaches.isEmpty || institutionStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Atama için kurumda en az bir koç ve bir öğrenci bulunmalı.')));
      return;
    }
    String? selectedCoach = institutionCoaches.first['id'] as String?;
    String? selectedStudent = institutionStudents.first['id'] as String?;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Öğrenci koça ata'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: selectedCoach,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Koç'),
            items: institutionCoaches.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'İsimsiz koç'),
            )).toList(),
            onChanged: (value) => setDialogState(() => selectedCoach = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: selectedStudent,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Öğrenci'),
            items: institutionStudents.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'İsimsiz öğrenci'),
            )).toList(),
            onChanged: (value) => setDialogState(() => selectedStudent = value),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            if (selectedCoach == null || selectedStudent == null) return;
            try {
              await Supabase.instance.client.from('coach_students').upsert({
                'institution_id': adminInstitutionId,
                'coach_user_id': selectedCoach,
                'student_user_id': selectedStudent,
                'status': 'active',
              }, onConflict: 'institution_id,coach_user_id,student_user_id');
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              await _loadInstitutionAdminData();
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci koça atandı.')));
            } on PostgrestException catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Atama yapılamadı: ${e.message}')));
            }
          }, child: const Text('Atamayı kaydet')),
        ],
      )),
    );
  }

  Future<void> _endInstitutionAssignment(String assignmentId) async {
    try {
      await Supabase.instance.client.from('coach_students')
          .update({'status': 'ended', 'ended_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', assignmentId);
      await _loadInstitutionAdminData();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci-koç ataması sonlandırıldı.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Atama sonlandırılamadı: ${e.message}')));
    }
  }

  Future<void> _openCloudStudentDetail(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final studentId = studentRow['id'] as String?;
    if (studentId == null) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => const AlertDialog(
        content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Öğrenci verileri yükleniyor...'))]),
      ),
    );
    try {
      final client = Supabase.instance.client;
      final examRows = await client.from('exam_records').select('name,taken_at,correct,wrong,empty').eq('student_user_id', studentId).order('taken_at', ascending: false).limit(10);
      final topicRows = await client.from('topic_progress').select('subject,topic,percent,completed').eq('student_user_id', studentId).order('percent', ascending: true).limit(30);
      final taskRows = await client.from('study_tasks').select('id,title,subject,minutes,status,created_at').eq('student_user_id', studentId).eq('source', 'coach').order('created_at', ascending: false).limit(30);
      final weekPlanRows = await client.from('week_plan_entries').select('day,subject,task,minutes,done').eq('student_user_id', studentId);
      final noteRows = await client.from('student_notes').select('content,updated_at').eq('student_user_id', studentId).order('updated_at', ascending: false).limit(10);
      final focusRows = await client.from('focus_sessions').select('session_date,minutes').eq('student_user_id', studentId).order('session_date', ascending: false).limit(30);
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;
      final exams = List<Map<String, dynamic>>.from(examRows);
      final topics = List<Map<String, dynamic>>.from(topicRows);
      final tasks = List<Map<String, dynamic>>.from(taskRows);
      final weekPlans = List<Map<String, dynamic>>.from(weekPlanRows);
      final studentNotes = List<Map<String, dynamic>>.from(noteRows);
      final focusHistory = List<Map<String, dynamic>>.from(focusRows);
      final completedTasks = tasks.where((row) => row['status'] == 'completed').length;
      final completedWeekPlans = weekPlans.where((row) => row['done'] == true).length;
      final focusMinutes = focusHistory.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      final avgTopic = topics.isEmpty ? 0.0 : topics.fold<double>(0, (sum, row) => sum + ((row['percent'] as num?)?.toDouble() ?? 0)) / topics.length;
      final avgNet = exams.isEmpty ? 0.0 : exams.fold<double>(0, (sum, row) => sum + ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4) / exams.length;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text((studentRow['display_name'] as String?)?.isNotEmpty == true ? studentRow['display_name'] as String : 'Öğrenci detayları'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sınav hedefi: ${studentRow['exam_goal'] ?? 'Belirtilmedi'}', style: const TextStyle(color: Colors.blueGrey)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _metricCard('Deneme', '${exams.length}', Icons.assignment_outlined),
                  _metricCard('Ortalama net', avgNet.toStringAsFixed(1), Icons.trending_up),
                  _metricCard('Konu ortalaması', '${avgTopic.toStringAsFixed(0)}%', Icons.menu_book_outlined),
                  _metricCard('Görev', '$completedTasks/${tasks.length}', Icons.task_alt),
                  _metricCard('Haftalık plan', '$completedWeekPlans/${weekPlans.length}', Icons.calendar_month),
                  _metricCard('Odak süresi', '${(focusMinutes / 60).toStringAsFixed(1)} sa', Icons.timer_outlined),
                ]),
                const Divider(height: 24),
                const Text('Son denemeler', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (exams.isEmpty) const Text('Henüz deneme kaydı bulunmuyor.') else ...exams.map((row) {
                  final net = ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(row['name'] as String? ?? 'Deneme'),
                    subtitle: Text('${(row['taken_at'] as String?)?.substring(0, 10) ?? ''} • D: ${row['correct'] ?? 0} Y: ${row['wrong'] ?? 0} B: ${row['empty'] ?? 0}'),
                    trailing: Text(net.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w800, color: blue)),
                  );
                }),
                const Divider(height: 24),
                const Text('Geliştirilmesi gereken konular', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (topics.isEmpty) const Text('Henüz konu ilerlemesi bulunmuyor.') else ...topics.take(10).map((row) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [Expanded(child: Text('${row['subject'] ?? ''} • ${row['topic'] ?? ''}')), Text('${row['percent'] ?? 0}%')]),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(value: (((row['percent'] as num?)?.toDouble() ?? 0) / 100).clamp(0.0, 1.0)),
                  ]),
                )),
                const Divider(height: 24),
                const Text('Haftalık çalışma planı', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (weekPlans.isEmpty) const Text('Henüz haftalık plan kaydı bulunmuyor.') else ...weekPlans.take(14).map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(row['done'] == true ? Icons.check_circle : Icons.radio_button_unchecked, color: row['done'] == true ? Colors.green : blue),
                  title: Text(row['task'] as String? ?? 'Çalışma görevi'),
                  subtitle: Text('${row['day'] ?? ''} • ${row['subject'] ?? 'Genel'} • ${row['minutes'] ?? 0} dk'),
                )),
                const Divider(height: 24),
                const Text('Son öğrenci notları', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (studentNotes.isEmpty) const Text('Henüz öğrenci notu bulunmuyor.') else ...studentNotes.map((row) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text('• ${row['content'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                )),
                const Divider(height: 24),
                const Text('Son odak oturumları', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (focusHistory.isEmpty) const Text('Henüz odak oturumu bulunmuyor.') else ...focusHistory.take(8).map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined, color: blue),
                  title: Text('${row['minutes'] ?? 0} dakika odak çalışması'),
                  subtitle: Text((row['session_date'] ?? '').toString()),
                )),
                const Divider(height: 24),
                const Text('Koç görevleri', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (tasks.isEmpty) const Text('Henüz koç görevi atanmamış.') else ...tasks.map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(row['status'] == 'completed' ? Icons.check_circle : Icons.pending_actions, color: row['status'] == 'completed' ? Colors.green : blue),
                  title: Text(row['title'] as String? ?? 'Görev'),
                  subtitle: Text('${row['subject'] ?? 'Genel'} • ${row['minutes'] ?? 0} dk'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.comment_outlined, size: 20),
                        tooltip: 'Görev yorumları',
                        onPressed: row['id'] == null ? null : () => _openCloudTaskComments(row['id'].toString()),
                      ),
                      Text(row['status'] == 'completed' ? 'Tamamlandı' : 'Bekliyor', style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                )),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Öğrenci detayları alınamadı: ${e.message}')));
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci detayları alınamadı.')));
      }
    }
  }

  Widget _metricCard(String label, String value, IconData icon) => Container(
    width: 112,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(14)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: blue, size: 18),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
      Text(label, style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
    ]),
  );

  Future<void> _sendCloudFeedback(Map<String, dynamic> studentRow) async {
    final feedback = TextEditingController();
    final nextAction = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Geri bildirim: ${studentRow['display_name'] ?? 'Öğrenci'}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: feedback, maxLines: 3, decoration: const InputDecoration(labelText: 'Koç değerlendirmesi')),
          TextField(controller: nextAction, maxLines: 2, decoration: const InputDecoration(labelText: 'Sonraki adım / öneri')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Gönder'))],
      ),
    );
    if (confirmed != true || !mounted) { feedback.dispose(); nextAction.dispose(); return; }
    if (feedback.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim metni boş olamaz.')));
      feedback.dispose(); nextAction.dispose(); return;
    }
    try {
      await Supabase.instance.client.from('coach_feedback').insert({
        'student_user_id': studentRow['id'],
        'coach_user_id': Supabase.instance.client.auth.currentUser!.id,
        'feedback': feedback.text.trim(),
        'next_action': nextAction.text.trim(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim öğrenciye gönderildi.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Geri bildirim gönderilemedi: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim gönderilemedi.')));
    }
    feedback.dispose(); nextAction.dispose();
  }

  Future<void> _loadCloudFeedbackForMe() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    try {
      final rows = await Supabase.instance.client.from('coach_feedback').select('feedback,next_action,created_at').eq('student_user_id', Supabase.instance.client.auth.currentUser!.id).order('created_at', ascending: false);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Koç geri bildirimlerim'),
          content: SizedBox(width: double.maxFinite, child: (rows as List).isEmpty
            ? const Text('Henüz koçundan geri bildirim gelmedi.')
            : ListView(shrinkWrap: true, children: (rows as List).map((row) => Card(
                child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(row['feedback'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if ((row['next_action'] as String?)?.isNotEmpty == true) ...[const SizedBox(height: 8), Text('Sonraki adım: ${row['next_action']}', style: const TextStyle(color: blue))],
                  const SizedBox(height: 6),
                  Text((row['created_at'] as String?)?.substring(0, 10) ?? '', style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
                ])),
              )).toList()),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Geri bildirimler alınamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirimler alınamadı.')));
    }
  }

  Future<void> _openCloudCoachChat(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final client = Supabase.instance.client;
    final studentId = studentRow['id']?.toString();
    final coachId = client.auth.currentUser!.id;
    if (studentId == null || studentId.isEmpty) return;
    try {
      final rows = await client.from('coaching_messages')
          .select('sender_user_id,body,created_at')
          .eq('student_user_id', studentId)
          .eq('coach_user_id', coachId)
          .order('created_at', ascending: true);
      final messages = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      final controller = TextEditingController();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text('Sohbet · ${studentRow['display_name'] ?? 'Öğrenci'}'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(children: [
                Expanded(
                  child: messages.isEmpty
                      ? const Center(child: Text('Henüz mesaj yok. İlk mesajı gönderin.', style: TextStyle(color: Colors.blueGrey)))
                      : ListView.builder(
                          itemCount: messages.length,
                          itemBuilder: (_, index) {
                            final message = messages[index];
                            final mine = message['sender_user_id'] == coachId;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 360),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: mine ? blue : const Color(0xFFEFF3F8),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  message['body'].toString(),
                                  style: TextStyle(color: mine ? Colors.white : navy),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Mesaj',
                    border: OutlineInputBorder(),
                  ),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () async {
                  final body = controller.text.trim();
                  if (body.isEmpty) return;
                  try {
                    await client.from('coaching_messages').insert({
                      'student_user_id': studentId,
                      'coach_user_id': coachId,
                      'sender_user_id': coachId,
                      'body': body,
                    });
                    controller.clear();
                    final sent = await client.from('coaching_messages')
                        .select('sender_user_id,body,created_at')
                        .eq('student_user_id', studentId)
                        .eq('coach_user_id', coachId)
                        .order('created_at', ascending: true);
                    setDialogState(() => messages
                      ..clear()
                      ..addAll(List<Map<String, dynamic>>.from(sent)));
                  } on PostgrestException catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Mesaj gönderilemedi: ${e.message}')));
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sohbet açılmadı: ${e.message}')));
    }
  }

  Future<void> _openCloudChatForMe() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    final client = Supabase.instance.client;
    final studentId = client.auth.currentUser!.id;
    try {
      final rows = await client.from('coaching_messages')
          .select('coach_user_id,sender_user_id,body,created_at')
          .eq('student_user_id', studentId)
          .order('created_at', ascending: true);
      final messages = List<Map<String, dynamic>>.from(rows);
      String? activeCoachId = messages.isEmpty
          ? null
          : messages.last['coach_user_id']?.toString();
      if (activeCoachId == null) {
        final links = await client.from('coach_students')
            .select('coach_user_id')
            .eq('student_user_id', studentId)
            .eq('status', 'active')
            .limit(1);
        if ((links as List).isNotEmpty) {
          activeCoachId = links.first['coach_user_id']?.toString();
        }
      }
      if (!mounted) return;
      final controller = TextEditingController();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Koçumla sohbet'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(children: [
                Expanded(
                  child: messages.isEmpty
                      ? const Center(child: Text('Henüz koçla mesajlaşmadınız.', style: TextStyle(color: Colors.blueGrey)))
                      : ListView.builder(
                          itemCount: messages.length,
                          itemBuilder: (_, index) {
                            final message = messages[index];
                            final mine = message['sender_user_id'] == studentId;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 360),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: mine ? blue : const Color(0xFFEFF3F8), borderRadius: BorderRadius.circular(12)),
                                child: Text(message['body'].toString(), style: TextStyle(color: mine ? Colors.white : navy)),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'Mesaj', border: OutlineInputBorder())),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () async {
                  final body = controller.text.trim();
                  if (body.isEmpty) return;
                  final coachId = activeCoachId;
                  if (coachId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mesaj göndermek için aktif bir koç ataması gerekir.')));
                    return;
                  }
                  try {
                    await client.from('coaching_messages').insert({
                      'student_user_id': studentId,
                      'coach_user_id': coachId,
                      'sender_user_id': studentId,
                      'body': body,
                    });
                    controller.clear();
                    final sent = await client.from('coaching_messages')
                        .select('coach_user_id,sender_user_id,body,created_at')
                        .eq('student_user_id', studentId)
                        .order('created_at', ascending: true);
                    setDialogState(() => messages
                      ..clear()
                      ..addAll(List<Map<String, dynamic>>.from(sent)));
                  } on PostgrestException catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Mesaj gönderilemedi: ${e.message}')));
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sohbet yüklenemedi: ${e.message}')));
    }
  }

  Future<void> _openCloudTaskComments(String taskId) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser!.id;
    try {
      final rows = await client.from('task_comments')
          .select('author_user_id,body,created_at')
          .eq('task_id', taskId)
          .order('created_at', ascending: true);
      final comments = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      final controller = TextEditingController();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Görev yorumları'),
            content: SizedBox(
              width: 520,
              height: 380,
              child: Column(children: [
                Expanded(
                  child: comments.isEmpty
                      ? const Center(child: Text('Henüz görev yorumu yok.', style: TextStyle(color: Colors.blueGrey)))
                      : ListView.builder(
                          itemCount: comments.length,
                          itemBuilder: (_, index) {
                            final comment = comments[index];
                            final mine = comment['author_user_id'] == userId;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 380),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: mine ? blue : const Color(0xFFEFF3F8), borderRadius: BorderRadius.circular(12)),
                                child: Text(comment['body'].toString(), style: TextStyle(color: mine ? Colors.white : navy)),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'Yorum', border: OutlineInputBorder())),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () async {
                  final body = controller.text.trim();
                  if (body.isEmpty) return;
                  try {
                    await client.from('task_comments').insert({
                      'task_id': taskId,
                      'author_user_id': userId,
                      'body': body,
                    });
                    controller.clear();
                    final sent = await client.from('task_comments')
                        .select('author_user_id,body,created_at')
                        .eq('task_id', taskId)
                        .order('created_at', ascending: true);
                    setDialogState(() => comments
                      ..clear()
                      ..addAll(List<Map<String, dynamic>>.from(sent)));
                  } on PostgrestException catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yorum gönderilemedi: ${e.message}')));
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Görev yorumları açılamadı: ${e.message}')));
    }
  }

  Future<void> _createSuggestedCoachPlan(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    try {
      final client = Supabase.instance.client;
      final rows = await client.from('topic_progress').select('subject,topic,percent,completed').eq('student_user_id', studentRow['id'] as String).eq('completed', false).order('percent', ascending: true).limit(3);
      final weakTopics = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      if (weakTopics.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan oluşturmak için öğrencinin eşitlenmiş, tamamlanmamış konu ilerlemesi bulunamadı.')));
        return;
      }
      final studentName = studentRow['display_name'] as String? ?? 'Öğrenci';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('$studentName için çalışma planı'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('En düşük ilerlemeli üç konu için 3 koç görevi oluşturulacak:'),
            const SizedBox(height: 10),
            ...weakTopics.map((row) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('• ${row['subject']} — ${row['topic']} (%${row['percent']})'))),
            const SizedBox(height: 8),
            const Text('Her görev 40 dakika olarak atanır. Öğrenci görevleri kendi ekranından görebilir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Planı oluştur'))],
        ),
      );
      if (confirmed != true || !mounted) return;
      final coachId = client.auth.currentUser!.id;
      final payload = weakTopics.map((row) => {
        'student_user_id': studentRow['id'],
        'title': '${row['topic']} tekrar ve soru çözümü',
        'subject': row['subject'] ?? 'Genel',
        'minutes': 40,
        'status': 'pending',
        'source': 'coach',
        'created_by_user_id': coachId,
      }).toList();
      await client.from('study_tasks').insert(payload);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${payload.length} görev $studentName için oluşturuldu.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Plan oluşturulamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan oluşturulamadı. Bağlantıyı kontrol et.')));
    }
  }
  Future<void> _showWeeklyStudentReport(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Haftalık rapor için koç hesabıyla giriş yapmalısın.')));
      return;
    }
    final since = DateTime.now().subtract(const Duration(days: 7)).toUtc().toIso8601String();
    try {
      final client = Supabase.instance.client;
      final studentId = studentRow['id'] as String;
      final results = await Future.wait([
        client.from('exam_records').select('name,taken_at,correct,wrong,empty').eq('student_user_id', studentId).gte('taken_at', since).order('taken_at', ascending: false),
        client.from('topic_progress').select('subject,topic,percent,completed').eq('student_user_id', studentId).order('percent', ascending: true).limit(5),
        client.from('study_tasks').select('title,subject,minutes,status,created_at').eq('student_user_id', studentId).eq('source', 'coach').gte('created_at', since).order('created_at', ascending: false),
      ]);
      if (!mounted) return;
      final examRows = List<Map<String, dynamic>>.from(results[0] as List);
      final topicRows = List<Map<String, dynamic>>.from(results[1] as List);
      final taskRows = List<Map<String, dynamic>>.from(results[2] as List);
      final doneTasks = taskRows.where((row) => row['status'] == 'completed').length;
      final totalMinutes = taskRows.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      final doneMinutes = taskRows.where((row) => row['status'] == 'completed').fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      final examNets = examRows.map((row) => ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4).toList();
      final averageNet = examNets.isEmpty ? 0.0 : examNets.reduce((a, b) => a + b) / examNets.length;
      final name = studentRow['display_name'] as String? ?? 'Öğrenci';
      final report = [
        'KOCIO | 7 GÜNLÜK ÖĞRENCİ GELİŞİM RAPORU',
        'Öğrenci: $name',
        'Rapor tarihi: ${DateTime.now().toLocal().toString().substring(0, 10)}',
        '',
        'DENEME PERFORMANSI',
        'Son 7 gündeki deneme sayısı: ${examRows.length}',
        'Denemelerin ortalama neti: ${averageNet.toStringAsFixed(2)}',
        if (examRows.isNotEmpty) ...examRows.map((row) {
          final net = ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4;
          return '- ${row["name"] ?? "Deneme"} · ${net.toStringAsFixed(2)} net · ${row["taken_at"] ?? ""}';
        }),
        '',
        'KONU DURUMU · EN DÜŞÜK 5 İLERLEME',
        if (topicRows.isEmpty) 'Konu ilerlemesi kaydı bulunmuyor.'
        else ...topicRows.map((row) => '- ${row["subject"] ?? "Ders"} / ${row["topic"] ?? "Konu"}: %${row["percent"] ?? 0}${row["completed"] == true ? " · Tamamlandı" : ""}'),
        '',
        'SON 7 GÜNDE ATANAN KOÇ GÖREVLERİ',
        'Tamamlanan: $doneTasks / ${taskRows.length}',
        'Tamamlanan süre: $doneMinutes / $totalMinutes dakika',
        if (taskRows.isEmpty) 'Bu hafta koç görevi kaydı bulunmuyor.'
        else ...taskRows.map((row) => '- [${row["status"] == "completed" ? "TAMAMLANDI" : "BEKLİYOR"}] ${row["title"] ?? "Görev"} · ${row["subject"] ?? "Genel"} · ${row["minutes"] ?? 0} dk'),
        '',
        'Not: Rapor, Supabase üzerinde bulunan ve erişim izni olan öğrenci kayıtlarından oluşturulmuştur. Konu listesi en düşük ilerlemeli 5 kaydı gösterir.',
      ].join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Haftalık rapor · $name'),
          content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: SelectableText(report))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Haftalık rapor kopyalandı.')));
            }, icon: const Icon(Icons.copy), label: const Text('Raporu kopyala')),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Haftalık rapor alınamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Haftalık rapor oluşturulamadı. Bağlantıyı kontrol et.')));
    }
  }

  Future<void> _assignCloudTask(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final title = TextEditingController();
    final subject = TextEditingController(text: 'Genel');
    final minutes = TextEditingController(text: '30');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Görev ata: ${studentRow['display_name'] ?? 'Öğrenci'}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Görev / konu'), autofocus: true),
          TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')),
          TextField(controller: minutes, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Süre (dakika)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Görevi ata')),
        ],
      ),
    );
    if (confirmed != true || !mounted) { title.dispose(); subject.dispose(); minutes.dispose(); return; }
    final duration = int.tryParse(minutes.text.trim());
    if (title.text.trim().isEmpty || duration == null || duration < 1 || duration > 1440) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev adı ve 1–1440 dakika arasında geçerli süre gir.')));
      title.dispose(); subject.dispose(); minutes.dispose();
      return;
    }
    try {
      await Supabase.instance.client.from('study_tasks').insert({
        'student_user_id': studentRow['id'],
        'title': title.text.trim(),
        'subject': subject.text.trim().isEmpty ? 'Genel' : subject.text.trim(),
        'minutes': duration,
        'status': 'pending',
        'source': 'coach',
        'created_by_user_id': Supabase.instance.client.auth.currentUser!.id,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev öğrenciye atandı.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Görev atanamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev atanamadı. Daha sonra tekrar dene.')));
    }
    title.dispose(); subject.dispose(); minutes.dispose();
  }

  Future<void> _loadStudentCloudTasks() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    try {
      final rows = await Supabase.instance.client.from('study_tasks').select('id,title,subject,minutes,status,created_at').eq('student_user_id', Supabase.instance.client.auth.currentUser!.id).eq('source', 'coach').order('created_at', ascending: false);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Koç görevlerim'),
          content: SizedBox(width: double.maxFinite, child: (rows as List).isEmpty
            ? const Text('Henüz koç tarafından atanmış görev bulunmuyor.')
            : ListView(shrinkWrap: true, children: (rows as List).map((row) {
                final done = row['status'] == 'completed';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(done ? Icons.check_circle : Icons.assignment_outlined, color: done ? Colors.green : blue),
                  title: Text(row['title'] as String),
                  subtitle: Text('${row['subject']} • ${row['minutes']} dk • ${done ? 'Tamamlandı' : 'Bekliyor'}'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.comment_outlined),
                        tooltip: 'Görev yorumları',
                        onPressed: () => _openCloudTaskComments(row['id'].toString()),
                      ),
                      if (!done)
                        IconButton(icon: const Icon(Icons.check_circle_outline), tooltip: 'Tamamlandı işaretle', onPressed: () async {
                          try {
                            await Supabase.instance.client.from('study_tasks').update({'status': 'completed'}).eq('id', row['id']).eq('student_user_id', Supabase.instance.client.auth.currentUser!.id);
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (mounted) _loadStudentCloudTasks();
                          } catch (_) {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev güncellenemedi.')));
                          }
                        }),
                    ],
                  ),
                );
              }).toList()),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koç görevleri alınamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç görevleri alınamadı.')));
    }
  }

  Widget _institutionMemberGroup(String title, List<Map<String, dynamic>> members, IconData icon) {
    return ExpansionTile(
      leading: Icon(icon, color: blue, size: 20),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      trailing: Chip(label: Text('${members.length}')),
      children: members.isEmpty
          ? [const ListTile(dense: true, title: Text('Bu rolde henüz aktif üye yok.', style: TextStyle(color: Colors.blueGrey)))]
          : members.map((member) {
              final name = (member['display_name'] ?? '').toString().trim();
              return ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: const Color(0xFFEAF2FF),
                  child: Icon(icon, size: 17, color: blue),
                ),
                title: Text(name.isEmpty ? 'İsimsiz üye' : name),
                subtitle: Text('Üye hesabı'),
              );
            }).toList(),
    );
  }

  Widget _coachPreview() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (widget.initialRole == 'coach') ...[
        Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy, blue]), borderRadius: BorderRadius.circular(24)), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.supervisor_account, color: Colors.white, size: 32),
          SizedBox(height: 12),
          Text('KOCIO KOÇ PANELİ', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
          SizedBox(height: 5),
          Text('Öğrenci takibi ve akademik yönlendirme çalışma alanı', style: TextStyle(color: Colors.white70)),
        ])),
        const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Canlı koç bağlantısı', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
        const SizedBox(height: 6),
        const Text('Kurum yöneticisi tarafından hesabına atanmış öğrencileri güvenli biçimde getir.'),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: coachStudentsLoading ? null : _loadCoachStudents, icon: coachStudentsLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.cloud_download_outlined), label: Text(coachStudentsLoading ? 'Yükleniyor...' : 'Öğrencilerimi getir')),
        if (coachStudentsError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(coachStudentsError!, style: const TextStyle(color: Colors.blueGrey))),
        if (cloudCoachStudents.isNotEmpty) ...[
          const Divider(height: 24),
          Text('${cloudCoachStudents.length} atanmış öğrenci', style: const TextStyle(fontWeight: FontWeight.w800)),
          ...cloudCoachStudents.map((item) => ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => _openCloudStudentDetail(item),
            leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
            title: Text((item['display_name'] as String?)?.isNotEmpty == true ? item['display_name'] as String : 'İsimsiz öğrenci'),
            subtitle: Text('${item['exam_goal'] ?? 'Sınav hedefi yok'} • ${item['target_note'] ?? 'Hedef belirtilmedi'}'),
            trailing: Wrap(children: [
              if (item['independent_link'] == true)
                IconButton(tooltip: 'Akademik rapor', icon: const Icon(Icons.assessment_outlined, color: blue), onPressed: () => _showIndependentCoachStudentReport(item)),
              IconButton(tooltip: 'Haftalık rapor', icon: const Icon(Icons.summarize_outlined, color: blue), onPressed: () => _showWeeklyStudentReport(item)),
              IconButton(tooltip: 'Çalışma planı oluştur', icon: const Icon(Icons.auto_awesome, color: blue), onPressed: () => _createSuggestedCoachPlan(item)),
              IconButton(tooltip: 'Geri bildirim gönder', icon: const Icon(Icons.rate_review_outlined, color: blue), onPressed: () => _sendCloudFeedback(item)),
              IconButton(tooltip: 'Görev ata', icon: const Icon(Icons.add_task, color: blue), onPressed: () => _assignCloudTask(item)),
              IconButton(tooltip: 'Öğrenciyle sohbet', icon: const Icon(Icons.chat_outlined, color: blue), onPressed: () => _openCloudCoachChat(item)),
            ]),
          )),
        ],
      ]))),
      ],
      if (widget.initialRole == 'institution_admin') ...[
      const SizedBox(height: 14),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.admin_panel_settings_outlined, color: blue),
            SizedBox(width: 8),
            Expanded(child: Text('Kurum yöneticisi paneli', style: TextStyle(fontWeight: FontWeight.w800, color: navy))),
          ]),
          const SizedBox(height: 6),
          const Text('Kurum üyelerini görüntüle, öğrencileri koçlara ata ve mevcut atamaları yönet.'),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: institutionLoading ? null : _loadInstitutionAdminData,
            icon: institutionLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.sync),
            label: Text(institutionLoading ? 'Kurum yükleniyor...' : 'Kurum verilerini getir'),
          )),
          if (institutionError != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(institutionError!, style: const TextStyle(color: Colors.blueGrey)),
          ),
          if (adminInstitutionId != null) ...[
            const Divider(height: 22),
            Text(adminInstitutionName, style: const TextStyle(fontWeight: FontWeight.w900, color: navy, fontSize: 17)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(avatar: const Icon(Icons.supervisor_account, size: 16), label: Text('${institutionCoaches.length} koç')),
              Chip(avatar: const Icon(Icons.school_outlined, size: 16), label: Text('${institutionStudents.length} öğrenci')),
              Chip(avatar: const Icon(Icons.family_restroom, size: 16), label: Text('${institutionParents.length} veli')),
              Chip(avatar: const Icon(Icons.link, size: 16), label: Text('${institutionAssignments.length} aktif atama')),
            ]),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ExpansionTile(
                leading: const Icon(Icons.groups_outlined, color: blue),
                title: const Text('Kurum üyeleri', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${institutionCoaches.length + institutionStudents.length + institutionParents.length} aktif üye'),
                children: [
                  _institutionMemberGroup('Öğrenciler', institutionStudents, Icons.school_outlined),
                  _institutionMemberGroup('Koçlar', institutionCoaches, Icons.supervisor_account_outlined),
                  _institutionMemberGroup('Veliler', institutionParents, Icons.family_restroom_outlined),
                ],
              ),
            ),
            SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
              onPressed: _createInstitutionInvite,
              icon: const Icon(Icons.key_outlined),
              label: const Text('Üye davet kodu oluştur'),
            )),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _studentExcelLoading ? null : _addSingleInstitutionStudent,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Tek öğrenci ekle'),
            )),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _studentExcelLoading ? null : _pickAndPreviewStudentExcel,
              icon: _studentExcelLoading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.file_upload_outlined),
              label: Text(_studentExcelLoading ? 'Excel aktarılıyor...' : 'Excel’den toplu öğrenci aktar'),
            )),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Text('SINIF VE ŞUBE YÖNETİMİ', style: TextStyle(fontWeight: FontWeight.w900, color: navy, letterSpacing: .5))),
              TextButton.icon(onPressed: _createInstitutionClass, icon: const Icon(Icons.add), label: const Text('Sınıf ekle')),
            ]),
            if (institutionClasses.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('Henüz sınıf oluşturulmamış.', style: TextStyle(color: Colors.blueGrey)))
            else
              ...institutionClasses.map((classItem) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const CircleAvatar(backgroundColor: Color(0xFFEAF2FF), child: Icon(Icons.class_outlined, color: blue)),
                  title: Text(classItem['name']?.toString() ?? 'Sınıf', style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                  subtitle: Text('${classItem['grade_level'] ?? ''} ${classItem['section'] ?? ''} · ${classItem['academic_year']}\n${classItem['student_count']} öğrenci · ${classItem['coach_count']} koç'),
                  isThreeLine: true,
                  trailing: IconButton(tooltip: 'Sınıf üyelerini yönet', onPressed: () => _manageInstitutionClassMembers(classItem), icon: const Icon(Icons.group_add_outlined, color: blue)),
                ),
              )),
            const SizedBox(height: 8),

            const SizedBox(height: 14),
            const Text('Son davetler', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
            if (institutionInvites.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Henüz oluşturulmuş davet yok.', style: TextStyle(color: Colors.blueGrey)))
            else
              ...institutionInvites.take(8).map((invite) {
                final roleLabels = {'student': 'Öğrenci', 'coach': 'Koç', 'parent': 'Veli', 'institution_admin': 'Kurum yöneticisi'};
                final statusLabels = {'active': 'Aktif', 'redeemed': 'Kullanıldı', 'expired': 'Süresi doldu', 'revoked': 'İptal edildi'};
                final status = invite['status']?.toString() ?? 'active';
                final createdAt = DateTime.tryParse(invite['created_at']?.toString() ?? '')?.toLocal();
                final canRevoke = status == 'active';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.vpn_key_outlined, color: blue),
                  title: Text('${roleLabels[invite['role']] ?? invite['role']} daveti'),
                  subtitle: Text('${statusLabels[status] ?? status} • ${createdAt == null ? 'Tarih yok' : '${createdAt.day}.${createdAt.month}.${createdAt.year}'}'),
                  trailing: canRevoke ? IconButton(
                    tooltip: 'Daveti iptal et',
                    icon: const Icon(Icons.block_outlined, color: Colors.redAccent),
                    onPressed: () => _revokeInstitutionInvite(invite),
                  ) : null,
                );
              }),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _assignGuardianStudent,
              icon: const Icon(Icons.family_restroom),
              label: const Text('Veli-öğrenci eşleştir'),
            )),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _assignInstitutionStudent,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Öğrenciyi koça ata'),
            )),
            if (institutionAssignments.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Aktif öğrenci-koç eşleşmeleri', style: TextStyle(fontWeight: FontWeight.w800)),
              ...institutionAssignments.map((assignment) {
                final coachMatches = institutionCoaches.where((row) => row['id'] == assignment['coach_user_id']).toList();
                final studentMatches = institutionStudents.where((row) => row['id'] == assignment['student_user_id']).toList();
                final coachName = coachMatches.isEmpty ? 'Koç' : (coachMatches.first['display_name'] as String? ?? 'Koç');
                final studentName = studentMatches.isEmpty ? 'Öğrenci' : (studentMatches.first['display_name'] as String? ?? 'Öğrenci');
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link, color: blue),
                  title: Text(studentName),
                  subtitle: Text('Koç: $coachName'),
                  trailing: IconButton(
                    tooltip: 'Atamayı sonlandır',
                    icon: const Icon(Icons.link_off, color: Colors.redAccent),
                    onPressed: () => _endInstitutionAssignment(assignment['id'] as String),
                  ),
                );
              }),
            ],
          ],
        ],
      ))),
      ],
      if (widget.initialRole == 'coach') ...[
      _sectionTitle('Öğrenci kartı taslağı'),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(student, style: const TextStyle(fontWeight: FontWeight.w900, color: navy, fontSize: 18)),
        Text(examGoal, style: const TextStyle(color: Colors.blueGrey)),
        const Divider(height: 24),
        _profileLine(Icons.badge_outlined, 'Yerel kayıt kodu', studentId),
        _profileLine(Icons.account_balance_outlined, 'Kurum', institutionName.isEmpty ? 'Belirtilmedi' : institutionName),
        _profileLine(Icons.person_pin_outlined, 'Sorumlu koç', coachName.isEmpty ? 'Atanmadı' : coachName),
        _profileLine(Icons.flag_outlined, 'Hedef', targetNote),
        const Divider(height: 24),
        Text('Günlük görev: ' + completed.toString() + '/' + tasks.length.toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
        Text('Konu ilerlemesi: %' + averageTopicProgress.round().toString()),
        Text('Son deneme ortalaması: ' + averageRecentNet.toStringAsFixed(2) + ' net'),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: studentId));
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Yerel öğrenci kodu kopyalandı.')));
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Kodu kopyala'),
          )),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(
            onPressed: _copyProgressReport,
            icon: const Icon(Icons.description_outlined, size: 18),
            label: const Text('Raporu kopyala'),
          )),
        ]),
      ]))),
      _sectionTitle('Koç takip akışı'),
      Card(child: Column(children: [
        _coachStep(Icons.person_search_outlined, '1', 'Öğrenciyi tanı', 'Hedef sınavı, kurum bilgisi ve öğrenci kodunu doğrula.'),
        const Divider(height: 1, indent: 52),
        _coachStep(Icons.analytics_outlined, '2', 'Gelişimi değerlendir', 'Deneme sonuçlarını, konu ilerlemesini ve görev devamlılığını incele.'),
        const Divider(height: 1, indent: 52),
        _coachStep(Icons.assignment_add, '3', 'Görev ve hedef belirle', 'Öğrenciye haftalık, ölçülebilir çalışma adımları ata.'),
        const Divider(height: 1, indent: 52),
        _coachStep(Icons.fact_check_outlined, '4', 'Takip görüşmesi yap', 'Tamamlanan işleri ve yeni ihtiyaçları sonraki görüşmede değerlendir.'),
      ])),
      Card(child: ListTile(leading: const Icon(Icons.assignment_outlined, color: blue), title: const Text('Görev yönetimi'), subtitle: Text(coachAssignments.length.toString() + ' yerel görev kaydı · Ortak koç ataması henüz etkin değil'))),
      Card(child: ListTile(leading: const Icon(Icons.analytics_outlined, color: blue), title: const Text('Koçun göreceği gelişim özeti'), subtitle: Text('Bekleyen günlük görev: ' + pendingTasks.toString() + ' · Haftalık program: ' + weekPlan.length.toString() + ' kayıt'))),
      ],
    ],
  );

  Widget _coachStep(IconData icon, String number, String title, String detail) => ListTile(
    leading: CircleAvatar(
      backgroundColor: const Color(0xFFEAF2FF),
      child: Text(number, style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
    ),
    title: Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
    subtitle: Text(detail),
    trailing: Icon(icon, color: blue, size: 20),
  );

  Widget _profileLine(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Icon(icon, size: 18, color: blue),
      const SizedBox(width: 9),
      SizedBox(width: 104, child: Text(label, style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
      Expanded(child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: TextStyle(
          color: navy,
          fontWeight: FontWeight.w700,
          fontSize: label == 'Yerel kayıt kodu' ? 12 : 14,
          fontFeatures: label == 'Yerel kayıt kodu' ? const [FontFeature.tabularFigures()] : null,
        ),
      )),
    ]),
  );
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
      _stat(Icons.calendar_month, '$weeklyGoalHours saat', 'Haftalık hedef'),
      _stat(Icons.school_outlined, examGoal.isEmpty ? 'Seçilmedi' : examGoal, 'Hedef sınav'),
    ]),
    const SizedBox(height: 16),
    Card(child: ListTile(leading: const Icon(Icons.flag_outlined, color: blue), title: const Text('Kişisel hedefim'), subtitle: Text(targetNote), trailing: const Icon(Icons.edit_outlined), onTap: _editProfile)),
    _sectionTitle('Bugünün çalışma planı', onTap: () => setState(() => tab = 1)),
    ...tasks.take(3).map((t) => _taskTile(t)),
    const SizedBox(height: 12),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.insights_outlined, color: blue),
            SizedBox(width: 8),
            Text('KOCIO gelişim özeti', style: TextStyle(color: navy, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 10),
          if (weakestTopic == null)
            const Text('Konu takibindeki bütün başlıkları tamamladın. Yeni konular ekleyerek devam et.')
          else ...[
            Text('Öncelikli konu: ${weakestTopic!.topic}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${weakestTopic!.subject} · mevcut ilerleme %${weakestTopic!.percent}', style: const TextStyle(color: Colors.blueGrey)),
            const SizedBox(height: 8),
            const Text('Öneri: Bu konuya kısa bir tekrar ve ardından soru çözümü ayır.', style: TextStyle(color: navy)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _addPriorityTopicToToday,
                icon: const Icon(Icons.add_task),
                label: const Text('Bugünkü planıma ekle · 40 dk'),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Genel konu ilerlemesi', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
            Text('%${averageTopicProgress.round()}', style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 5),
          LinearProgressIndicator(value: averageTopicProgress / 100, minHeight: 7),
          if (exams.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Son ${exams.take(3).length} deneme ortalaması: ${averageRecentNet.toStringAsFixed(2)} net', style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
          ],
        ]),
      ),
    ),
    if (subjectTrends.isNotEmpty)
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.show_chart, color: blue), SizedBox(width: 8), Text('Ders bazlı gelişim trendi', style: TextStyle(color: navy, fontWeight: FontWeight.w900))]),
        const SizedBox(height: 6),
        const Text('Son iki denemede derslerin net başarı oranı değişimi', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
        const SizedBox(height: 8),
        ...subjectTrends.take(5).map((trend) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
          Expanded(child: Text(trend.subject, style: const TextStyle(fontWeight: FontWeight.w700, color: navy))),
          Text(trend.direction, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: trend.change < -0.005 ? Colors.red.shade700 : trend.change > 0.005 ? Colors.green.shade700 : Colors.blueGrey)),
          const SizedBox(width: 8),
          Text('${trend.percent > 0 ? '+' : ''}${trend.percent.toStringAsFixed(1)} puan', style: const TextStyle(fontWeight: FontWeight.w900, color: navy)),
        ]))),
        if (mostDecliningSubject != null) ...[
          const Divider(height: 18),
          Text('Plan önerisi: ${mostDecliningSubject!.subject} için tekrar ve soru çözümüne daha fazla zaman ayır.', style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
        ],
      ]))),
    if (weakestExamSubject != null)
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.priority_high, color: blue), SizedBox(width: 8), Text('Denemeden gelen ders önceliği', style: TextStyle(color: navy, fontWeight: FontWeight.w900))]),
        const SizedBox(height: 8),
        Text(weakestExamSubject!.subject, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
        Text('Son denemede ${weakestExamSubject!.net.toStringAsFixed(2)} net · D ${weakestExamSubject!.correct} / Y ${weakestExamSubject!.wrong} / B ${weakestExamSubject!.empty}', style: const TextStyle(color: Colors.blueGrey)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.tonalIcon(onPressed: _addWeakSubjectToToday, icon: const Icon(Icons.add_task), label: const Text('Bu dersi bugünkü plana ekle · 40 dk'))),
      ]))),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.support_agent, color: blue),
            SizedBox(width: 8),
            Text('KOCIO koç müdahale merkezi', style: TextStyle(color: navy, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Text(coachingIntervention, style: const TextStyle(color: navy, height: 1.35)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFF1F6FF), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('NEDEN BU ÖNERİ?', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
              const SizedBox(height: 4),
              Text(coachingImpact, style: const TextStyle(color: navy, fontSize: 12, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Chip(avatar: const Icon(Icons.pending_actions, size: 16), label: Text('$pendingTasks bekleyen günlük görev')),
            Chip(avatar: const Icon(Icons.calendar_month, size: 16), label: Text('$pendingWeekEntries haftalık görev')),
          ]),
          const SizedBox(height: 6),
          SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
            onPressed: pendingTasks >= 3 ? _openDailyRecovery : _addCoachingAction,
            icon: Icon(pendingTasks >= 3 ? Icons.checklist : Icons.playlist_add_check),
            label: Text(pendingTasks >= 3 ? 'Günlük görevleri önceliklendir' : 'Öneriyi bugünkü plana ekle · 35 dk'),
          )),
        ]),
      ),
    ),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.assignment_turned_in_outlined, color: blue),
            const SizedBox(width: 8),
            const Expanded(child: Text('Koçla belirlenen adımlar', style: TextStyle(color: navy, fontWeight: FontWeight.w900))),
            Text('${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty && e.actionDone).length}/${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).length}', style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Builder(builder: (context) {
            final followUps = coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).toList();
            final done = followUps.where((e) => e.actionDone).length;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              LinearProgressIndicator(value: followUps.isEmpty ? 0 : done / followUps.length, minHeight: 7),
              const SizedBox(height: 7),
              Text(followUps.isEmpty ? 'Koç görüşmesinden sonra belirlenen adımlar burada görünecek.' : '${followUps.length - done} adım bekliyor · ${done} adım tamamlandı', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                onPressed: () => setState(() => tab = 3),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Koç kayıtlarını görüntüle'),
              )),
            ]);
          }),
        ]),
      ),
    ),
    _sectionTitle('Konu takibi', onTap: () => setState(() => tab = 4)),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${topics.where((t) => t.completed).length}/${topics.length} konu tamamlandı', style: const TextStyle(fontWeight: FontWeight.bold, color: navy)), const SizedBox(height: 8), LinearProgressIndicator(value: topics.isEmpty ? 0 : topics.fold<int>(0, (a, t) => a + t.percent) / (topics.length * 100)), const SizedBox(height: 6), Text('Ortalama konu ilerlemesi %${topics.isEmpty ? 0 : (topics.fold<int>(0, (a, t) => a + t.percent) / topics.length).round()}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12))]))),
    _sectionTitle('Son deneme', onTap: () => setState(() => tab = 2)),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: exams.isEmpty ? const Text('Henüz deneme kaydı yok. İlk denemeni ekleyebilirsin.') : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(exams.first.name, style: const TextStyle(fontWeight: FontWeight.bold)), Text('${exams.first.net.toStringAsFixed(2)} net', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 20))]))),
  ]);

  Widget _stat(IconData icon, String value, String label) => Card(clipBehavior: Clip.antiAlias, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, color: blue, size: 23), const SizedBox(height: 6), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, maxLines: 1, style: const TextStyle(color: navy, fontSize: 22, fontWeight: FontWeight.w900))), const SizedBox(height: 2), Flexible(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.blueGrey, fontSize: 11, height: 1.1)))])));
  Widget _sectionTitle(String title, {VoidCallback? onTap}) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 18)), if (onTap != null) TextButton(onPressed: onTap, child: const Text('Tümünü gör'))]));
  Widget _taskTile(StudyTask task) => Card(child: CheckboxListTile(value: task.done, activeColor: blue, onChanged: (v) { setState(() => task.done = v ?? false); _save(); }, title: Text(task.title, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${task.subject} · ${task.minutes} dakika'), secondary: IconButton(tooltip: 'Görevi sil', icon: const Icon(Icons.delete_outline, color: Colors.blueGrey), onPressed: () { setState(() => tasks.remove(task)); _save(); }), controlAffinity: ListTileControlAffinity.leading, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2)));

  Widget _plan() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Çalışma planım'),
    const Text('Görevleri tamamladıkça işaretle. İlerlemen otomatik kaydedilir.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    ...tasks.map((t) => _taskTile(t)),
    const SizedBox(height: 10),
    OutlinedButton.icon(onPressed: _addTask, icon: const Icon(Icons.add), label: const Text('Görev ekle')),
  ]);

  Future<void> _syncStudentExamProfilesToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) return;
    final catalogRows = await client.from('exam_catalog')
        .select('id,code,name').eq('is_active', true);
    final catalog = List<Map<String, dynamic>>.from(catalogRows);
    final selected = <String>{...examGoals, examGoal}
        .where((value) => value.trim().isNotEmpty).toList();
    final aliases = <String, String>{
      'KPSS': 'KPSS_LISANS',
      'KPSS LİSANS': 'KPSS_LISANS',
      'KPSS ÖN LİSANS': 'KPSS_ONLISANS',
      'KPSS ON LISANS': 'KPSS_ONLISANS',
      'KPSS ORTAÖĞRETİM': 'KPSS_ORTAOGRETIM',
      'KPSS ORTAOGRETIM': 'KPSS_ORTAOGRETIM',
      'KPSS DHBT': 'KPSS_DHBT',
      'AGS': 'AGS',
      'MEB-AGS': 'AGS',
      'ÖABT': 'OABT',
      'İOKBS': 'IOKBS',
      'YÖKDİL': 'YOKDIL',
      'E-YDS': 'E_YDS',
      'E-TEP': 'E_TEP',
      'TR-YÖS': 'TR_YOS',
      'MSÜ': 'MSU',
    };
    final rows = <Map<String, dynamic>>[];
    for (final value in selected) {
      final normalized = value.trim().toLowerCase();
      final upper = value.trim().toUpperCase();
      final code = aliases[upper] ??
          upper.replaceAll(RegExp(r'[^A-Z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
      final matches = catalog.where((row) =>
        (row['code'] as String).toUpperCase() == code ||
        (row['name'] as String).trim().toLowerCase() == normalized
      ).toList();
      if (matches.isNotEmpty) {
        rows.add({
          'student_user_id': user.id,
          'exam_id': matches.first['id'],
          'is_primary': value.trim().toLowerCase() == examGoal.trim().toLowerCase(),
        });
      }
    }
    final selectedIds = rows.map((row) => row['exam_id'].toString()).toSet();
    final existingRows = await client.from('student_exam_profiles')
        .select('exam_id').eq('student_user_id', user.id);
    for (final existing in List<Map<String, dynamic>>.from(existingRows)) {
      final existingId = existing['exam_id'].toString();
      if (!selectedIds.contains(existingId)) {
        await client.from('student_exam_profiles').delete()
            .eq('student_user_id', user.id).eq('exam_id', existingId);
      }
    }
    if (rows.isNotEmpty) {
      await client.from('student_exam_profiles').update({'is_primary': false})
          .eq('student_user_id', user.id);
      await client.from('student_exam_profiles').upsert(
        rows,
        onConflict: 'student_user_id,exam_id',
      );
    }
  }

  Future<void> _loadStudentExamStructures() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      if (mounted) setState(() => examStructureError = 'Sınav programını buluttan görüntülemek için KOCIO hesabına giriş yap.');
      return;
    }
    if (mounted) setState(() { examStructureLoading = true; examStructureError = null; });
    try {
      final client = Supabase.instance.client;
      final userId = client.auth.currentUser!.id;
      final profileRows = await client.from('student_exam_profiles')
          .select('exam_id,is_primary,exam_catalog(id,code,name,category,education_level,description)')
          .eq('student_user_id', userId);
      final structures = <Map<String, dynamic>>[];
      for (final raw in List<Map<String, dynamic>>.from(profileRows)) {
        final catalogValue = raw['exam_catalog'];
        if (catalogValue is! Map) continue;
        final catalog = Map<String, dynamic>.from(catalogValue);
        final examId = catalog['id'].toString();
        final sessionsRaw = await client.from('exam_sessions')
            .select('id,code,name,duration_minutes,question_count,valid_from,valid_until,source_title,source_url,verified_at')
            .eq('exam_id', examId).eq('is_active', true).order('sort_order');
        final subjectsRaw = await client.from('exam_subjects')
            .select('id,code,name,question_count,session_id,source_title,source_url,verified_at')
            .eq('exam_id', examId).eq('is_active', true).order('sort_order');
        final subjects = List<Map<String, dynamic>>.from(subjectsRaw);
        for (final subject in subjects) {
          final topicRows = await client.from('exam_topics')
              .select('id,name,parent_topic_id,source_title,source_url,verified_at,curriculum_year,verification_status')
              .eq('subject_id', subject['id']).eq('is_active', true).order('sort_order');
          subject['topics'] = List<Map<String, dynamic>>.from(topicRows);
        }
        structures.add({
          ...catalog,
          'is_primary': raw['is_primary'] == true,
          'sessions': List<Map<String, dynamic>>.from(sessionsRaw),
          'subjects': subjects,
        });
      }
      structures.sort((a, b) => (a['is_primary'] == true ? 0 : 1).compareTo(b['is_primary'] == true ? 0 : 1));
      if (mounted) setState(() => studentExamStructures = structures);
    } on PostgrestException catch (e) {
      if (mounted) setState(() => examStructureError = 'Sınav programı yüklenemedi: ${e.message}');
    } catch (_) {
      if (mounted) setState(() => examStructureError = 'Sınav programı alınamadı. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => examStructureLoading = false);
    }
  }

  Widget _examProgram() => RefreshIndicator(
    onRefresh: _loadStudentExamStructures,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [navy, blue], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.school_rounded, color: Colors.white, size: 30),
          const SizedBox(height: 10),
          const Text('SINAV PROGRAMIM', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 5),
          Text(examGoal, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text('${examGoals.length} hedef sınav · ${studentExamStructures.length} bulut kaydı', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          if (targetNote.isNotEmpty) Text(targetNote, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        const Expanded(child: Text('Hedef sınavlarım', style: TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 17))),
        IconButton(onPressed: _loadStudentExamStructures, tooltip: 'Yenile', icon: const Icon(Icons.refresh, color: blue)),
        TextButton.icon(onPressed: _editProfile, icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('Düzenle')),
      ]),
      if (examStructureLoading) const Padding(padding: EdgeInsets.all(22), child: Center(child: CircularProgressIndicator())),
      if (examStructureError != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Text(examStructureError!, style: const TextStyle(color: Colors.blueGrey)))),
      if (!examStructureLoading && studentExamStructures.isEmpty && examStructureError == null)
        const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Henüz buluta eşitlenmiş sınav bulunmuyor. Profilinden sınavlarını seçip KOCIO hesabına giriş yaptıktan sonra yenile.', style: TextStyle(color: Colors.blueGrey)))),
      ...studentExamStructures.map((exam) {
        final sessions = List<Map<String, dynamic>>.from(exam['sessions'] as List);
        final subjects = List<Map<String, dynamic>>.from(exam['subjects'] as List);
        final sourceTitle = sessions.isNotEmpty
            ? (sessions.first['source_title'] ?? '').toString()
            : (subjects.isNotEmpty ? (subjects.first['source_title'] ?? '').toString() : '');
        final sourceUrl = sessions.isNotEmpty
            ? (sessions.first['source_url'] ?? '').toString()
            : (subjects.isNotEmpty ? (subjects.first['source_url'] ?? '').toString() : '');
        return Card(
          child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 42, height: 42, decoration: BoxDecoration(color: blue.withValues(alpha: .1), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.school_outlined, color: blue)),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((exam['name'] ?? '').toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 16)),
                Text('${exam['category']} · ${exam['education_level']}', style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
              ])),
              if (exam['is_primary'] == true) const Chip(label: Text('Ana hedef'), visualDensity: VisualDensity.compact, labelStyle: TextStyle(color: navy, fontSize: 10)),
            ]),
            if ((exam['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(exam['description'].toString(), style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
            ],
            const Divider(height: 22),
            Row(children: [
              Expanded(child: _examMetric(Icons.event_note_outlined, '${sessions.length}', 'Oturum')),
              Expanded(child: _examMetric(Icons.menu_book_outlined, '${subjects.length}', 'Ders')),
              Expanded(child: _examMetric(Icons.account_tree_outlined, '${subjects.fold<int>(0, (sum, subject) => sum + ((subject['topics'] as List?)?.length ?? 0))}', 'Konu')),
            ]),
            if (sessions.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('SINAV OTURUMLARI', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
              ...sessions.map((session) => ListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_outlined, color: blue, size: 19),
                title: Text(session['name'].toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                subtitle: Text([
                  if (session['duration_minutes'] != null) '${session['duration_minutes']} dakika',
                  if (session['question_count'] != null) '${session['question_count']} soru',
                ].join(' · ')),
              )),
            ],
            if (subjects.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('DERS VE KONU BAŞLIKLARI', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
              ...subjects.map((subject) {
                final subjectTopics = List<Map<String, dynamic>>.from(subject['topics'] as List);
                return ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(left: 12, bottom: 8),
                  leading: const Icon(Icons.menu_book_outlined, color: blue, size: 20),
                  title: Text(subject['name'].toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                  subtitle: Text('${subjectTopics.length} konu${subject['question_count'] == null ? '' : ' · ${subject['question_count']} soru'}'),
                  children: subjectTopics.isEmpty
                      ? [const ListTile(dense: true, title: Text('Bu ders için konu başlığı henüz eklenmedi.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)))]
                      : subjectTopics.map((topic) {
                        final topicStatus = (topic['verification_status'] ?? 'draft').toString();
                        final topicSource = (topic['source_title'] ?? '').toString();
                        final topicYear = (topic['curriculum_year'] ?? '').toString();
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Icon(topicStatus == 'verified' ? Icons.verified_rounded : Icons.circle_outlined, size: 15, color: topicStatus == 'verified' ? Colors.teal : Colors.blueGrey),
                          title: Text(topic['name'].toString(), style: const TextStyle(fontSize: 13)),
                          subtitle: topicSource.isEmpty && topicYear.isEmpty
                              ? const Text('Kaynak doğrulaması bekleniyor', style: TextStyle(fontSize: 10, color: Colors.blueGrey))
                              : Text([if (topicYear.isNotEmpty) topicYear, if (topicSource.isNotEmpty) topicSource, if (topicStatus != 'verified') 'Doğrulama bekliyor'].join(' · '), style: const TextStyle(fontSize: 10, color: Colors.blueGrey)),
                        );
                      }).toList(),
                );
              }),
            ],
            if (sessions.isEmpty && subjects.isEmpty) const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Bu sınav için oturum, ders ve konu içerikleri henüz tanımlanmamış. Resmî kılavuz doğrulanmadan içerik veya puanlama kuralı gösterilmeyecek.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
            ),
            if (sourceTitle.isNotEmpty) ...[
              const Divider(height: 20),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.verified_outlined, color: Colors.teal, size: 17),
                const SizedBox(width: 7),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('RESMÎ KAYNAK BİLGİSİ', style: TextStyle(color: Colors.teal, fontSize: 10, fontWeight: FontWeight.w900)),
                  Text(sourceTitle, style: const TextStyle(color: navy, fontSize: 11, fontWeight: FontWeight.w700)),
                  if (sourceUrl.isNotEmpty) SelectableText(sourceUrl, style: const TextStyle(color: blue, fontSize: 10)),
                ])),
              ]),
            ],
          ])),
        );
      }),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: _loadStudentExamStructures, icon: const Icon(Icons.cloud_sync_outlined), label: const Text('Sınav programını yenile')),
    ]),
  );

  Widget _examMetric(IconData icon, String value, String label) => Column(children: [
    Icon(icon, color: blue, size: 19),
    const SizedBox(height: 4),
    Text(value, style: const TextStyle(color: navy, fontSize: 17, fontWeight: FontWeight.w900)),
    Text(label, style: const TextStyle(color: Colors.blueGrey, fontSize: 10)),
  ]);

  Future<void> _syncProfileToCloud() async {
    if (!supabaseConfigured) return;
    await _activateAccountStorage();
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final remote = await client.from('profiles')
          .select('display_name,exam_goal,target_note')
          .eq('id', user.id)
          .maybeSingle();
      if (remote != null && mounted) {
        setState(() {
          final remoteName = (remote['display_name'] ?? '').toString().trim();
          final remoteGoal = (remote['exam_goal'] ?? '').toString().trim();
          final remoteTarget = (remote['target_note'] ?? '').toString().trim();
          if (remoteName.isNotEmpty && student == 'Demo Öğrenci') student = remoteName;
          if (remoteGoal.isNotEmpty && examGoal.isEmpty) examGoal = remoteGoal;
          if (remoteTarget.isNotEmpty && targetNote == 'Hedefini belirle') targetNote = remoteTarget;
        });
      }
      await client.from('profiles').update({
        'display_name': student,
        'exam_goal': examGoal,
        'target_note': targetNote,
      }).eq('id', user.id);
      await _syncStudentExamProfilesToCloud();
      await _restoreCloudLearningData();
      await _save();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profil, deneme sonuçları ve konu ilerlemen KOCIO hesabıyla eşitlendi.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bulut eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bulut eşitleme tamamlanamadı. Daha sonra tekrar dene.')));
    }
  }

  Future<void> _syncStudentTasksToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (tasks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek günlük görev bulunmuyor.')));
      return;
    }
    try {
      await client.from('study_tasks').upsert(
        tasks.map((task) => {
          'student_user_id': user.id,
          'client_key': task.id,
          'title': task.title,
          'subject': task.subject,
          'minutes': task.minutes,
          'status': task.done ? 'completed' : 'pending',
          'source': 'student',
          'created_by_user_id': user.id,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tasks.length} günlük görev bulutla eşitlendi.')),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Görev eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Günlük görevler eşitlenemedi. Daha sonra tekrar dene.')));
    }
  }

  Future<void> _restoreCloudLearningData() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    final remoteTopics = await client.from('student_topic_progress')
        .select('topic_id,progress_percent,questions_solved,correct_count,wrong_count,empty_count,last_studied_at,exam_topics!inner(name,exam_subjects!inner(name))')
        .eq('student_user_id', user.id);
    final topicMap = <String, TopicProgress>{
      for (final topic in topics) '${topic.subject.toLowerCase()}|${topic.topic.toLowerCase()}': topic,
    };
    for (final row in remoteTopics) {
      final topicRow = Map<String, dynamic>.from(row['exam_topics'] as Map);
      final subjectRow = Map<String, dynamic>.from(topicRow['exam_subjects'] as Map);
      final item = TopicProgress(
        (subjectRow['name'] ?? 'Genel').toString(),
        (topicRow['name'] ?? 'Konu').toString(),
        (row['progress_percent'] as num?)?.toInt() ?? 0,
        completed: (row['progress_percent'] as num?)?.toInt() == 100,
        topicId: row['topic_id']?.toString(),
        questionsSolved: (row['questions_solved'] as num?)?.toInt() ?? 0,
        correctCount: (row['correct_count'] as num?)?.toInt() ?? 0,
        wrongCount: (row['wrong_count'] as num?)?.toInt() ?? 0,
        emptyCount: (row['empty_count'] as num?)?.toInt() ?? 0,
        lastStudiedAt: row['last_studied_at']?.toString(),
      );
      topicMap['${item.subject.toLowerCase()}|${item.topic.toLowerCase()}'] = item;
    }
    if (mounted && remoteTopics.isNotEmpty) setState(() => topics = topicMap.values.toList());
    final remoteTasks = await client.from('study_tasks')
        .select('client_key,title,subject,minutes,status')
        .eq('student_user_id', user.id)
        .eq('source', 'student');
    final taskMap = <String, StudyTask>{
      for (final task in tasks) task.id: task,
    };
    for (final row in remoteTasks) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      taskMap[key] = StudyTask(
        row['title'] as String,
        (row['subject'] ?? 'Genel') as String,
        (row['minutes'] as num).toInt(),
        done: row['status'] == 'completed',
        id: key,
      );
    }
    final remoteExams = await client.from('exam_records')
        .select('name,taken_at,correct,wrong,empty,subject_results')
        .eq('student_user_id', user.id)
        .order('taken_at', ascending: false);
    final examMap = <String, ExamRecord>{
      for (final exam in exams)
        '${exam.name}|${exam.date}|${exam.correct}|${exam.wrong}|${exam.empty}': exam,
    };
    for (final row in remoteExams) {
      final date = DateTime.parse(row['taken_at'] as String).toLocal().toIso8601String().substring(0, 10);
      final results = ((row['subject_results'] as List?) ?? [])
          .map((item) => SubjectExamResult.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      final exam = ExamRecord(
        row['name'] as String,
        date,
        (row['correct'] as num).toInt(),
        (row['wrong'] as num).toInt(),
        (row['empty'] as num).toInt(),
        subjectResults: results,
      );
      examMap['${exam.name}|${exam.date}|${exam.correct}|${exam.wrong}|${exam.empty}'] = exam;
    }
    final remoteWeekPlan = await client.from('week_plan_entries')
        .select('client_key,day,subject,task,minutes,done')
        .eq('student_user_id', user.id);
    final remoteNotes = await client.from('student_notes')
        .select('client_key,content')
        .eq('student_user_id', user.id)
        .order('updated_at', ascending: false);
    final noteMap = <String, StudentNote>{for (final note in notes) note.id: note};
    for (final row in remoteNotes) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      noteMap[key] = StudentNote(row['content'] as String, id: key);
    }
    final remoteFocusSessions = await client.from('focus_sessions')
        .select('client_key,session_date,minutes')
        .eq('student_user_id', user.id)
        .order('session_date', ascending: false);
    final focusMap = <String, FocusSession>{for (final session in focusSessions) session.id: session};
    for (final row in remoteFocusSessions) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      final date = DateTime.parse(row['session_date'] as String).toIso8601String();
      focusMap[key] = FocusSession(date, (row['minutes'] as num).toInt(), id: key);
    }
    final weekPlanMap = <String, WeekPlanEntry>{
      for (final entry in weekPlan) entry.id: entry,
    };
    for (final row in remoteWeekPlan) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      weekPlanMap[key] = WeekPlanEntry(
        row['day'] as String,
        row['subject'] as String,
        row['task'] as String,
        (row['minutes'] as num).toInt(),
        done: row['done'] == true,
        id: key,
      );
    }
    if (!mounted) return;
    setState(() {
      topics = topicMap.values.toList();
      tasks = taskMap.values.toList();
      exams = examMap.values.toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      weekPlan = weekPlanMap.values.toList();
      notes = noteMap.values.toList();
      focusSessions = focusMap.values.toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    });
  }

  Future<void> _syncWeekPlanToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')),
      );
      return;
    }
    if (weekPlan.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Eşitlenecek haftalık görev bulunmuyor.')),
      );
      return;
    }
    try {
      await client.from('week_plan_entries').upsert(
        weekPlan.map((entry) => {
          'student_user_id': user.id,
          'client_key': entry.id,
          'day': entry.day,
          'subject': entry.subject,
          'task': entry.task,
          'minutes': entry.minutes,
          'done': entry.done,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${weekPlan.length} haftalık görev bulutla eşitlendi.')),
        );
      }
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Haftalık plan eşitleme başarısız: ${e.message}')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Haftalık plan eşitlenemedi. Supabase 0009 migration dosyasını kontrol et.')),
      );
    }
  }

  Future<void> _syncStudentNotesToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek öğrenci notu bulunmuyor.')));
      return;
    }
    try {
      await client.from('student_notes').upsert(
        notes.map((note) => {
          'student_user_id': user.id,
          'client_key': note.id,
          'content': note.content,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${notes.length} öğrenci notu bulutla eşitlendi.')),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Not eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notlar eşitlenemedi. Supabase 0009 migration dosyasını kontrol et.')));
    }
  }

  Future<void> _syncFocusSessionsToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (focusSessions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek odak oturumu bulunmuyor.')));
      return;
    }
    try {
      await client.from('focus_sessions').upsert(
        focusSessions.map((session) => {
          'student_user_id': user.id,
          'client_key': session.id,
          'session_date': DateTime.parse(session.date).toLocal().toIso8601String().substring(0, 10),
          'minutes': session.minutes,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${focusSessions.length} odak oturumu bulutla eşitlendi.')),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Odak geçmişi eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Odak geçmişi eşitlenemedi. Supabase 0009 migration dosyasını kontrol et.')));
    }
  }

  Future<void> _syncExamsToCloud() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce Supabase hesabına giriş yapmalısın.')));
      return;
    }
    if (exams.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek deneme sonucu bulunmuyor.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Deneme sonuçlarını eşitle'),
        content: Text('${exams.length} yerel deneme sonucu kontrol edilecek. Bulutta zaten bulunan kayıtlar yeniden eklenmeyecek. Devam edilsin mi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kontrol et ve eşitle')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userId = Supabase.instance.client.auth.currentUser!.id;
    try {
      final client = Supabase.instance.client;
      final existingRows = await client.from('exam_records').select('name,taken_at,correct,wrong,empty').eq('student_user_id', userId);
      String recordKey(String name, DateTime takenAt, int correct, int wrong, int empty) =>
          '${name.trim()}|${takenAt.toUtc().millisecondsSinceEpoch}|$correct|$wrong|$empty';
      final existingKeys = existingRows.map((row) => recordKey(
        row['name'] as String,
        DateTime.parse(row['taken_at'] as String),
        (row['correct'] as num).toInt(),
        (row['wrong'] as num).toInt(),
        (row['empty'] as num).toInt(),
      )).toSet();
      final pendingRows = <Map<String, dynamic>>[];
      for (final exam in exams) {
        final parsedDate = DateTime.tryParse(exam.date) ?? DateTime.now();
        final takenAt = parsedDate.toUtc();
        final key = recordKey(exam.name, takenAt, exam.correct, exam.wrong, exam.empty);
        if (existingKeys.add(key)) {
          pendingRows.add({
            'student_user_id': userId,
            'name': exam.name,
            'taken_at': takenAt.toIso8601String(),
            'correct': exam.correct,
            'wrong': exam.wrong,
            'empty': exam.empty,
            'subject_results': exam.subjectResults.map((result) => result.toJson()).toList(),
          });
        }
      }
      if (pendingRows.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bütün deneme sonuçları zaten bulutta kayıtlı. Yeni kayıt eklenmedi.')));
        return;
      }
      await client.from('exam_records').insert(pendingRows);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${pendingRows.length} yeni deneme buluta aktarıldı. ${exams.length - pendingRows.length} tekrar kayıt atlandı.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Deneme eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme sonuçları eşitlenemedi. Daha sonra tekrar dene.')));
    }
  }
  Future<String?> _resolveTopicId(TopicProgress topic) async {
    if (topic.topicId != null) return topic.topicId;
    final rows = await Supabase.instance.client.from('exam_topics')
        .select('id,name,exam_subjects!inner(name)')
        .eq('name', topic.topic)
        .eq('is_active', true);
    for (final row in rows) {
      final subjectRow = Map<String, dynamic>.from(row['exam_subjects'] as Map);
      if ((subjectRow['name'] ?? '').toString().toLowerCase() == topic.subject.toLowerCase()) {
        topic.topicId = row['id'].toString();
        return topic.topicId;
      }
    }
    return null;
  }

  Future<void> _saveTopicProgress(TopicProgress topic, {bool showMessage = false}) async {
    await _save();
    final user = Supabase.instance.client.auth.currentUser;
    if (!supabaseConfigured || user == null) return;
    try {
      final topicId = await _resolveTopicId(topic);
      if (topicId == null) {
        if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bu konu sınav konu kataloğunda bulunamadı. Yerel kaydın korundu.')),
        );
        return;
      }
      await Supabase.instance.client.from('student_topic_progress').upsert({
        'student_user_id': user.id,
        'topic_id': topicId,
        'progress_percent': topic.completed ? 100 : topic.percent,
        'questions_solved': topic.questionsSolved,
        'correct_count': topic.correctCount,
        'wrong_count': topic.wrongCount,
        'empty_count': topic.emptyCount,
        'last_studied_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'student_user_id,topic_id');
      if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Konu ilerlemesi güvenli bulut hesabına kaydedildi.')),
      );
    } on PostgrestException catch (e) {
      if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulut kaydı yapılamadı: ${e.message}')),
      );
    } catch (_) {
      if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bulut kaydı yapılamadı. Yerel kayıt korundu.')),
      );
    }
  }

  Future<void> _syncTopicsToCloud() async {
    final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (topics.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek konu ilerlemesi bulunmuyor.')));
      return;
    }
    var saved = 0;
    var unmatched = 0;
    for (final topic in topics) {
      final topicId = await _resolveTopicId(topic);
      if (topicId == null) { unmatched++; continue; }
      await Supabase.instance.client.from('student_topic_progress').upsert({
        'student_user_id': user.id,
        'topic_id': topicId,
        'progress_percent': topic.completed ? 100 : topic.percent,
        'questions_solved': topic.questionsSolved,
        'correct_count': topic.correctCount,
        'wrong_count': topic.wrongCount,
        'empty_count': topic.emptyCount,
        'last_studied_at': topic.lastStudiedAt ?? DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'student_user_id,topic_id');
      saved++;
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${saved} konu buluta aktarıldı.${unmatched > 0 ? ' ${unmatched} konu katalogla eşleşmedi; yerel kaydı korundu.' : ''}'),
    ));
  }

  Map<String, dynamic> _buildLocalBackup() => {
    'format': 'kocio-local-backup',
    'version': 1,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'student': student, 'studentId': studentId, 'institutionName': institutionName,
    'coachName': coachName, 'examGoal': examGoal, 'examGoals': examGoals, 'targetNote': targetNote,
    'tasks': tasks.map((e) => e.toJson()).toList(),
    'notes': notes.map((e) => e.toJson()).toList(), 'coachingHistory': coachingHistory, 'coachAgenda': coachAgenda,
    'coachFeedbacks': coachFeedbacks.map((e) => e.toJson()).toList(),
    'coachAssignments': coachAssignments.map((e) => e.toJson()).toList(),
    'exams': exams.map((e) => e.toJson()).toList(),
    'topics': topics.map((e) => e.toJson()).toList(),
    'weeklyGoalHours': weeklyGoalHours,
    'focusSessions': focusSessions.map((e) => e.toJson()).toList(),
    'weekPlan': weekPlan.map((e) => e.toJson()).toList(),
  };

  Future<void> _copyLocalBackup() async {
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(_buildLocalBackup())));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('KOCIO yedeği panoya kopyalandı. Güvenli bir yerde sakla.')));
  }

  Future<void> _restoreLocalBackup() async {
    final clipboard = await Clipboard.getData('text/plain');
    final raw = clipboard?.text;
    if (raw == null || raw.trim().isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Panoda yedek verisi bulunamadı.')));
      return;
    }
    Map<String, dynamic> backup;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('Yedek biçimi geçersiz.');
      backup = Map<String, dynamic>.from(decoded);
      if (backup['format'] != 'kocio-local-backup' || backup['version'] != 1) throw const FormatException('Bu KOCIO yedeği desteklenmiyor.');
      for (final key in ['tasks','notes','coachingHistory','coachAgenda','coachFeedbacks','coachAssignments','exams','topics','focusSessions','weekPlan']) {
        if (backup[key] != null && backup[key] is! List) throw FormatException('Yedekte $key alanı hatalı.');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yedek okunamadı: $e')));
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yedek geri yüklensin mi?'),
        content: const Text('Mevcut cihaz verilerinin yerini panodaki KOCIO yedeği alacak. Önce mevcut verilerini yedeklemen önerilir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Geri yükle')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      setState(() {
        student = backup['student'] as String? ?? 'Öğrenci';
        studentId = backup['studentId'] as String? ?? studentId;
        institutionName = backup['institutionName'] as String? ?? '';
        coachName = backup['coachName'] as String? ?? '';
        examGoal = backup['examGoal'] as String? ?? '';
        examGoals = List<String>.from((backup['examGoals'] as List?) ?? (examGoal.isEmpty ? <String>[] : <String>[examGoal]));
        targetNote = backup['targetNote'] as String? ?? 'Hedefini belirle';
        tasks = ((backup['tasks'] as List?) ?? []).map((e) => StudyTask.fromJson(Map<String, dynamic>.from(e))).toList();
        notes = ((backup['notes'] as List?) ?? []).map((item) {
          if (item is Map) return StudentNote.fromJson(Map<String, dynamic>.from(item));
          return StudentNote(item.toString());
        }).toList();
        coachingHistory = List<String>.from((backup['coachingHistory'] as List?) ?? []);
        coachAgenda = List<String>.from((backup['coachAgenda'] as List?) ?? []);
        coachFeedbacks = ((backup['coachFeedbacks'] as List?) ?? []).map((e) => CoachFeedback.fromJson(Map<String, dynamic>.from(e))).toList();
        coachAssignments = ((backup['coachAssignments'] as List?) ?? []).map((e) => CoachAssignment.fromJson(Map<String, dynamic>.from(e))).toList();
        exams = ((backup['exams'] as List?) ?? []).map((e) => ExamRecord.fromJson(Map<String, dynamic>.from(e))).toList();
        topics = ((backup['topics'] as List?) ?? []).map((e) => TopicProgress.fromJson(Map<String, dynamic>.from(e))).toList();
        weeklyGoalHours = ((backup['weeklyGoalHours'] as num?)?.toInt() ?? 24).clamp(1, 100).toInt();
        focusSessions = ((backup['focusSessions'] as List?) ?? []).map((e) => FocusSession.fromJson(Map<String, dynamic>.from(e))).toList();
        weekPlan = ((backup['weekPlan'] as List?) ?? []).map((e) => WeekPlanEntry.fromJson(Map<String, dynamic>.from(e))).toList();
      });
      await _save();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('KOCIO yedeği geri yüklendi.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yedek geri yüklenemedi: $e')));
    }
  }
  Future<void> _loadExamCatalog() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      if (mounted) setState(() => examCatalogError = 'Sınav kataloğunu görüntülemek için KOCIO hesabına giriş yap. Mevcut sınav adlarını elle de girebilirsin.');
      return;
    }
    if (mounted) setState(() { examCatalogLoading = true; examCatalogError = null; });
    try {
      final rows = await Supabase.instance.client.from('exam_catalog')
          .select('id,code,name,category,education_level,description')
          .eq('is_active', true).order('sort_order');
      if (!mounted) return;
      setState(() => examCatalog = List<Map<String, dynamic>>.from(rows));
    } on PostgrestException catch (e) {
      if (mounted) setState(() => examCatalogError = 'Sınav kataloğu alınamadı: ${e.message}');
    } catch (_) {
      if (mounted) setState(() => examCatalogError = 'Sınav kataloğu şu anda yüklenemiyor.');
    } finally {
      if (mounted) setState(() => examCatalogLoading = false);
    }
  }

  Future<void> _editProfile() async {
    await _loadExamCatalog();
    if (!mounted) return;
    final name = TextEditingController(text: student);
    final institution = TextEditingController(text: institutionName);
    final coach = TextEditingController(text: coachName);
    final exam = TextEditingController(text: examGoal);
    final examsController = TextEditingController(text: examGoals.join(', '));
    final target = TextEditingController(text: targetNote);
    final searchController = TextEditingController();
    final selectedCatalogNames = <String>{...examGoals};
    final ok = await showDialog<bool>(context: context, builder: (dialogContext) {
      return StatefulBuilder(builder: (context, refreshDialog) {
        final query = searchController.text.trim().toLowerCase();
        final filteredCatalog = examCatalog.where((item) {
          final searchable = '${item['name']} ${item['category']} ${item['education_level']} ${item['description']}'.toLowerCase();
          return query.isEmpty || searchable.contains(query);
        }).toList();
        final grouped = <String, List<Map<String, dynamic>>>{};
        for (final item in filteredCatalog) {
          grouped.putIfAbsent((item['category'] ?? 'Diğer').toString(), () => []).add(item);
        }
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
          titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          title: const Row(children: [
            CircleAvatar(backgroundColor: Color(0xFFEAF2FF), child: Icon(Icons.person_outline_rounded, color: navy)),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Profil ve kişisel bilgiler', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
              SizedBox(height: 2),
              Text('Hesap bilgilerini ve çalışma hedeflerini yönet', style: TextStyle(fontSize: 11, color: Colors.blueGrey, fontWeight: FontWeight.normal)),
            ])),
          ]),
          content: SizedBox(
            width: 520,
            height: MediaQuery.of(context).size.height * .68,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  title: const Text('Cihazdaki yerel kayıt kodu', style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
                  subtitle: SelectableText(studentId, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                  trailing: IconButton(
                    tooltip: 'Kodu kopyala',
                    icon: const Icon(Icons.copy, color: blue),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: studentId));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci kodu kopyalandı.')));
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text('Bilgi: Bu kod KOCIO giriş hesabın veya kurum davet kodun değildir. Yalnızca bu cihazdaki yerel öğrenci kaydını tanımlar.', style: TextStyle(fontSize: 12, height: 1.35, color: Colors.blueGrey)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _redeemInstitutionInvite,
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Kurum davet koduyla katıl'),
              ),
              const SizedBox(height: 12),
              const Text('VERİ VE YEDEKLEME', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: navy, letterSpacing: 0.6)),
              const SizedBox(height: 6),
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                OutlinedButton.icon(onPressed: _copyLocalBackup, icon: const Icon(Icons.backup_outlined), label: const Text('Yedeği kopyala')),
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: _restoreLocalBackup, icon: const Icon(Icons.restore), label: const Text('Yedeği yükle')),
              ]),
              const Text('Yedek panoya JSON olarak kopyalanır. Başka cihazda aynı yedek metnini panoya kopyalayıp geri yükleyebilirsin.', style: TextStyle(fontSize: 11, color: Colors.blueGrey)),
              const SizedBox(height: 12),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Ad soyad')),
              TextField(controller: institution, decoration: const InputDecoration(labelText: 'Kurum / okul (isteğe bağlı)')),
              TextField(controller: coach, decoration: const InputDecoration(labelText: 'Sorumlu koç (isteğe bağlı)')),
              const SizedBox(height: 14),
              const Text('HEDEF SINAVLAR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: navy, letterSpacing: .6)),
              const SizedBox(height: 6),
              TextField(controller: exam, decoration: const InputDecoration(labelText: 'Birincil hedef sınav', helperText: 'Örn. KPSS Lisans, LGS veya TYT')),
              const SizedBox(height: 8),
              TextField(controller: examsController, maxLines: 2, decoration: const InputDecoration(labelText: 'Diğer sınavlar (isteğe bağlı)', hintText: 'Örn. AGS, ÖABT', helperText: 'Katalog dışındaki sınavları virgülle ayırarak ekleyebilirsin.')),
              const SizedBox(height: 14),
              Row(children: [
                const Expanded(child: Text('Katalogdan sınav seç', style: TextStyle(fontWeight: FontWeight.w900, color: navy))),
                if (examCatalogLoading) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                Text('${selectedCatalogNames.length} seçili', style: const TextStyle(fontSize: 11, color: blue, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: searchController,
                onChanged: (_) => refreshDialog(() {}),
                decoration: InputDecoration(
                  hintText: 'Sınav, kategori veya eğitim düzeyi ara',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(onPressed: () { searchController.clear(); refreshDialog(() {}); }, icon: const Icon(Icons.close)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  isDense: true,
                ),
              ),
              if (examCatalogError != null) ...[
                const SizedBox(height: 8),
                Text(examCatalogError!, style: const TextStyle(color: Colors.deepOrange, fontSize: 12)),
              ],
              if (examCatalog.isNotEmpty) ...grouped.entries.map((group) => Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(group.key.toUpperCase(), style: const TextStyle(fontSize: 10, letterSpacing: .5, color: Colors.blueGrey, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Wrap(spacing: 7, runSpacing: 6, children: group.value.map((item) {
                    final label = (item['name'] ?? '').toString();
                    final isSelected = selectedCatalogNames.contains(label);
                    return FilterChip(
                      selected: isSelected,
                      showCheckmark: true,
                      label: Text(label),
                      onSelected: (value) => refreshDialog(() {
                        if (value) {
                          selectedCatalogNames.add(label);
                        } else {
                          selectedCatalogNames.remove(label);
                        }
                      }),
                      selectedColor: blue.withValues(alpha: .12),
                      checkmarkColor: blue,
                      labelStyle: TextStyle(color: isSelected ? navy : Colors.blueGrey, fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500),
                      side: BorderSide(color: isSelected ? blue.withValues(alpha: .5) : const Color(0xFFE2E8F0)),
                    );
                  }).toList()),
                ]),
              )),
              if (examCatalog.isEmpty && !examCatalogLoading)
                const Text('Katalog listesi şu anda kullanılamıyor. Sınav adlarını yukarıdaki alanlara elle girebilirsin.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
              const SizedBox(height: 14),
              TextField(controller: target, decoration: const InputDecoration(labelText: 'Hedefin / hedef puanın')),
              const SizedBox(height: 14),
              const Text('VERİ EŞİTLEME', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: navy, letterSpacing: .6)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(onPressed: _loadStudentCloudTasks, icon: const Icon(Icons.assignment_outlined), label: const Text('Koç görevleri')),
                  OutlinedButton.icon(onPressed: _loadCloudFeedbackForMe, icon: const Icon(Icons.feedback_outlined), label: const Text('Geri bildirimler')),
                  OutlinedButton.icon(onPressed: _syncTopicsToCloud, icon: const Icon(Icons.menu_book_outlined), label: const Text('Konuları eşitle')),
                  OutlinedButton.icon(onPressed: _syncExamsToCloud, icon: const Icon(Icons.bar_chart_outlined), label: const Text('Denemeleri eşitle')),
                  OutlinedButton.icon(onPressed: _syncStudentTasksToCloud, icon: const Icon(Icons.checklist_outlined), label: const Text('Günlük görevler')),
                ],
              ),
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Kaydet')),
          ],
        );
      });
    });
    if (ok == true && mounted) {
      setState(() {
        student = name.text.trim().isEmpty ? 'Öğrenci' : name.text.trim();
        institutionName = institution.text.trim();
        coachName = coach.text.trim();
        examGoal = exam.text.trim();
        final typedExams = examsController.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty);
        examGoals = <String>{if (examGoal.isNotEmpty) examGoal, ...selectedCatalogNames, ...typedExams}.toList();
        targetNote = target.text.trim().isEmpty ? 'Hedefini belirle' : target.text.trim();
      });
      await _save();
      if (supabaseConfigured && Supabase.instance.client.auth.currentUser != null) {
        await _syncProfileToCloud();
      }
    }
    name.dispose(); institution.dispose(); coach.dispose(); exam.dispose();
    examsController.dispose(); target.dispose(); searchController.dispose();
  }

  void _addPriorityTopicToToday() {
    final topic = weakestTopic;
    if (topic == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öncelikli eksik konu bulunmuyor.')));
      return;
    }
    final exists = tasks.any((t) => !t.done && t.title == topic.topic && t.subject == topic.subject);
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu konu bugünkü planında zaten var.')));
      return;
    }
    setState(() => tasks.insert(0, StudyTask('${topic.topic} konu tekrarı ve soru çözümü', topic.subject, 40)));
    _save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${topic.topic} bugünkü planına eklendi.')));
  }

  void _addWeakSubjectToToday() {
    final result = weakestExamSubject;
    if (result == null) return;
    final exists = tasks.any((t) => !t.done && t.subject == result.subject && t.title.contains('deneme analizi'));
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu ders için analiz görevi bugünkü planında zaten var.')));
      return;
    }
    setState(() => tasks.insert(0, StudyTask('${result.subject} deneme analizi ve soru çözümü', result.subject, 40)));
    _save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${result.subject} bugünkü planına eklendi.')));
  }

  Future<void> _addTask() async {
    final title = TextEditingController();
    final subject = TextEditingController();
    final duration = TextEditingController(text: '30');
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Çalışma görevi ekle'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: title, decoration: const InputDecoration(labelText: 'Görev adı')), TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')), TextField(controller: duration, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dakika'))]), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ekle'))]));
    if (ok == true && title.text.trim().isNotEmpty && mounted) { setState(() => tasks.add(StudyTask(title.text.trim(), subject.text.trim().isEmpty ? 'Genel' : subject.text.trim(), (int.tryParse(duration.text) ?? 30).clamp(5, 600).toInt()))); _save(); }
    title.dispose(); subject.dispose(); duration.dispose();
  }

  Future<void> _addTopic() async {
    final subject = TextEditingController();
    final topic = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Konu ekle'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')), TextField(controller: topic, decoration: const InputDecoration(labelText: 'Konu'))]), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ekle'))]));
    if (ok == true && subject.text.trim().isNotEmpty && topic.text.trim().isNotEmpty && mounted) { setState(() => topics.add(TopicProgress(subject.text.trim(), topic.text.trim(), 0))); _save(); }
    subject.dispose(); topic.dispose();
  }

  Future<void> _editTopicStats(TopicProgress topic) async {
    final solved = TextEditingController(text: topic.questionsSolved.toString());
    final correct = TextEditingController(text: topic.correctCount.toString());
    final wrong = TextEditingController(text: topic.wrongCount.toString());
    final empty = TextEditingController(text: topic.emptyCount.toString());
    final ok = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text('${topic.topic} · Soru istatistikleri'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: solved, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Çözülen soru')),
        TextField(controller: correct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Doğru')),
        TextField(controller: wrong, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Yanlış')),
        TextField(controller: empty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boş')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kaydet')),
      ],
    ));
    if (ok == true && mounted) {
      final values = [solved, correct, wrong, empty].map((c) => int.tryParse(c.text.trim())).toList();
      if (values.any((v) => v == null || v < 0) || values[1]! + values[2]! + values[3]! > values[0]!) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru sayıları geçersiz. Doğru + yanlış + boş, çözülen soru sayısını aşamaz.')));
      } else {
        setState(() {
          topic.questionsSolved = values[0]!;
          topic.correctCount = values[1]!;
          topic.wrongCount = values[2]!;
          topic.emptyCount = values[3]!;
          topic.lastStudiedAt = DateTime.now().toUtc().toIso8601String();
        });
        await _saveTopicProgress(topic, showMessage: true);
      }
    }
    solved.dispose(); correct.dispose(); wrong.dispose(); empty.dispose();
  }

  Widget _topics() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Konu takip sistemi'),
    const Text('İlerlemen cihazına kaydedilir; giriş yaptığında konu kataloğuyla eşleşen kayıtlar hesabınla güvenli biçimde eşitlenir.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    if (topics.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Henüz konu eklenmedi. Sınav programından konu seçebilir veya kendin ekleyebilirsin.'))),
    ...topics.map((t) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.subject, style: const TextStyle(color: blue, fontSize: 12, fontWeight: FontWeight.bold)),
          Text(t.topic, style: const TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 16)),
        ])),
        Text('%${t.percent}', style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 18)),
        IconButton(tooltip: 'Soru istatistikleri', onPressed: () => _editTopicStats(t), icon: const Icon(Icons.analytics_outlined, color: blue)),
        IconButton(tooltip: 'Konuyu sil', onPressed: () { setState(() => topics.remove(t)); _save(); }, icon: const Icon(Icons.delete_outline, color: Colors.blueGrey)),
      ]),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: t.percent / 100, minHeight: 7, borderRadius: BorderRadius.circular(8)),
      Slider(value: t.percent.toDouble(), min: 0, max: 100, divisions: 20, label: '%${t.percent}', onChanged: (v) => setState(() => t.percent = v.round()), onChangeEnd: (_) => _saveTopicProgress(t)),
      Text('Çözülen: ${t.questionsSolved}  •  D: ${t.correctCount}  Y: ${t.wrongCount}  B: ${t.emptyCount}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
      CheckboxListTile(contentPadding: EdgeInsets.zero, dense: true, value: t.completed, title: const Text('Bu konuyu tamamladım'), onChanged: (v) {
        setState(() { t.completed = v ?? false; if (t.completed) t.percent = 100; });
        _saveTopicProgress(t);
      }),
    ])))),
    const SizedBox(height: 8),
    OutlinedButton.icon(onPressed: _addTopic, icon: const Icon(Icons.add), label: const Text('Konu ekle')),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: _syncTopicsToCloud, icon: const Icon(Icons.cloud_upload_outlined), label: const Text('Konu ilerlemelerini buluta eşitle')),
  ]);

  Widget _analysis() {
    final subjectTotals = <String, List<int>>{};
    for (final exam in exams) {
      for (final result in exam.subjectResults) {
        final totals = subjectTotals.putIfAbsent(result.subject, () => [0, 0, 0]);
        totals[0] += result.correct;
        totals[1] += result.wrong;
        totals[2] += result.empty;
      }
    }
    final subjectPerformance = subjectTotals.entries.toList()
      ..sort((a, b) {
        final aTotal = a.value[0] + a.value[1];
        final bTotal = b.value[0] + b.value[1];
        final aRate = aTotal == 0 ? 0.0 : a.value[0] / aTotal;
        final bRate = bTotal == 0 ? 0.0 : b.value[0] / bTotal;
        return aRate.compareTo(bRate);
      });
    final subjectHistory = <String, List<double>>{};
    for (final exam in exams) {
      for (final result in exam.subjectResults) {
        final history = subjectHistory.putIfAbsent(result.subject, () => <double>[]);
        history.add(result.net);
      }
    }
    final subjectTrends = subjectHistory.entries
      .where((entry) => entry.value.length >= 2)
      .map((entry) => SubjectTrend(entry.key, entry.value.first, entry.value[1], entry.value.length))
      .toList()
      ..sort((a, b) => a.change.compareTo(b.change));
    final topicTotals = <String, List<int>>{};
    for (final exam in exams) {
      for (final subject in exam.subjectResults) {
        for (final topic in subject.topicResults) {
          final key = '${subject.subject}|${topic.topic}';
          final totals = topicTotals.putIfAbsent(key, () => [0, 0, 0]);
          totals[0] += topic.correct;
          totals[1] += topic.wrong;
          totals[2] += topic.empty;
        }
      }
    }
    final topicPerformance = topicTotals.entries.toList()
      ..sort((a, b) {
        final aAnswered = a.value[0] + a.value[1];
        final bAnswered = b.value[0] + b.value[1];
        final aRate = aAnswered == 0 ? 0.0 : a.value[0] / aAnswered;
        final bRate = bAnswered == 0 ? 0.0 : b.value[0] / bAnswered;
        return aRate.compareTo(bRate);
      });
    return ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Deneme analizi'),
    const Text('Doğru, yanlış ve boş sayılarını gir. Net hesabı 4 yanlış = 1 doğru götürür kuralıyla yapılır.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    if (subjectPerformance.isNotEmpty) ...[
      _sectionTitle('Denemeler genelinde ders performansı'),
      const Text('Ders bazlı kayıt bulunan denemelerin toplam sonuçlarıdır. En düşük doğru oranına sahip dersler önce listelenir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: subjectPerformance.map((entry) {
            final correct = entry.value[0];
            final wrong = entry.value[1];
            final empty = entry.value[2];
            final answered = correct + wrong;
            final rate = answered == 0 ? 0.0 : correct / answered;
            final net = correct - wrong / 4;
            return ListTile(
              title: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text('D $correct · Y $wrong · B $empty · Net ${net.toStringAsFixed(2)}'),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('%${(rate * 100).toStringAsFixed(0)}', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 18)),
                  const Text('Doğru oranı', style: TextStyle(color: Colors.blueGrey, fontSize: 10)),
                ],
              ),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 12),
    ],
    if (subjectTrends.isNotEmpty) ...[
      _sectionTitle('Ders bazlı gelişim takibi'),
      const Text('Son iki denemede ders netlerinin karşılaştırması. Pozitif fark gelişimi, negatif fark gerilemeyi gösterir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: subjectTrends.map((trend) {
            final improved = trend.change > 0.005;
            final declined = trend.change < -0.005;
            final color = improved ? Colors.green.shade700 : declined ? Colors.red.shade700 : Colors.blueGrey;
            final icon = improved ? Icons.trending_up : declined ? Icons.trending_down : Icons.trending_flat;
            final sign = trend.change > 0 ? '+' : '';
            return ListTile(
              leading: Icon(icon, color: color),
              title: Text(trend.subject, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text('Son: ${trend.latest.toStringAsFixed(2)} · Önceki: ${trend.previous.toStringAsFixed(2)} · ${trend.examCount} deneme'),
              trailing: Text('$sign${trend.change.toStringAsFixed(2)}', style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 16)),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 12),
    ],
    if (topicPerformance.isNotEmpty) ...[
      _sectionTitle('Konu bazlı gelişim ve eksik analizi'),
      const Text('Deneme sonuçlarına girilen konu verileri birleştirilir. En düşük doğru oranına sahip konular önce gösterilir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: topicPerformance.take(12).map((entry) {
            final parts = entry.key.split('|');
            final correct = entry.value[0];
            final wrong = entry.value[1];
            final empty = entry.value[2];
            final answered = correct + wrong;
            final rate = answered == 0 ? 0.0 : correct / answered;
            final net = correct - wrong / 4;
            return ListTile(
              title: Text(parts.length > 1 ? parts[1] : entry.key, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text('${parts.first} · D $correct · Y $wrong · B $empty · Net ${net.toStringAsFixed(2)}'),
              trailing: Text('%${(rate * 100).toStringAsFixed(0)}', style: TextStyle(color: rate < 0.5 ? Colors.red.shade700 : blue, fontWeight: FontWeight.w900, fontSize: 17)),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 12),
    ],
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
      final c = int.tryParse(correctController.text);
      final w = int.tryParse(wrongController.text);
      final e = int.tryParse(emptyController.text);
      final name = examController.text.trim();
      if (name.isEmpty || c == null || w == null || e == null || c < 0 || w < 0 || e < 0 || c + w + e == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme adını ve doğru, yanlış, boş sayılarını geçerli ve sıfırdan küçük olmayacak şekilde gir.')));
        return;
      }
      setState(() { exams.insert(0, ExamRecord(name, DateTime.now().toLocal().toString().substring(0, 10), c, w, e)); });
      correctController.clear(); wrongController.clear(); emptyController.clear(); _save();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme sonucu kaydedildi.')));
    }, icon: const Icon(Icons.save_outlined), label: const Text('Denemeyi kaydet')),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () async {
        if (exams.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce bir deneme kaydet.')));
          return;
        }
        final results = await _editSubjectResults();
        if (results == null || results.isEmpty || !mounted) return;
        setState(() => exams.first.subjectResults = results);
        await _save();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ders bazlı sonuçlar son denemeye eklendi.')));
      },
      icon: const Icon(Icons.subject),
      label: const Text('Son denemeye ders bazlı sonuç ekle'),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () async {
        if (exams.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce bir deneme kaydet.')));
          return;
        }
        final result = await _editTopicExamResults();
        if (result == null || result.isEmpty || !mounted) return;
        setState(() {
          for (final entry in result.entries) {
            final existingIndex = exams.first.subjectResults.indexWhere((item) => item.subject.toLowerCase() == entry.key.toLowerCase());
            if (existingIndex >= 0) {
              exams.first.subjectResults[existingIndex].topicResults = entry.value;
            } else {
              final correct = entry.value.fold<int>(0, (sum, item) => sum + item.correct);
              final wrong = entry.value.fold<int>(0, (sum, item) => sum + item.wrong);
              final empty = entry.value.fold<int>(0, (sum, item) => sum + item.empty);
              exams.first.subjectResults.add(SubjectExamResult(entry.key, correct, wrong, empty, topicResults: entry.value));
            }
          }
        });
        await _save();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Konu bazlı sonuçlar son denemeye eklendi.')));
      },
      icon: const Icon(Icons.account_tree_outlined),
      label: const Text('Son denemeye konu bazlı sonuç ekle'),
    ),
    const SizedBox(height: 16),
    _sectionTitle('Deneme geçmişim'),
    if (exams.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Henüz deneme kaydı yok.'))),
    if (exams.isNotEmpty) ...[
      _sectionTitle('Net gelişim grafiği'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: exams.take(7).toList().reversed.map((e) {
                final maxNet = exams.take(7).fold<double>(1, (m, x) => x.net > m ? x.net : m);
                final barHeight = (e.net / maxNet * 100).clamp(4, 100).toDouble();
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(e.net.toStringAsFixed(0), style: const TextStyle(fontSize: 10, color: navy)),
                        const SizedBox(height: 4),
                        Container(height: barHeight, decoration: BoxDecoration(color: blue, borderRadius: BorderRadius.circular(6))),
                        const SizedBox(height: 5),
                        Text(e.date.substring(5), style: const TextStyle(fontSize: 9, color: Colors.blueGrey)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    ],
    ...exams.map((e) => Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
      ListTile(
        title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${e.date} · D ${e.correct} / Y ${e.wrong} / B ${e.empty}${e.subjectResults.isEmpty ? '' : ' · ${e.subjectResults.length} ders analizi'}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(e.net.toStringAsFixed(2), style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 18)),
          IconButton(tooltip: 'Denemeyi sil', icon: const Icon(Icons.delete_outline, color: Colors.blueGrey), onPressed: () {
            setState(() => exams.remove(e));
            _save();
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme kaydı silindi.')));
          }),
        ]),
      ),
      if (e.subjectResults.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Column(
            children: e.subjectResults.map((r) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: Text(r.subject, style: const TextStyle(fontWeight: FontWeight.w700, color: navy))),
                    Text('D ${r.correct} · Y ${r.wrong} · B ${r.empty}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
                    const SizedBox(width: 10),
                    Text(r.net.toStringAsFixed(2), style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
                  ]),
                  if (r.topicResults.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, top: 5),
                      child: Column(
                        children: r.topicResults.map((topic) => Row(children: [
                          Expanded(child: Text('• ${topic.topic}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
                          Text('D ${topic.correct} · Y ${topic.wrong} · B ${topic.empty} · ${topic.net.toStringAsFixed(2)} net', style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
                        ])).toList(),
                      ),
                    ),
                ],
              ),
            )).toList(),
          ),
        ),
    ])))),
  ]);
  }

  Future<Map<String, List<TopicExamBreakdown>>?> _editTopicExamResults() async {
    final rows = <Map<String, TextEditingController>>[];
    void addRow([String subject = '', String topic = '']) => rows.add({
      'subject': TextEditingController(text: subject),
      'topic': TextEditingController(text: topic),
      'correct': TextEditingController(text: '0'),
      'wrong': TextEditingController(text: '0'),
      'empty': TextEditingController(text: '0'),
    });
    addRow('Türkçe', 'Paragraf');
    addRow('Matematik', 'Problemler');
    final result = await showDialog<Map<String, List<TopicExamBreakdown>>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('Konu bazlı deneme analizi'),
        content: SizedBox(width: 540, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Her satırda ders, konu ve doğru/yanlış/boş sayılarını gir. Aynı derse birden fazla konu ekleyebilirsin.', style: TextStyle(color: Colors.blueGrey)),
          const SizedBox(height: 10),
          ...rows.map((row) => Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [
            TextField(controller: row['subject'], decoration: const InputDecoration(labelText: 'Ders')),
            TextField(controller: row['topic'], decoration: const InputDecoration(labelText: 'Konu')),
            Row(children: [for (final key in ['correct', 'wrong', 'empty']) ...[
              if (key != 'correct') const SizedBox(width: 6),
              Expanded(child: TextField(controller: row[key], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: key == 'correct' ? 'Doğru' : key == 'wrong' ? 'Yanlış' : 'Boş'))),
            ]]),
          ])))),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => setDialog(() => addRow()), icon: const Icon(Icons.add), label: const Text('Konu satırı ekle'))),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () {
            final parsed = <String, List<TopicExamBreakdown>>{};
            for (final row in rows) {
              final subject = row['subject']!.text.trim();
              final topic = row['topic']!.text.trim();
              final c = int.tryParse(row['correct']!.text), w = int.tryParse(row['wrong']!.text), e = int.tryParse(row['empty']!.text);
              if (subject.isEmpty || topic.isEmpty || c == null || w == null || e == null || c < 0 || w < 0 || e < 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ders, konu ve soru sayılarını kontrol et.')));
                return;
              }
              if (c + w + e > 0) parsed.putIfAbsent(subject, () => []).add(TopicExamBreakdown(topic, c, w, e));
            }
            Navigator.pop(dialogContext, parsed);
          }, child: const Text('Konu sonuçlarını kaydet')),
        ],
      )),
    );
    for (final row in rows) { for (final controller in row.values) { controller.dispose(); } }
    return result;
  }

  Future<List<SubjectExamResult>?> _editSubjectResults() async {
    final rows = <Map<String, TextEditingController>>[];
    void addRow([String subject = '']) => rows.add({
      'subject': TextEditingController(text: subject),
      'correct': TextEditingController(text: '0'),
      'wrong': TextEditingController(text: '0'),
      'empty': TextEditingController(text: '0'),
    });
    addRow('Türkçe'); addRow('Matematik'); addRow('Tarih'); addRow('Coğrafya'); addRow('Vatandaşlık');
    final result = await showDialog<List<SubjectExamResult>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('Ders bazlı deneme analizi'),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Her ders için doğru, yanlış ve boş sayılarını gir. İstersen ders satırı ekleyebilirsin.', style: TextStyle(color: Colors.blueGrey)),
          const SizedBox(height: 10),
          ...rows.map((row) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(children: [
            TextField(controller: row['subject'], decoration: const InputDecoration(labelText: 'Ders adı')),
            Row(children: [for (final key in ['correct', 'wrong', 'empty']) ...[
              if (key != 'correct') const SizedBox(width: 6),
              Expanded(child: TextField(controller: row[key], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: key == 'correct' ? 'Doğru' : key == 'wrong' ? 'Yanlış' : 'Boş'))),
            ]]),
          ]))),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => setDialog(() => addRow()), icon: const Icon(Icons.add), label: const Text('Ders ekle'))),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () {
            final parsed = <SubjectExamResult>[];
            for (final row in rows) {
              final subject = row['subject']!.text.trim();
              final c = int.tryParse(row['correct']!.text), w = int.tryParse(row['wrong']!.text), e = int.tryParse(row['empty']!.text);
              if (subject.isEmpty || c == null || w == null || e == null || c < 0 || w < 0 || e < 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ders adlarını ve sayıları kontrol et.')));
                return;
              }
              if (c + w + e > 0) parsed.add(SubjectExamResult(subject, c, w, e));
            }
            Navigator.pop(dialogContext, parsed);
          }, child: const Text('Ders sonuçlarını kaydet')),
        ],
      )),
    );
    for (final row in rows) { for (final controller in row.values) { controller.dispose(); } }
    return result;
  }

  void _toggleFocus() {
    if (focusRunning) {
      focusTicker?.cancel();
      setState(() => focusRunning = false);
      return;
    }
    setState(() => focusRunning = true);
    focusTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) { timer.cancel(); return; }
      if (focusSeconds <= 1) {
        timer.cancel();
        setState(() { focusSeconds = 0; focusRunning = false; focusSessions.insert(0, FocusSession(DateTime.now().toIso8601String(), 25)); });
        _save();
      } else {
        setState(() => focusSeconds--);
      }
    });
  }

  Future<void> _addWeekEntry() async {
    final subject = TextEditingController();
    final task = TextEditingController();
    final mins = TextEditingController(text: '40');
    final days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    var day = selectedDay;
    final ok = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
      title: const Text('Programa görev ekle'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(value: day, decoration: const InputDecoration(labelText: 'Gün'), items: days.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(), onChanged: (v) { if (v != null) setDialog(() => day = v); }),
        TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')),
        TextField(controller: task, decoration: const InputDecoration(labelText: 'Konu / görev')),
        TextField(controller: mins, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dakika')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ekle'))],
    )));
    if (ok == true && subject.text.trim().isNotEmpty && task.text.trim().isNotEmpty && mounted) {
      setState(() { selectedDay = day; weekPlan.add(WeekPlanEntry(day, subject.text.trim(), task.text.trim(), (int.tryParse(mins.text) ?? 40).clamp(5, 600).toInt())); });
      _save();
    }
    subject.dispose(); task.dispose(); mins.dispose();
  }

  Future<void> _generateSmartPlan() async {
    final daily = TextEditingController(text: '180');
    final count = TextEditingController(text: '6');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Akıllı haftalık plan'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('KOCIO; konu ilerlemesi, deneme trendleri ve en zayıf dersinizi hesaba katarak haftalık plan oluştursun.'),
          const SizedBox(height: 12),
          TextField(controller: daily, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Günlük çalışma süresi (dakika)')),
          TextField(controller: count, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Haftada çalışılacak gün (1–7)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Plan oluştur')),
        ],
      ),
    );
    if (ok != true || !mounted) { daily.dispose(); count.dispose(); return; }
    final dailyMinutes = (int.tryParse(daily.text) ?? 180).clamp(30, 600).toInt();
    final studyDays = (int.tryParse(count.text) ?? 6).clamp(1, 7).toInt();
    daily.dispose(); count.dispose();
    const days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final selectedStudyDays = days.take(studyDays).toList();
    final priorityTopics = topics.where((topic) => !topic.completed && topic.percent < 100).toList()
      ..sort((a, b) {
        int score(TopicProgress topic) {
          var value = (100 - topic.percent) * 2;
          final subject = topic.subject.trim().toLowerCase();
          if (mostDecliningSubject?.subject.trim().toLowerCase() == subject) value += 50;
          if (weakestExamSubject?.subject.trim().toLowerCase() == subject) value += 35;
          final lastStudied = DateTime.tryParse(topic.lastStudiedAt ?? '');
          if (lastStudied != null && DateTime.now().difference(lastStudied).inDays >= 7) value += 15;
          return value;
        }
        final byPriority = score(b).compareTo(score(a));
        return byPriority != 0 ? byPriority : a.percent.compareTo(b.percent);
      });

    final sessions = <Map<String, String>>[];
    for (var i = 0; i < priorityTopics.length && i < 8; i++) {
      final topic = priorityTopics[i];
      sessions.add({
        'subject': topic.subject,
        'task': '${topic.topic} konu tekrarı',
      });
      sessions.add({
        'subject': topic.subject,
        'task': '${topic.topic} hedefli soru çözümü',
      });
    }
    if (sessions.isEmpty) {
      if (weakestExamSubject != null) {
        sessions
          ..add({'subject': weakestExamSubject!.subject, 'task': '${weakestExamSubject!.subject} dersinde yanlış analizi'})
          ..add({'subject': weakestExamSubject!.subject, 'task': '${weakestExamSubject!.subject} hedefli soru çözümü'});
      } else {
        sessions
          ..add({'subject': examGoal, 'task': 'Genel tekrar ve konu özeti'})
          ..add({'subject': examGoal, 'task': 'Hedefli deneme ve sonuç analizi'});
      }
    }

    final pendingCount = weekPlan.where((entry) => !entry.done).length;
    if (pendingCount > 0) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Mevcut haftalık plan'),
          content: Text('$pendingCount tamamlanmamış görev mevcut. Yeni plan oluşturulduğunda bunlar kaldırılacak; tamamlanan görevler korunacak.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('İptal')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Planı yenile')),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }

    final studyCapacity = dailyMinutes * studyDays;
    final generated = <WeekPlanEntry>[];
    final dayMinutes = List<int>.filled(studyDays, 0);
    for (var i = 0; i < sessions.length; i++) {
      var placed = false;
      for (var offset = 0; offset < studyDays && !placed; offset++) {
        final dayIndex = (i + offset) % studyDays;
        if (dayMinutes[dayIndex] + 30 <= dailyMinutes) {
          generated.add(WeekPlanEntry(
            selectedStudyDays[dayIndex],
            sessions[i]['subject']!,
            sessions[i]['task']!,
            30,
          ));
          dayMinutes[dayIndex] += 30;
          placed = true;
        }
      }
      if (!placed) break;
    }
    final plannedMinutes = generated.fold<int>(0, (sum, entry) => sum + entry.minutes);
    if (plannedMinutes > studyCapacity) {
      generated.removeRange(generated.length - ((plannedMinutes - studyCapacity) / 30).ceil(), generated.length);
    }
    setState(() {
      weekPlan = [
        ...weekPlan.where((entry) => entry.done),
        ...generated,
      ];
      selectedDay = selectedStudyDays.first;
    });
    await _save();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${generated.length} akıllı görev oluşturuldu; toplam çalışma hedefi ${generated.fold<int>(0, (sum, entry) => sum + entry.minutes)} dakika.')),
    );
  }


  Future<void> _rebalanceWeekPlan() async {
    const days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final pending = weekPlan.where((e) => !e.done).toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Yeniden dağıtılacak tamamlanmamış görev yok.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Programı yeniden dengele'),
        content: Text('${pending.length} tamamlanmamış görev, seçili gün olan $selectedDay başlangıç alınarak haftaya dağıtılacak. Tamamlanan görevlerin korunacak.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Yeniden dağıt')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final start = days.indexOf(selectedDay).clamp(0, 6);
    setState(() {
      for (var i = 0; i < pending.length; i++) {
        pending[i].day = days[(start + i) % days.length];
      }
      selectedDay = days[start];
    });
    await _save();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${pending.length} görev haftalık programa yeniden dağıtıldı.')));
  }

  Widget _weeklyPlanner() {
    const days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final dayItems = weekPlan.where((e) => e.day == selectedDay).toList();
    final total = weekPlan.fold<int>(0, (sum, e) => sum + e.minutes);
    final done = weekPlan.where((e) => e.done).fold<int>(0, (sum, e) => sum + e.minutes);
    return ListView(padding: const EdgeInsets.all(16), children: [
      _sectionTitle('Haftalık çalışma programı'),
      const Text('Haftanın günlerine ders ve konu ekle; tamamladıklarını işaretle.', style: TextStyle(color: Colors.blueGrey)),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Haftalık plan: $done / $total dakika tamamlandı', style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 8),
      ]))),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: days.map((d) => ChoiceChip(
          visualDensity: VisualDensity.compact,
          label: Text(d),
          selected: selectedDay == d,
          onSelected: (_) => setState(() => selectedDay = d),
        )).toList(),
      ),
      const SizedBox(height: 12),
      if (dayItems.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Bu gün için plan yok. Yeni görev ekleyebilirsin.'))),
      ...dayItems.map((e) => Card(child: CheckboxListTile(value: e.done, onChanged: (v) { setState(() => e.done = v ?? false); _save(); }, title: Text(e.task, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${e.subject} · ${e.minutes} dakika'), secondary: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () { setState(() => weekPlan.remove(e)); _save(); })))),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _rebalanceWeekPlan,
        icon: const Icon(Icons.shuffle),
        label: const Text('Tamamlanmayan görevleri yeniden dağıt'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _generateSmartPlan,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Eksik konularımdan akıllı plan oluştur'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _syncWeekPlanToCloud,
        icon: const Icon(Icons.cloud_sync_outlined),
        label: const Text('Haftalık programı bulutla eşitle'),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: _addWeekEntry, icon: const Icon(Icons.add), label: const Text('Güne görev ekle')),
    ]);
  }

  Future<void> _editWeeklyGoal() async {
    final controller = TextEditingController(text: weeklyGoalHours.toString());
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Haftalık çalışma hedefi'),
      content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Saat / hafta')),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Kaydet'))],
    ));
    if (ok == true && mounted) { setState(() => weeklyGoalHours = (int.tryParse(controller.text) ?? weeklyGoalHours).clamp(1, 100).toInt()); _save(); }
    controller.dispose();
  }

  Future<void> _editDailyReminder() async {
    var hour = dailyReminderHour;
    var minute = dailyReminderMinute;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Günlük çalışma hatırlatıcı'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Her gün seçtiğin saatte KOCIO çalışma hatırlatıcısı gönderilir.', style: TextStyle(color: Colors.blueGrey)),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showTimePicker(
                  context: dialogContext,
                  initialTime: TimeOfDay(hour: hour, minute: minute),
                );
                if (picked != null) setDialogState(() {
                  hour = picked.hour;
                  minute = picked.minute;
                });
              },
              icon: const Icon(Icons.schedule),
              label: Text('${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kaydet')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        dailyReminderHour = hour;
        dailyReminderMinute = minute;
        dailyReminderEnabled = true;
      });
      await _scheduleDailyReminder(hour, minute);
      await _save();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Günlük hatırlatıcı ${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')} saatine ayarlandı.')),
        );
      }
    }
  }

  Future<void> _toggleDailyReminder(bool enabled) async {
    setState(() => dailyReminderEnabled = enabled);
    if (enabled) {
      await _scheduleDailyReminder(dailyReminderHour, dailyReminderMinute);
    } else {
      await _notificationPlugin.cancel(1001);
    }
    await _save();
  }

  Widget _focus() => ListView(padding: const EdgeInsets.all(20), children: [
    _sectionTitle('Odaklanma zamanı'),
    Align(alignment: Alignment.centerRight, child: TextButton.icon(
      onPressed: _syncFocusSessionsToCloud,
      icon: const Icon(Icons.cloud_sync_outlined),
      label: const Text('Odak geçmişini eşitle'),
    )),
    const Text('Pomodoro yöntemiyle dikkatini tek bir işe ver. 25 dakika çalış, ardından mola ver.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 28),
    Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20), child: Column(children: [
      const Icon(Icons.self_improvement, color: blue, size: 42),
      const SizedBox(height: 16),
      Text('${(focusSeconds ~/ 60).toString().padLeft(2, '0')}:${(focusSeconds % 60).toString().padLeft(2, '0')}', style: const TextStyle(color: navy, fontSize: 54, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
      const SizedBox(height: 8),
      Text(focusSeconds == 0 ? 'Oturum tamamlandı' : (focusRunning ? 'Odak oturumu sürüyor' : 'Hazır olduğunda başla'), style: const TextStyle(color: Colors.blueGrey)),
      const SizedBox(height: 24),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        FilledButton.icon(onPressed: focusSeconds == 0 ? null : _toggleFocus, icon: Icon(focusRunning ? Icons.pause : Icons.play_arrow), label: Text(focusRunning ? 'Duraklat' : 'Başlat')),
        const SizedBox(width: 10),
        OutlinedButton.icon(onPressed: () { focusTicker?.cancel(); setState(() { focusRunning = false; focusSeconds = 25 * 60; }); }, icon: const Icon(Icons.refresh), label: const Text('Sıfırla')),
      ]),
    ]))),
    const SizedBox(height: 14),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Haftalık odak hedefi', style: TextStyle(fontWeight: FontWeight.w800, color: navy)), TextButton(onPressed: _editWeeklyGoal, child: const Text('Düzenle'))]), Text('${(weeklyFocusMinutes / 60).toStringAsFixed(1)} / $weeklyGoalHours saat', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 20)), const SizedBox(height: 8), LinearProgressIndicator(value: (weeklyFocusMinutes / (weeklyGoalHours * 60)).clamp(0, 1).toDouble(), minHeight: 8), const SizedBox(height: 6), Text('Son 7 günde tamamlanan odak oturumları: ${focusSessions.where((e) { final d = DateTime.tryParse(e.date); return d != null && DateTime.now().difference(d).inDays < 7 && !d.isAfter(DateTime.now()); }).length}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12))]))),
    const SizedBox(height: 14),
    Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            value: dailyReminderEnabled,
            onChanged: _toggleDailyReminder,
            secondary: const Icon(Icons.notifications_active_outlined, color: blue),
            title: const Text('Günlük çalışma hatırlatıcısı', style: TextStyle(color: navy, fontWeight: FontWeight.w800)),
            subtitle: Text(dailyReminderEnabled
                ? 'Her gün ${dailyReminderHour.toString().padLeft(2, '0')}:${dailyReminderMinute.toString().padLeft(2, '0')}'
                : 'Hatırlatıcı kapalı'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _editDailyReminder,
              icon: const Icon(Icons.schedule),
              label: const Text('Hatırlatma saatini ayarla'),
            ),
          ),
        ],
      ),
    ),
    _sectionTitle('Odak geçmişim'),
    if (focusSessions.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('Henüz tamamlanmış odak oturumu yok.'))),
    ...focusSessions.take(8).map((e) => Card(child: ListTile(leading: const Icon(Icons.check_circle, color: blue), title: Text('${e.minutes} dakika odak çalışması'), subtitle: Text(e.date.replaceFirst('T', ' ').substring(0, 16))))),
    const Card(child: ListTile(leading: Icon(Icons.tips_and_updates_outlined, color: blue), title: Text('Küçük ipucu'), subtitle: Text('Telefon bildirimlerini kapat ve bu oturum boyunca tek bir göreve odaklan.'))),
  ]);



  void _toggleCoachAssignment(CoachAssignment assignment, bool done) {
    setState(() {
      assignment.done = done;
      assignment.completedAt = done ? DateTime.now().toIso8601String() : null;
    });
    _save();
  }

  Future<void> _addCoachFeedback() async {
    final coach = TextEditingController();
    final feedback = TextEditingController();
    final action = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Koç geri bildirimi ekle'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: coach, decoration: const InputDecoration(labelText: 'Koç adı (isteğe bağlı)')),
          TextField(controller: feedback, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Görüşme notu')),
          TextField(controller: action, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Kararlaştırılan sonraki adım')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kaydet')),
        ],
      ),
    );
    if (saved == true && mounted) {
      if (feedback.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görüşme notu boş bırakılamaz.')));
      } else {
        setState(() => coachFeedbacks.insert(0, CoachFeedback(
          coach.text.trim().isEmpty ? 'Koç' : coach.text.trim(),
          feedback.text.trim(), action.text.trim(), DateTime.now().toIso8601String(),
        )));
        _save();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç geri bildirimi kaydedildi.')));
      }
    }
    coach.dispose(); feedback.dispose(); action.dispose();
  }

  void _toggleCoachAction(CoachFeedback entry, bool value) {
    setState(() => entry.actionDone = value);
    _save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(value ? 'Koçunla belirlediğin adım tamamlandı.' : 'Adım yeniden bekliyor olarak işaretlendi.'),
    ));
  }

  Future<void> _deleteCoachFeedback(int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Geri bildirim silinsin mi?'),
        content: const Text('Bu kayıt öğrenci cihazından kaldırılacak.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Sil')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() => coachFeedbacks.removeAt(index));
      _save();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim silindi.')));
    }
  }

  String _buildProgressReport() {
    final completedWeek = weekPlan.where((e) => e.done).length;
    final latestExams = exams.take(3).toList();
    final followUps = coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).toList();
    final completedFollowUps = followUps.where((e) => e.actionDone).length;
    final pendingFollowUps = followUps.length - completedFollowUps;
    final followUpLines = followUps.isEmpty
        ? 'Koç tarafından takip adımı belirlenmedi.'
        : followUps.take(10).map((e) => '- [${e.actionDone ? 'TAMAMLANDI' : 'BEKLİYOR'}] ${e.nextAction} · ${e.coach}').join('\\n');
    final topicLines = topics.take(8).map((t) => '- ${t.subject}: ${t.topic} (%${t.percent}${t.completed ? ', tamamlandı' : ''})').join('\\n');
    final examLines = latestExams.isEmpty
        ? 'Henüz deneme kaydı yok.'
        : latestExams.map((e) => '- ${e.name} (${e.date}): ${e.net.toStringAsFixed(2)} net').join('\\n');
    return [
      'KOCIO | ÖĞRENCİ GELİŞİM RAPORU',
      'Öğrenci: $student',
      'Öğrenci kayıt kodu: $studentId',
      'Kurum: ${institutionName.isEmpty ? 'Belirtilmedi' : institutionName}',
      'Sorumlu koç: ${coachName.isEmpty ? 'Atanmadı' : coachName}',
      'Hedef sınav: ${examGoal.isEmpty ? 'Henüz seçilmedi' : examGoal}',
      'Hedef: $targetNote',
      '',
      'GÜNLÜK ÇALIŞMA',
      'Tamamlanan görev: $completed / ${tasks.length}',
      'Tamamlanan görev süresi: $minutes dakika',
      '',
      'HAFTALIK PROGRAM',
      'Tamamlanan görev: $completedWeek / ${weekPlan.length}',
      'Tamamlanan süre: ${weekPlan.where((e) => e.done).fold<int>(0, (s, e) => s + e.minutes)} / ${weekPlan.fold<int>(0, (s, e) => s + e.minutes)} dakika',
      '',
      'KONU İLERLEMESİ',
      topicLines.isEmpty ? 'Konu kaydı yok.' : topicLines,
      '',
      'SON DENEMELER',
      examLines,
      '',
      'KOCIO KOÇ DEĞERLENDİRMESİ',
      coachingIntervention,
      '',
      'ÖĞRENCİNİN KOÇ GÖRÜŞME GÜNDEMİ',
      coachAgenda.isEmpty ? 'Öğrenci henüz görüşme gündemi oluşturmadı.' : coachAgenda.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join('\\n'),
      '',
      'KOÇ TARAFINDAN ATANAN GÖREVLER',
      coachAssignments.isEmpty ? 'Atanmış görev yok.' : coachAssignments.map((e) => '- [${e.done ? 'TAMAMLANDI' : 'BEKLİYOR'}] ${e.title} · ${e.subject} · ${e.minutes} dk · Son tarih: ${e.dueDate}').join('\\n'),
      '',
      'KOÇ GERİ BİLDİRİMLERİ',
      coachFeedbacks.isEmpty ? 'Henüz koç geri bildirimi girilmedi.' : coachFeedbacks.take(5).map((e) => '- ${e.date} · ${e.coach}: ${e.feedback} ${e.nextAction.isEmpty ? '' : '| Sonraki adım: ${e.nextAction}'}').join('\\n'),
      '',
      'KOÇ TARAFINDAN VERİLEN TAKİP ADIMLARI',
      'Tamamlanan: $completedFollowUps · Bekleyen: $pendingFollowUps',
      followUpLines,
      '',
      'SON KOÇ MÜDAHALELERİ',
      coachingHistory.isEmpty ? 'Henüz koç müdahalesi kaydedilmedi.' : coachingHistory.take(5).join('\\n'),
      '',
      'Not: Bu rapor uygulamadaki kayıtlar kullanılarak otomatik oluşturulmuştur. Koç ile paylaşmak için raporu kopyalayın; otomatik gönderim ve ortak sunucu eşitlemesi henüz etkin değildir.'
    ].join('\\n');
  }

  Future<void> _copyProgressReport() async {
    await Clipboard.setData(ClipboardData(text: _buildProgressReport()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Öğrenci gelişim raporu panoya kopyalandı.')),
      );
    }
  }

  Widget _notes() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Öğrenci gelişim raporu'),
    const Text('Deneme, konu, çalışma ve koç değerlendirmesini tek raporda topla.' , style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 10),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(student, style: const TextStyle(fontWeight: FontWeight.w900, color: navy, fontSize: 17)),
      Text('Hedef: $examGoal · Günlük görev: $completed / ${tasks.length}', style: const TextStyle(color: Colors.blueGrey)),
      const Divider(height: 22),
      Text('Konu ortalaması: %${averageTopicProgress.round()}'),
      Text('Son denemelerin ortalama neti: ${averageRecentNet.toStringAsFixed(2)}'),
      Text('Haftalık odak: ${(weeklyFocusMinutes / 60).toStringAsFixed(1)} saat'),
      Text('Koç takip adımları: ${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty && e.actionDone).length} / ${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).length} tamamlandı'),
      Text('Bekleyen koç adımı: ${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty && !e.actionDone).length}'),
      const SizedBox(height: 8),
      Text(coachingIntervention, style: const TextStyle(color: navy)),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _copyProgressReport, icon: const Icon(Icons.copy_all), label: const Text('Raporu kopyala'))),
    ]))),
    const SizedBox(height: 14),
    _sectionTitle('Koç müdahale geçmişi'),
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('Son koç aksiyonları', style: TextStyle(color: navy, fontWeight: FontWeight.w900)),
        Text('${coachingHistory.length} kayıt', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
      ]),
      const SizedBox(height: 8),
      if (coachingHistory.isEmpty)
        const Text('Henüz koç müdahalesi kaydedilmedi. Önerileri uyguladıkça geçmiş burada oluşacak.', style: TextStyle(color: Colors.blueGrey))
      else
        ...coachingHistory.take(5).map((entry) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.history, color: blue, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(entry.replaceFirst('T', ' ').substring(0, entry.length > 16 ? 16 : entry.length) + (entry.length > 16 ? entry.substring(16) : ''), style: const TextStyle(fontSize: 12, height: 1.35))),
          ]),
        )),
    ]))),
    const SizedBox(height: 14),
    _sectionTitle('Koçtan gelen görevler'),
    const Text('Koçunun sana atadığı görevleri burada takip edebilirsin. Görev atama yetkisi koç paneline aittir. Bu sürümde ortak hesap ve sunucu eşitlemesi henüz etkin değildir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    const SizedBox(height: 8),
    if (coachAssignments.isEmpty)
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Henüz koç tarafından atanmış görev yok.', style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
        SizedBox(height: 5),
        Text('Koç hesabı ve ortak bağlantı etkinleştirildiğinde atanan görevler burada görünecek.', style: TextStyle(color: Colors.blueGrey)),
      ])))
    else
      ...coachAssignments.map((assignment) => Card(child: CheckboxListTile(
        value: assignment.done,
        onChanged: (value) => _toggleCoachAssignment(assignment, value ?? false),
        title: Text(assignment.title, style: TextStyle(color: navy, fontWeight: FontWeight.w800, decoration: assignment.done ? TextDecoration.lineThrough : null)),
        subtitle: Text('${assignment.subject} · ${assignment.minutes} dk · Son tarih: ${assignment.dueDate} · ${assignment.assignedBy}'),
        controlAffinity: ListTileControlAffinity.leading,
      ))),
    const SizedBox(height: 14),
    _sectionTitle('Koç geri bildirimleri'),
    const Text('Koç görüşmesinden sonra alınan notları ve kararlaştırılan adımları kaydet.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    const SizedBox(height: 8),
    SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _openCloudChatForMe, icon: const Icon(Icons.chat_outlined), label: const Text('Koçumla sohbet'))),
    const SizedBox(height: 8),
    SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _addCoachFeedback, icon: const Icon(Icons.rate_review_outlined), label: const Text('Geri bildirim kaydet'))),
    if (coachFeedbacks.isEmpty)
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('Henüz koç geri bildirimi yok.', style: TextStyle(color: Colors.blueGrey))))
    else
      ...coachFeedbacks.take(5).map((entry) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.verified_user_outlined, color: blue, size: 18),
          const SizedBox(width: 7),
          Expanded(child: Text(entry.coach, style: const TextStyle(color: navy, fontWeight: FontWeight.w900))),
          Text(entry.date.length >= 10 ? entry.date.substring(0, 10) : entry.date, style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
          IconButton(tooltip: 'Geri bildirimi sil', visualDensity: VisualDensity.compact, onPressed: () => _deleteCoachFeedback(coachFeedbacks.indexOf(entry)), icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19)),
        ]),
        const SizedBox(height: 8), Text(entry.feedback),
        if (entry.nextAction.isNotEmpty) ...[
          const Divider(height: 18),
          const Text('SONRAKİ ADIM', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900)),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: entry.actionDone,
            onChanged: (value) => _toggleCoachAction(entry, value ?? false),
            title: Text(entry.nextAction, style: TextStyle(color: navy, decoration: entry.actionDone ? TextDecoration.lineThrough : null)),
            subtitle: Text(entry.actionDone ? 'Tamamlandı' : 'Takip bekliyor'),
          ),
        ],
      ])))),
    const SizedBox(height: 14),
    _sectionTitle('Koç görüşme gündemim'),
    const Text('Koçunla görüşürken ele almak istediğin konuları hazırla. Bu liste şu anda yalnızca bu cihazda saklanır; henüz koça otomatik gönderilmez.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    const SizedBox(height: 8),
    TextField(controller: coachAgendaController, minLines: 2, maxLines: 3, decoration: const InputDecoration(hintText: 'Örn. Matematik netlerimdeki düşüşü değerlendirmek istiyorum.', border: OutlineInputBorder())),
    const SizedBox(height: 8),
    Row(children: [
      Expanded(child: FilledButton.icon(
        onPressed: () {
          final value = coachAgendaController.text.trim();
          if (value.isEmpty) return;
          setState(() { coachAgenda.insert(0, value); coachAgendaController.clear(); });
          _save();
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görüşme gündemine eklendi.')));
        },
        icon: const Icon(Icons.add),
        label: const Text('Gündeme ekle'),
      )),
      const SizedBox(width: 8),
      IconButton.filledTonal(
        tooltip: 'Gündemi kopyala',
        onPressed: coachAgenda.isEmpty ? null : () {
          Clipboard.setData(ClipboardData(text: 'KOCIO · KOÇ GÖRÜŞME GÜNDEMİ\\n' + coachAgenda.map((e) => '• $e').join('\\n')));
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görüşme gündemi kopyalandı.')));
        },
        icon: const Icon(Icons.copy),
      ),
    ]),
    if (coachAgenda.isNotEmpty) ...[
      const SizedBox(height: 8),
      ...coachAgenda.asMap().entries.map((entry) => Card(
        child: ListTile(
          leading: const Icon(Icons.chat_bubble_outline, color: blue),
          title: Text(entry.value),
          trailing: IconButton(
            tooltip: 'Gündemden çıkar',
            icon: const Icon(Icons.close),
            onPressed: () { setState(() => coachAgenda.removeAt(entry.key)); _save(); },
          ),
        ),
      )),
    ],
    const SizedBox(height: 14),
    _sectionTitle('Koç notlarım'),
    TextField(controller: noteController, minLines: 2, maxLines: 4, decoration: const InputDecoration(hintText: 'Yeni notunu yaz...', border: OutlineInputBorder())),
    const SizedBox(height: 8),
    Row(children: [
      Expanded(child: FilledButton.icon(onPressed: () {
        final value = noteController.text.trim();
        if (value.isEmpty) return;
        setState(() { notes.insert(0, StudentNote(value)); noteController.clear(); });
        _save();
      }, icon: const Icon(Icons.add), label: const Text('Not ekle'))),
      const SizedBox(width: 8),
      OutlinedButton.icon(onPressed: _syncStudentNotesToCloud, icon: const Icon(Icons.cloud_sync_outlined), label: const Text('Eşitle')),
    ]),
    const SizedBox(height: 12),
    ...notes.map((note) => Dismissible(
      key: ValueKey(note.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) async {
        setState(() => notes.removeWhere((item) => item.id == note.id));
        _save();
        final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
        if (user != null) {
          try {
            await Supabase.instance.client.from('student_notes')
                .delete().eq('student_user_id', user.id).eq('client_key', note.id);
          } catch (_) { /* Local deletion remains available offline. */ }
        }
      },
      background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), color: Colors.red.shade100, child: const Icon(Icons.delete_outline, color: Colors.red)),
      child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(note.content))),
    )),
  ]);
}).hasMatch(email.text.trim())
                  ? null : () => Navigator.pop(dialogContext, true),
              child: const Text('Davet oluştur'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) {
      name.dispose();
      email.dispose();
      return;
    }
    setState(() => _studentExcelLoading = true);
    try {
      final invite = {
        'email': email.text.trim().toLowerCase(),
        'display_name': name.text.trim(),
        if (selectedClassId != null && selectedClassId!.isNotEmpty) 'class_id': selectedClassId,
      };
      final response = await Supabase.instance.client.rpc(
        'create_institution_student_invites',
        params: {'p_institution_id': adminInstitutionId, 'p_invites': [invite]},
      );
      final results = List<Map<String, dynamic>>.from(response['results'] as List);
      final created = results.where((row) => row['status'] == 'created').toList();
      if (created.isEmpty) {
        final message = results.isEmpty ? 'Davet oluşturulamadı.' : (results.first['message'] ?? results.first['status'] ?? 'Davet oluşturulamadı.').toString();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      } else if (mounted) {
        final row = created.first;
        final code = row['invite_code'].toString();
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Öğrenci daveti hazır'),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(row['display_name']?.toString() ?? name.text.trim(), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(row['email']?.toString() ?? email.text.trim()),
              const SizedBox(height: 12),
              SelectableText(code, textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
              const SizedBox(height: 8),
              const Text('Bu kodu öğrenciye ilet. Kod 7 gün geçerlidir ve yalnızca belirtilen e-posta hesabıyla kullanılabilir.'),
            ]),
            actions: [
              TextButton(onPressed: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (dialogContext.mounted) Navigator.pop(dialogContext);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodu kopyalandı.')));
              }, child: const Text('Kodu kopyala')),
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            ],
          ),
        );
        await _loadInstitutionAdminData();
      }
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Öğrenci daveti oluşturulamadı: ${e.message}')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İşlem tamamlanamadı: $e')));
    } finally {
      name.dispose();
      email.dispose();
      if (mounted) setState(() => _studentExcelLoading = false);
    }
  }

  Future<void> _submitStudentExcelInvites(String? classId) async {
    if (adminInstitutionId == null) return;
    final rows = _studentExcelRows.where((r) => r['error'] == null).map((r) => {
      'email': r['email'], 'display_name': r['display_name'],
      if (classId != null) 'class_id': classId,
    }).toList();
    setState(() => _studentExcelLoading = true);
    try {
      final response = await Supabase.instance.client.rpc(
        'create_institution_student_invites',
        params: {'p_institution_id': adminInstitutionId, 'p_invites': rows});
      final results = List<Map<String, dynamic>>.from(response['results'] as List);
      if (!mounted) return;
      final codes = results.where((r) => r['status'] == 'created').map((r) =>
        r['display_name'].toString() + ' (' + r['email'].toString() + '): ' + r['invite_code'].toString()).join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Öğrenci davet sonuçları'),
          content: SizedBox(width: 480, child: SingleChildScrollView(child: SelectableText(
            codes.isEmpty ? 'Yeni davet oluşturulmadı. Bekleyen davetler zaten mevcut olabilir.' : codes))),
          actions: [
            if (codes.isNotEmpty) TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: codes));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet listesi kopyalandı.')));
              },
              child: const Text('Tüm kodları kopyala')),
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
          ],
        ),
      );
      await _loadInstitutionAdminData();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Toplu aktarım yapılamadı: ' + e.message)));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Aktarım hatası: ' + e.toString())));
    } finally {
      if (mounted) setState(() => _studentExcelLoading = false);
    }
  }

  Future<void> _createInstitutionClass() async {
    final name = TextEditingController();
    final grade = TextEditingController();
    final section = TextEditingController();
    final year = TextEditingController(text: '2026-2027');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yeni sınıf / şube oluştur'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, maxLength: 120, decoration: const InputDecoration(labelText: 'Sınıf adı', hintText: 'Örn. 12. Sınıf TYT')),
            Row(children: [
              Expanded(child: TextField(controller: grade, maxLength: 40, decoration: const InputDecoration(labelText: 'Kademe / sınıf', hintText: '12. Sınıf'))),
              const SizedBox(width: 10),
              Expanded(child: TextField(controller: section, maxLength: 40, decoration: const InputDecoration(labelText: 'Şube', hintText: 'A'))),
            ]),
            TextField(controller: year, maxLength: 20, decoration: const InputDecoration(labelText: 'Eğitim öğretim yılı')),
          ])),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            if (name.text.trim().isEmpty || year.text.trim().length < 4 || adminInstitutionId == null) {
              ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('Sınıf adı ve eğitim öğretim yılı zorunludur.')));
              return;
            }
            try {
              await Supabase.instance.client.from('institution_classes').insert({
                'institution_id': adminInstitutionId,
                'name': name.text.trim(),
                'grade_level': grade.text.trim(),
                'section': section.text.trim(),
                'academic_year': year.text.trim(),
                'created_by': Supabase.instance.client.auth.currentUser!.id,
              });
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            } on PostgrestException catch (e) {
              if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text(e.code == '23505' ? 'Bu eğitim yılı için aynı sınıf ve şube zaten var.' : e.message)));
            }
          }, child: const Text('Sınıfı oluştur')),
        ],
      ),
    );
    name.dispose(); grade.dispose(); section.dispose(); year.dispose();
    if (saved == true && mounted) {
      await _loadInstitutionAdminData();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Sınıf oluşturuldu.')));
    }
  }

  Future<void> _manageInstitutionClassMembers(Map<String, dynamic> classItem) async {
    final classId = classItem['id'] as String;
    final institutionId = adminInstitutionId;
    if (institutionId == null) return;
    final existingRows = await Supabase.instance.client.from('institution_class_members')
        .select('id,user_id,role').eq('class_id', classId);
    final existing = List<Map<String, dynamic>>.from(existingRows);
    final selectedStudents = existing.where((e) => e['role'] == 'student').map((e) => e['user_id'] as String).toSet();
    final selectedCoaches = existing.where((e) => e['role'] == 'coach').map((e) => e['user_id'] as String).toSet();
    final initialStudents = Set<String>.from(selectedStudents);
    final initialCoaches = Set<String>.from(selectedCoaches);
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
        title: Text('${classItem['name']} · Üyeleri yönet'),
        content: SizedBox(
          width: 480,
          height: 460,
          child: ListView(children: [
            const Text('ÖĞRENCİLER', style: TextStyle(fontWeight: FontWeight.w900, color: navy)),
            ...institutionStudents.map((student) {
              final id = student['id'] as String;
              return CheckboxListTile(
                dense: true, value: selectedStudents.contains(id),
                title: Text(student['display_name']?.toString().isNotEmpty == true ? student['display_name'].toString() : 'İsimsiz öğrenci'),
                onChanged: (value) => refresh(() { if (value == true) { selectedStudents.add(id); } else { selectedStudents.remove(id); } }),
              );
            }),
            const Divider(),
            const Text('KOÇLAR', style: TextStyle(fontWeight: FontWeight.w900, color: navy)),
            ...institutionCoaches.map((coach) {
              final id = coach['id'] as String;
              return CheckboxListTile(
                dense: true, value: selectedCoaches.contains(id),
                title: Text(coach['display_name']?.toString().isNotEmpty == true ? coach['display_name'].toString() : 'İsimsiz koç'),
                onChanged: (value) => refresh(() { if (value == true) { selectedCoaches.add(id); } else { selectedCoaches.remove(id); } }),
              );
            }),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            try {
              final client = Supabase.instance.client;
              final removed = existing.where((e) =>
                (e['role'] == 'student' && !selectedStudents.contains(e['user_id'])) ||
                (e['role'] == 'coach' && !selectedCoaches.contains(e['user_id'])));
              for (final row in removed) {
                await client.from('institution_class_members').delete().eq('id', row['id']);
              }
              final additions = <Map<String, dynamic>>[
                ...selectedStudents.difference(initialStudents).map((id) => {'class_id': classId, 'institution_id': institutionId, 'user_id': id, 'role': 'student'}),
                ...selectedCoaches.difference(initialCoaches).map((id) => {'class_id': classId, 'institution_id': institutionId, 'user_id': id, 'role': 'coach'}),
              ];
              if (additions.isNotEmpty) await client.from('institution_class_members').insert(additions);
              if (dialogContext.mounted) Navigator.pop(dialogContext, true);
            } catch (error) {
              if (dialogContext.mounted) ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('Sınıf üyeleri kaydedilemedi: $error')));
            }
          }, child: const Text('Üyeleri kaydet')),
        ],
      )),
    );
    if (saved == true && mounted) await _loadInstitutionAdminData();
  }

  Future<void> _createInstitutionInvite() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce kurum yöneticisi hesabıyla giriş yapmalısın.')));
      return;
    }
    String role = 'student';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
        title: const Text('Kurum davet kodu oluştur'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Kod 7 gün geçerlidir ve yalnızca bir kişi tarafından kullanılabilir.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: role,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Üye türü'),
            items: const [
              DropdownMenuItem(value: 'student', child: Text('Öğrenci')),
              DropdownMenuItem(value: 'coach', child: Text('Koç')),
              DropdownMenuItem(value: 'parent', child: Text('Veli')),
            ],
            onChanged: (value) => refresh(() => role = value ?? 'student'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            try {
              if (adminInstitutionId == null) throw Exception('Önce kurum verilerini yükle.');
              final code = await Supabase.instance.client.rpc('create_institution_invite_for_workspace', params: {'p_institution_id': adminInstitutionId, 'p_role': role});
              if (!dialogContext.mounted) return;
              Navigator.pop(dialogContext);
              await _loadInstitutionAdminData();
              await showDialog<void>(context: context, builder: (codeContext) => AlertDialog(
                title: const Text('Davet kodun hazır'),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText(code.toString(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
                  const SizedBox(height: 10),
                  const Text('Bu kodu ilgili kişiye gönder. Kod 7 gün sonra sona erer ve tek kullanımlıktır.'),
                ]),
                actions: [
                  TextButton(onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code.toString()));
                    if (codeContext.mounted) Navigator.pop(codeContext);
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodu kopyalandı.')));
                  }, child: const Text('Kodu kopyala')),
                  TextButton(onPressed: () => Navigator.pop(codeContext), child: const Text('Kapat')),
                ],
              ));
            } on PostgrestException catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet kodu oluşturulamadı: ${e.message}')));
            }
          }, child: const Text('Kod oluştur')),
        ],
      )),
    );
  }


  Future<void> _revokeInstitutionInvite(Map<String, dynamic> invite) async {
    final institutionId = adminInstitutionId;
    if (institutionId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Daveti iptal et?'),
        content: const Text('Bu kod artık kullanılamayacak. İşlem geri alınamaz.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('İptal et')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await Supabase.instance.client.rpc('revoke_institution_invite', params: {
        'p_institution_id': institutionId,
        'p_invite_id': invite['id'],
      });
      await _loadInstitutionAdminData();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet iptal edildi.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet iptal edilemedi: ${e.message}')));
    }
  }

  Future<void> _redeemInstitutionInvite() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodunu kullanmak için önce hesabına giriş yap.')));
      return;
    }
    final controller = TextEditingController();
    try {
      final code = await showDialog<String>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Kurum davet koduna katıl'),
        content: TextField(controller: controller, textCapitalization: TextCapitalization.characters, maxLength: 32, decoration: const InputDecoration(labelText: 'Davet kodu', hintText: 'Örn. A1B2C3D4E5F6')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('Katıl')),
        ],
      ));
      if (code == null || code.isEmpty) return;
      final result = await Supabase.instance.client.rpc('redeem_institution_invite', params: {'p_code': code});
      final role = (result is Map ? result['role'] : null)?.toString() ?? 'member';
      await _syncProfileToCloud();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Kuruma başarıyla katıldın. Rolün: ${role == 'coach' ? 'Koç' : role == 'parent' ? 'Veli' : 'Öğrenci'}')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet kodu kullanılamadı: ${e.message}')));
    } finally {
      controller.dispose();
    }
  }


  Future<void> _showIndependentCoachConnections() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final result = await client.rpc('get_independent_student_coaches');
      final coaches = (result as List)
          .map((row) => Map<String, dynamic>.from(row as Map))
          .toList();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Koç bağlantılarım'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Onay verdiğin bağımsız koçlar burada görünür. İstediğin koçun erişimini istediğin zaman iptal edebilirsin.'),
                const SizedBox(height: 10),
                if (coaches.isEmpty)
                  const Text('Henüz bağlı bir koçun yok.', style: TextStyle(color: Colors.blueGrey)),
                ...coaches.map((coach) {
                  final coachId = coach['coach_id'].toString();
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(child: Icon(Icons.workspace_premium_outlined)),
                    title: Text((coach['coach_name'] ?? 'Koç').toString()),
                    trailing: IconButton(
                      tooltip: 'Erişimi iptal et',
                      icon: const Icon(Icons.link_off, color: Colors.redAccent),
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: dialogContext,
                          builder: (confirmContext) => AlertDialog(
                            title: const Text('Koç erişimini iptal et?'),
                            content: const Text('Bu koç artık çalışma bilgilerine erişemez. Daha sonra yeniden davet koduyla bağlanabilirsin.'),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('Vazgeç')),
                              FilledButton(
                                style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
                                onPressed: () => Navigator.pop(confirmContext, true),
                                child: const Text('Erişimi iptal et'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed != true) return;
                        try {
                          await client.rpc('revoke_independent_coach_consent', params: {'p_coach_user_id': coachId});
                          if (!mounted) return;
                          Navigator.pop(dialogContext);
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç erişimi iptal edildi.')));
                          _showIndependentCoachConnections();
                        } on PostgrestException catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erişim iptal edilemedi: ${e.message}')));
                        }
                      },
                    ),
                  );
                }),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(dialogContext);
                _manageIndependentCoachLink();
              },
              icon: const Icon(Icons.add_link),
              label: const Text('Koç ekle'),
            ),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koç bağlantıları yüklenemedi: ${e.message}')));
    }
  }

  Future<void> _manageIndependentCoachLink() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    if (widget.initialRole == 'coach') {
      try {
        final code = await client.rpc('create_independent_coach_invite');
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Öğrenci davet kodun hazır'),
            content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Kodu öğrenciyle paylaş. Öğrenci kabul etmeden hesabına erişemezsin.'),
              const SizedBox(height: 14),
              SelectableText(code.toString(), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
              const SizedBox(height: 8),
              const Text('Kod 7 gün geçerlidir ve tek kullanımlıktır.'),
            ]),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () => Clipboard.setData(ClipboardData(text: code.toString())),
                icon: const Icon(Icons.copy), label: const Text('Kodu kopyala'),
              ),
            ],
          ),
        );
      } on PostgrestException catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet oluşturulamadı: ${e.message}')));
      }
      return;
    }

    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Koç davet kodu'),
        content: TextField(
          controller: controller,
          textCapitalization: TextCapitalization.characters,
          maxLength: 12,
          decoration: const InputDecoration(labelText: '12 karakterli kod', hintText: 'Örn. A1B2C3D4E5F6'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim().toUpperCase()), child: const Text('Bağlan')),
        ],
      ),
    );
    controller.dispose();
    if (code == null || code.length != 12) return;
    try {
      await client.rpc('accept_independent_coach_invite', params: {'p_code': code});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç bağlantısı onaylandı.')));
        _showIndependentCoachConnections();
      }
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koç bağlantısı kurulamadı: ${e.message}')));
    }
  }

  Future<void> _showGuardianConnections() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final consents = await client.from('guardian_student_consents')
          .select('parent_user_id,created_at')
          .eq('student_user_id', user.id)
          .eq('status', 'active');
      final parentIds = (consents as List).map((row) => row['parent_user_id'].toString()).toList();
      final profiles = parentIds.isEmpty ? <dynamic>[] :
          await client.from('profiles').select('id,display_name').inFilter('id', parentIds);
      final names = {for (final p in profiles) p['id'].toString(): (p['display_name'] ?? 'Veli').toString()};
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Veli bağlantılarım'),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Bağlantı verdiğin veliler burada görünür. Erişimi istediğin zaman iptal edebilirsin.'),
              const SizedBox(height: 10),
              if (parentIds.isEmpty) const Text('Henüz onaylı veli bağlantın yok.', style: TextStyle(color: Colors.blueGrey)),
              ...parentIds.map((parentId) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.family_restroom)),
                title: Text(names[parentId] ?? 'Veli hesabı'),
                trailing: IconButton(
                  tooltip: 'Erişimi iptal et',
                  icon: const Icon(Icons.link_off, color: Colors.redAccent),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: dialogContext,
                      builder: (confirmContext) => AlertDialog(
                        title: const Text('Veli erişimini iptal et?'),
                        content: const Text('Bu veli artık öğrenci bilgilerine erişemez.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(confirmContext, false), child: const Text('Vazgeç')),
                          FilledButton(onPressed: () => Navigator.pop(confirmContext, true), child: const Text('Erişimi iptal et')),
                        ],
                      ),
                    );
                    if (confirmed != true) return;
                    try {
                      await client.rpc('revoke_guardian_student_consent', params: {'p_parent_user_id': parentId});
                      if (!dialogContext.mounted) return;
                      Navigator.pop(dialogContext);
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli erişimi iptal edildi.')));
                      await _showGuardianConnections();
                    } on PostgrestException catch (e) {
                      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Erişim iptal edilemedi: ${e.message}')));
                    }
                  },
                ),
              )),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(
              onPressed: () async {
                try {
                  final code = await client.rpc('create_guardian_link_invite');
                  if (!dialogContext.mounted) return;
                  Navigator.pop(dialogContext);
                  await showDialog<void>(
                    context: context,
                    builder: (codeContext) => AlertDialog(
                      title: const Text('Veli davet kodun hazır'),
                      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Kodu veli hesabında kullanmasını istediğin kişiyle paylaş. Onay verilmeden bilgiler paylaşılmaz.'),
                        const SizedBox(height: 14),
                        SelectableText(code.toString(), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: 2, color: navy)),
                        const SizedBox(height: 8),
                        const Text('Kod 7 gün geçerlidir ve tek kullanımlıktır.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
                      ]),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(codeContext), child: const Text('Kapat')),
                        FilledButton.icon(onPressed: () {
                          Clipboard.setData(ClipboardData(text: code.toString()));
                          Navigator.pop(codeContext);
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Davet kodu kopyalandı.')));
                        }, icon: const Icon(Icons.copy), label: const Text('Kodu kopyala')),
                      ],
                    ),
                  );
                } on PostgrestException catch (e) {
                  if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Davet oluşturulamadı: ${e.message}')));
                }
              },
              icon: const Icon(Icons.add_link),
              label: const Text('Veli davet et'),
            ),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Veli bağlantıları alınamadı: ${e.message}')));
    }
  }

  Future<void> _manageGuardianLink() async {
    final client = supabaseConfigured ? Supabase.instance.client : null;
    final user = client?.auth.currentUser;
    if (client == null || user == null) return;
    if (widget.initialRole == 'student') {
      await _showGuardianConnections();
      return;
    }
    if (widget.initialRole == 'parent') {
      final controller = TextEditingController();
      final code = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Öğrenci davet kodunu gir'),
          content: TextField(controller: controller, autofocus: true, maxLength: 12, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: '12 karakterli davet kodu')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim().toUpperCase()), child: const Text('Bağlan')),
          ],
        ),
      );
      controller.dispose();
      if (code == null || code.length != 12) return;
      try {
        await client.rpc('accept_guardian_link_invite', params: {'p_code': code});
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci bağlantısı onaylandı. Öğrencinin paylaştığı bilgilere erişebilirsin.')));
        await _openParentReports();
      } on PostgrestException catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bağlantı kurulamadı: ${e.message}')));
      }
    }
  }

  Future<void> _openParentReports() async {
    final client = supabaseConfigured ? Supabase.instance.client : null;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli raporlarını görmek için veli hesabınla giriş yapmalısın.')));
      return;
    }
    try {
      final parentMembership = await client
          .from('memberships')
          .select('id')
          .eq('user_id', user.id)
          .eq('role', 'parent')
          .eq('status', 'active')
          .limit(1);
      final isIndependentParent = (parentMembership as List).isEmpty;
      final response = isIndependentParent
          ? await client.rpc('get_consented_student_reports')
          : await client.rpc('get_guardian_student_reports');
      final reports = List<Map<String, dynamic>>.from((response as List).map((row) => Map<String, dynamic>.from(row as Map)));
      if (!mounted) return;
      if (reports.isEmpty) {
        final emptyMessage = isIndependentParent
            ? 'Henüz onaylı öğrenci bağlantın yok. Öğrenciden veli davet kodu iste.'
            : 'Kurumunda henüz sana eşleştirilmiş öğrenci yok. Kurum yöneticisinden eşleştirme iste.';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(emptyMessage)));
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Veli paneli · Öğrenci raporları'),
          content: SizedBox(
            width: 520,
            child: ListView(
              shrinkWrap: true,
              children: reports.map((report) {
                final exams = List<Map<String, dynamic>>.from((report['exams'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final topics = List<Map<String, dynamic>>.from((report['topics'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final tasks = List<Map<String, dynamic>>.from((report['tasks'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final weeks = List<Map<String, dynamic>>.from((report['week_plan'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final focus = List<Map<String, dynamic>>.from((report['focus_sessions'] as List? ?? []).map((e) => Map<String, dynamic>.from(e as Map)));
                final totalFocus = focus.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
                return Card(
                  child: ExpansionTile(
                    leading: const Icon(Icons.school_outlined, color: blue),
                    title: Text((report['student_name'] ?? 'Öğrenci').toString(), style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                    subtitle: Text('Hedef: ${report['exam_goal'] ?? 'Belirtilmedi'} · Deneme: ${exams.length} · Odak: ${totalFocus} dk'),
                    children: [
                      if ((report['target_note'] as String?)?.isNotEmpty == true)
                        ListTile(title: const Text('Öğrenci hedefi'), subtitle: Text(report['target_note'] as String)),
                ListTile(title: const Text('Tüm denemelerde ders ve konu toplamı'), subtitle: Text(_formatCumulativeExamAnalysis(exams))),
                ListTile(title: const Text('Deneme ve konu analizleri'), subtitle: Text(exams.isEmpty ? 'Henüz deneme kaydı yok.' : exams.take(5).map(_formatExamReport).join('\\n\\n'))),
                      ListTile(title: const Text('Konu ilerlemesi'), subtitle: Text(topics.isEmpty ? 'Henüz konu kaydı yok.' : topics.take(12).map((e) => '${e['subject']}: ${e['topic']} · %${e['percent'] ?? 0}').join('\n'))),
                      ListTile(title: const Text('Çalışma görevleri'), subtitle: Text(tasks.isEmpty ? 'Görev kaydı yok.' : tasks.take(10).map((e) => '${e['title']} · ${e['subject']} · ${e['minutes']} dk').join('\n'))),
                      ListTile(title: const Text('Haftalık program'), subtitle: Text(weeks.isEmpty ? 'Program kaydı yok.' : weeks.take(10).map((e) => '${e['day']} · ${e['subject']} · ${e['task']} · ${e['done'] == true ? 'Tamamlandı' : 'Bekliyor'}').join('\n'))),
                      ListTile(title: const Text('Odak çalışmaları'), subtitle: Text(focus.isEmpty ? 'Odak kaydı yok.' : '${focus.length} oturum · toplam ${totalFocus} dakika')),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Veli raporları açılamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli raporları alınamadı. Bağlantını kontrol et.')));
    }
  }

  Future<void> _assignGuardianStudent() async {
    if (adminInstitutionId == null || institutionParents.isEmpty || institutionStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşleştirme için kurumda en az bir veli ve bir öğrenci bulunmalı.')));
      return;
    }
    String? parentId = institutionParents.first['id'] as String?;
    String? studentId = institutionStudents.first['id'] as String?;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, refresh) => AlertDialog(
        title: const Text('Veli-öğrenci eşleştir'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: parentId, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Veli'),
            items: institutionParents.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'Veli'),
            )).toList(),
            onChanged: (value) => refresh(() => parentId = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: studentId, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Öğrenci'),
            items: institutionStudents.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'Öğrenci'),
            )).toList(),
            onChanged: (value) => refresh(() => studentId = value),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            if (parentId == null || studentId == null) return;
            try {
              await Supabase.instance.client.from('guardian_student_links').upsert({
                'institution_id': adminInstitutionId,
                'parent_user_id': parentId,
                'student_user_id': studentId,
                'created_by': Supabase.instance.client.auth.currentUser!.id,
                'status': 'active',
              }, onConflict: 'institution_id,parent_user_id,student_user_id');
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              await _loadInstitutionAdminData();
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Veli ve öğrenci eşleştirildi.')));
            } on PostgrestException catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Eşleştirme yapılamadı: ${e.message}')));
            }
          }, child: const Text('Eşleştir')),
        ],
      )),
    );
  }

  Future<void> _assignInstitutionStudent() async {
    if (adminInstitutionId == null || institutionCoaches.isEmpty || institutionStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Atama için kurumda en az bir koç ve bir öğrenci bulunmalı.')));
      return;
    }
    String? selectedCoach = institutionCoaches.first['id'] as String?;
    String? selectedStudent = institutionStudents.first['id'] as String?;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Öğrenci koça ata'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(
            value: selectedCoach,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Koç'),
            items: institutionCoaches.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'İsimsiz koç'),
            )).toList(),
            onChanged: (value) => setDialogState(() => selectedCoach = value),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: selectedStudent,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Öğrenci'),
            items: institutionStudents.map((row) => DropdownMenuItem(
              value: row['id'] as String,
              child: Text((row['display_name'] as String?)?.isNotEmpty == true ? row['display_name'] as String : 'İsimsiz öğrenci'),
            )).toList(),
            onChanged: (value) => setDialogState(() => selectedStudent = value),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () async {
            if (selectedCoach == null || selectedStudent == null) return;
            try {
              await Supabase.instance.client.from('coach_students').upsert({
                'institution_id': adminInstitutionId,
                'coach_user_id': selectedCoach,
                'student_user_id': selectedStudent,
                'status': 'active',
              }, onConflict: 'institution_id,coach_user_id,student_user_id');
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              await _loadInstitutionAdminData();
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci koça atandı.')));
            } on PostgrestException catch (e) {
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Atama yapılamadı: ${e.message}')));
            }
          }, child: const Text('Atamayı kaydet')),
        ],
      )),
    );
  }

  Future<void> _endInstitutionAssignment(String assignmentId) async {
    try {
      await Supabase.instance.client.from('coach_students')
          .update({'status': 'ended', 'ended_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', assignmentId);
      await _loadInstitutionAdminData();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci-koç ataması sonlandırıldı.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Atama sonlandırılamadı: ${e.message}')));
    }
  }

  Future<void> _openCloudStudentDetail(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final studentId = studentRow['id'] as String?;
    if (studentId == null) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => const AlertDialog(
        content: Row(children: [CircularProgressIndicator(), SizedBox(width: 16), Expanded(child: Text('Öğrenci verileri yükleniyor...'))]),
      ),
    );
    try {
      final client = Supabase.instance.client;
      final examRows = await client.from('exam_records').select('name,taken_at,correct,wrong,empty').eq('student_user_id', studentId).order('taken_at', ascending: false).limit(10);
      final topicRows = await client.from('topic_progress').select('subject,topic,percent,completed').eq('student_user_id', studentId).order('percent', ascending: true).limit(30);
      final taskRows = await client.from('study_tasks').select('id,title,subject,minutes,status,created_at').eq('student_user_id', studentId).eq('source', 'coach').order('created_at', ascending: false).limit(30);
      final weekPlanRows = await client.from('week_plan_entries').select('day,subject,task,minutes,done').eq('student_user_id', studentId);
      final noteRows = await client.from('student_notes').select('content,updated_at').eq('student_user_id', studentId).order('updated_at', ascending: false).limit(10);
      final focusRows = await client.from('focus_sessions').select('session_date,minutes').eq('student_user_id', studentId).order('session_date', ascending: false).limit(30);
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
      if (!mounted) return;
      final exams = List<Map<String, dynamic>>.from(examRows);
      final topics = List<Map<String, dynamic>>.from(topicRows);
      final tasks = List<Map<String, dynamic>>.from(taskRows);
      final weekPlans = List<Map<String, dynamic>>.from(weekPlanRows);
      final studentNotes = List<Map<String, dynamic>>.from(noteRows);
      final focusHistory = List<Map<String, dynamic>>.from(focusRows);
      final completedTasks = tasks.where((row) => row['status'] == 'completed').length;
      final completedWeekPlans = weekPlans.where((row) => row['done'] == true).length;
      final focusMinutes = focusHistory.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      final avgTopic = topics.isEmpty ? 0.0 : topics.fold<double>(0, (sum, row) => sum + ((row['percent'] as num?)?.toDouble() ?? 0)) / topics.length;
      final avgNet = exams.isEmpty ? 0.0 : exams.fold<double>(0, (sum, row) => sum + ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4) / exams.length;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text((studentRow['display_name'] as String?)?.isNotEmpty == true ? studentRow['display_name'] as String : 'Öğrenci detayları'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Sınav hedefi: ${studentRow['exam_goal'] ?? 'Belirtilmedi'}', style: const TextStyle(color: Colors.blueGrey)),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  _metricCard('Deneme', '${exams.length}', Icons.assignment_outlined),
                  _metricCard('Ortalama net', avgNet.toStringAsFixed(1), Icons.trending_up),
                  _metricCard('Konu ortalaması', '${avgTopic.toStringAsFixed(0)}%', Icons.menu_book_outlined),
                  _metricCard('Görev', '$completedTasks/${tasks.length}', Icons.task_alt),
                  _metricCard('Haftalık plan', '$completedWeekPlans/${weekPlans.length}', Icons.calendar_month),
                  _metricCard('Odak süresi', '${(focusMinutes / 60).toStringAsFixed(1)} sa', Icons.timer_outlined),
                ]),
                const Divider(height: 24),
                const Text('Son denemeler', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (exams.isEmpty) const Text('Henüz deneme kaydı bulunmuyor.') else ...exams.map((row) {
                  final net = ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4;
                  return ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(row['name'] as String? ?? 'Deneme'),
                    subtitle: Text('${(row['taken_at'] as String?)?.substring(0, 10) ?? ''} • D: ${row['correct'] ?? 0} Y: ${row['wrong'] ?? 0} B: ${row['empty'] ?? 0}'),
                    trailing: Text(net.toStringAsFixed(1), style: const TextStyle(fontWeight: FontWeight.w800, color: blue)),
                  );
                }),
                const Divider(height: 24),
                const Text('Geliştirilmesi gereken konular', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (topics.isEmpty) const Text('Henüz konu ilerlemesi bulunmuyor.') else ...topics.take(10).map((row) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [Expanded(child: Text('${row['subject'] ?? ''} • ${row['topic'] ?? ''}')), Text('${row['percent'] ?? 0}%')]),
                    const SizedBox(height: 4),
                    LinearProgressIndicator(value: (((row['percent'] as num?)?.toDouble() ?? 0) / 100).clamp(0.0, 1.0)),
                  ]),
                )),
                const Divider(height: 24),
                const Text('Haftalık çalışma planı', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (weekPlans.isEmpty) const Text('Henüz haftalık plan kaydı bulunmuyor.') else ...weekPlans.take(14).map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(row['done'] == true ? Icons.check_circle : Icons.radio_button_unchecked, color: row['done'] == true ? Colors.green : blue),
                  title: Text(row['task'] as String? ?? 'Çalışma görevi'),
                  subtitle: Text('${row['day'] ?? ''} • ${row['subject'] ?? 'Genel'} • ${row['minutes'] ?? 0} dk'),
                )),
                const Divider(height: 24),
                const Text('Son öğrenci notları', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (studentNotes.isEmpty) const Text('Henüz öğrenci notu bulunmuyor.') else ...studentNotes.map((row) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Text('• ${row['content'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                )),
                const Divider(height: 24),
                const Text('Son odak oturumları', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (focusHistory.isEmpty) const Text('Henüz odak oturumu bulunmuyor.') else ...focusHistory.take(8).map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.timer_outlined, color: blue),
                  title: Text('${row['minutes'] ?? 0} dakika odak çalışması'),
                  subtitle: Text((row['session_date'] ?? '').toString()),
                )),
                const Divider(height: 24),
                const Text('Koç görevleri', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
                if (tasks.isEmpty) const Text('Henüz koç görevi atanmamış.') else ...tasks.map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(row['status'] == 'completed' ? Icons.check_circle : Icons.pending_actions, color: row['status'] == 'completed' ? Colors.green : blue),
                  title: Text(row['title'] as String? ?? 'Görev'),
                  subtitle: Text('${row['subject'] ?? 'Genel'} • ${row['minutes'] ?? 0} dk'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.comment_outlined, size: 20),
                        tooltip: 'Görev yorumları',
                        onPressed: row['id'] == null ? null : () => _openCloudTaskComments(row['id'].toString()),
                      ),
                      Text(row['status'] == 'completed' ? 'Tamamlandı' : 'Bekliyor', style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                )),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Öğrenci detayları alınamadı: ${e.message}')));
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci detayları alınamadı.')));
      }
    }
  }

  Widget _metricCard(String label, String value, IconData icon) => Container(
    width: 112,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(color: pale, borderRadius: BorderRadius.circular(14)),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: blue, size: 18),
      const SizedBox(height: 6),
      Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
      Text(label, style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
    ]),
  );

  Future<void> _sendCloudFeedback(Map<String, dynamic> studentRow) async {
    final feedback = TextEditingController();
    final nextAction = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Geri bildirim: ${studentRow['display_name'] ?? 'Öğrenci'}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: feedback, maxLines: 3, decoration: const InputDecoration(labelText: 'Koç değerlendirmesi')),
          TextField(controller: nextAction, maxLines: 2, decoration: const InputDecoration(labelText: 'Sonraki adım / öneri')),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Gönder'))],
      ),
    );
    if (confirmed != true || !mounted) { feedback.dispose(); nextAction.dispose(); return; }
    if (feedback.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim metni boş olamaz.')));
      feedback.dispose(); nextAction.dispose(); return;
    }
    try {
      await Supabase.instance.client.from('coach_feedback').insert({
        'student_user_id': studentRow['id'],
        'coach_user_id': Supabase.instance.client.auth.currentUser!.id,
        'feedback': feedback.text.trim(),
        'next_action': nextAction.text.trim(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim öğrenciye gönderildi.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Geri bildirim gönderilemedi: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim gönderilemedi.')));
    }
    feedback.dispose(); nextAction.dispose();
  }

  Future<void> _loadCloudFeedbackForMe() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    try {
      final rows = await Supabase.instance.client.from('coach_feedback').select('feedback,next_action,created_at').eq('student_user_id', Supabase.instance.client.auth.currentUser!.id).order('created_at', ascending: false);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Koç geri bildirimlerim'),
          content: SizedBox(width: double.maxFinite, child: (rows as List).isEmpty
            ? const Text('Henüz koçundan geri bildirim gelmedi.')
            : ListView(shrinkWrap: true, children: (rows as List).map((row) => Card(
                child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(row['feedback'] as String, style: const TextStyle(fontWeight: FontWeight.w600)),
                  if ((row['next_action'] as String?)?.isNotEmpty == true) ...[const SizedBox(height: 8), Text('Sonraki adım: ${row['next_action']}', style: const TextStyle(color: blue))],
                  const SizedBox(height: 6),
                  Text((row['created_at'] as String?)?.substring(0, 10) ?? '', style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
                ])),
              )).toList()),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Geri bildirimler alınamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirimler alınamadı.')));
    }
  }

  Future<void> _openCloudCoachChat(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final client = Supabase.instance.client;
    final studentId = studentRow['id']?.toString();
    final coachId = client.auth.currentUser!.id;
    if (studentId == null || studentId.isEmpty) return;
    try {
      final rows = await client.from('coaching_messages')
          .select('sender_user_id,body,created_at')
          .eq('student_user_id', studentId)
          .eq('coach_user_id', coachId)
          .order('created_at', ascending: true);
      final messages = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      final controller = TextEditingController();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: Text('Sohbet · ${studentRow['display_name'] ?? 'Öğrenci'}'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(children: [
                Expanded(
                  child: messages.isEmpty
                      ? const Center(child: Text('Henüz mesaj yok. İlk mesajı gönderin.', style: TextStyle(color: Colors.blueGrey)))
                      : ListView.builder(
                          itemCount: messages.length,
                          itemBuilder: (_, index) {
                            final message = messages[index];
                            final mine = message['sender_user_id'] == coachId;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 360),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: mine ? blue : const Color(0xFFEFF3F8),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  message['body'].toString(),
                                  style: TextStyle(color: mine ? Colors.white : navy),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: controller,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Mesaj',
                    border: OutlineInputBorder(),
                  ),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () async {
                  final body = controller.text.trim();
                  if (body.isEmpty) return;
                  try {
                    await client.from('coaching_messages').insert({
                      'student_user_id': studentId,
                      'coach_user_id': coachId,
                      'sender_user_id': coachId,
                      'body': body,
                    });
                    controller.clear();
                    final sent = await client.from('coaching_messages')
                        .select('sender_user_id,body,created_at')
                        .eq('student_user_id', studentId)
                        .eq('coach_user_id', coachId)
                        .order('created_at', ascending: true);
                    setDialogState(() => messages
                      ..clear()
                      ..addAll(List<Map<String, dynamic>>.from(sent)));
                  } on PostgrestException catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Mesaj gönderilemedi: ${e.message}')));
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sohbet açılmadı: ${e.message}')));
    }
  }

  Future<void> _openCloudChatForMe() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    final client = Supabase.instance.client;
    final studentId = client.auth.currentUser!.id;
    try {
      final rows = await client.from('coaching_messages')
          .select('coach_user_id,sender_user_id,body,created_at')
          .eq('student_user_id', studentId)
          .order('created_at', ascending: true);
      final messages = List<Map<String, dynamic>>.from(rows);
      String? activeCoachId = messages.isEmpty
          ? null
          : messages.last['coach_user_id']?.toString();
      if (activeCoachId == null) {
        final links = await client.from('coach_students')
            .select('coach_user_id')
            .eq('student_user_id', studentId)
            .eq('status', 'active')
            .limit(1);
        if ((links as List).isNotEmpty) {
          activeCoachId = links.first['coach_user_id']?.toString();
        }
      }
      if (!mounted) return;
      final controller = TextEditingController();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Koçumla sohbet'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(children: [
                Expanded(
                  child: messages.isEmpty
                      ? const Center(child: Text('Henüz koçla mesajlaşmadınız.', style: TextStyle(color: Colors.blueGrey)))
                      : ListView.builder(
                          itemCount: messages.length,
                          itemBuilder: (_, index) {
                            final message = messages[index];
                            final mine = message['sender_user_id'] == studentId;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 360),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: mine ? blue : const Color(0xFFEFF3F8), borderRadius: BorderRadius.circular(12)),
                                child: Text(message['body'].toString(), style: TextStyle(color: mine ? Colors.white : navy)),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'Mesaj', border: OutlineInputBorder())),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () async {
                  final body = controller.text.trim();
                  if (body.isEmpty) return;
                  final coachId = activeCoachId;
                  if (coachId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mesaj göndermek için aktif bir koç ataması gerekir.')));
                    return;
                  }
                  try {
                    await client.from('coaching_messages').insert({
                      'student_user_id': studentId,
                      'coach_user_id': coachId,
                      'sender_user_id': studentId,
                      'body': body,
                    });
                    controller.clear();
                    final sent = await client.from('coaching_messages')
                        .select('coach_user_id,sender_user_id,body,created_at')
                        .eq('student_user_id', studentId)
                        .order('created_at', ascending: true);
                    setDialogState(() => messages
                      ..clear()
                      ..addAll(List<Map<String, dynamic>>.from(sent)));
                  } on PostgrestException catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Mesaj gönderilemedi: ${e.message}')));
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sohbet yüklenemedi: ${e.message}')));
    }
  }

  Future<void> _openCloudTaskComments(String taskId) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final client = Supabase.instance.client;
    final userId = client.auth.currentUser!.id;
    try {
      final rows = await client.from('task_comments')
          .select('author_user_id,body,created_at')
          .eq('task_id', taskId)
          .order('created_at', ascending: true);
      final comments = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      final controller = TextEditingController();
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setDialogState) => AlertDialog(
            title: const Text('Görev yorumları'),
            content: SizedBox(
              width: 520,
              height: 380,
              child: Column(children: [
                Expanded(
                  child: comments.isEmpty
                      ? const Center(child: Text('Henüz görev yorumu yok.', style: TextStyle(color: Colors.blueGrey)))
                      : ListView.builder(
                          itemCount: comments.length,
                          itemBuilder: (_, index) {
                            final comment = comments[index];
                            final mine = comment['author_user_id'] == userId;
                            return Align(
                              alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 380),
                                margin: const EdgeInsets.symmetric(vertical: 4),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: mine ? blue : const Color(0xFFEFF3F8), borderRadius: BorderRadius.circular(12)),
                                child: Text(comment['body'].toString(), style: TextStyle(color: mine ? Colors.white : navy)),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                TextField(controller: controller, maxLines: 3, decoration: const InputDecoration(labelText: 'Yorum', border: OutlineInputBorder())),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
              FilledButton.icon(
                onPressed: () async {
                  final body = controller.text.trim();
                  if (body.isEmpty) return;
                  try {
                    await client.from('task_comments').insert({
                      'task_id': taskId,
                      'author_user_id': userId,
                      'body': body,
                    });
                    controller.clear();
                    final sent = await client.from('task_comments')
                        .select('author_user_id,body,created_at')
                        .eq('task_id', taskId)
                        .order('created_at', ascending: true);
                    setDialogState(() => comments
                      ..clear()
                      ..addAll(List<Map<String, dynamic>>.from(sent)));
                  } on PostgrestException catch (e) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yorum gönderilemedi: ${e.message}')));
                  }
                },
                icon: const Icon(Icons.send),
                label: const Text('Gönder'),
              ),
            ],
          ),
        ),
      );
      controller.dispose();
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Görev yorumları açılamadı: ${e.message}')));
    }
  }

  Future<void> _createSuggestedCoachPlan(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    try {
      final client = Supabase.instance.client;
      final rows = await client.from('topic_progress').select('subject,topic,percent,completed').eq('student_user_id', studentRow['id'] as String).eq('completed', false).order('percent', ascending: true).limit(3);
      final weakTopics = List<Map<String, dynamic>>.from(rows);
      if (!mounted) return;
      if (weakTopics.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan oluşturmak için öğrencinin eşitlenmiş, tamamlanmamış konu ilerlemesi bulunamadı.')));
        return;
      }
      final studentName = studentRow['display_name'] as String? ?? 'Öğrenci';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('$studentName için çalışma planı'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('En düşük ilerlemeli üç konu için 3 koç görevi oluşturulacak:'),
            const SizedBox(height: 10),
            ...weakTopics.map((row) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('• ${row['subject']} — ${row['topic']} (%${row['percent']})'))),
            const SizedBox(height: 8),
            const Text('Her görev 40 dakika olarak atanır. Öğrenci görevleri kendi ekranından görebilir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Planı oluştur'))],
        ),
      );
      if (confirmed != true || !mounted) return;
      final coachId = client.auth.currentUser!.id;
      final payload = weakTopics.map((row) => {
        'student_user_id': studentRow['id'],
        'title': '${row['topic']} tekrar ve soru çözümü',
        'subject': row['subject'] ?? 'Genel',
        'minutes': 40,
        'status': 'pending',
        'source': 'coach',
        'created_by_user_id': coachId,
      }).toList();
      await client.from('study_tasks').insert(payload);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${payload.length} görev $studentName için oluşturuldu.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Plan oluşturulamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Plan oluşturulamadı. Bağlantıyı kontrol et.')));
    }
  }
  Future<void> _showWeeklyStudentReport(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Haftalık rapor için koç hesabıyla giriş yapmalısın.')));
      return;
    }
    final since = DateTime.now().subtract(const Duration(days: 7)).toUtc().toIso8601String();
    try {
      final client = Supabase.instance.client;
      final studentId = studentRow['id'] as String;
      final results = await Future.wait([
        client.from('exam_records').select('name,taken_at,correct,wrong,empty').eq('student_user_id', studentId).gte('taken_at', since).order('taken_at', ascending: false),
        client.from('topic_progress').select('subject,topic,percent,completed').eq('student_user_id', studentId).order('percent', ascending: true).limit(5),
        client.from('study_tasks').select('title,subject,minutes,status,created_at').eq('student_user_id', studentId).eq('source', 'coach').gte('created_at', since).order('created_at', ascending: false),
      ]);
      if (!mounted) return;
      final examRows = List<Map<String, dynamic>>.from(results[0] as List);
      final topicRows = List<Map<String, dynamic>>.from(results[1] as List);
      final taskRows = List<Map<String, dynamic>>.from(results[2] as List);
      final doneTasks = taskRows.where((row) => row['status'] == 'completed').length;
      final totalMinutes = taskRows.fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      final doneMinutes = taskRows.where((row) => row['status'] == 'completed').fold<int>(0, (sum, row) => sum + ((row['minutes'] as num?)?.toInt() ?? 0));
      final examNets = examRows.map((row) => ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4).toList();
      final averageNet = examNets.isEmpty ? 0.0 : examNets.reduce((a, b) => a + b) / examNets.length;
      final name = studentRow['display_name'] as String? ?? 'Öğrenci';
      final report = [
        'KOCIO | 7 GÜNLÜK ÖĞRENCİ GELİŞİM RAPORU',
        'Öğrenci: $name',
        'Rapor tarihi: ${DateTime.now().toLocal().toString().substring(0, 10)}',
        '',
        'DENEME PERFORMANSI',
        'Son 7 gündeki deneme sayısı: ${examRows.length}',
        'Denemelerin ortalama neti: ${averageNet.toStringAsFixed(2)}',
        if (examRows.isNotEmpty) ...examRows.map((row) {
          final net = ((row['correct'] as num?)?.toDouble() ?? 0) - ((row['wrong'] as num?)?.toDouble() ?? 0) / 4;
          return '- ${row["name"] ?? "Deneme"} · ${net.toStringAsFixed(2)} net · ${row["taken_at"] ?? ""}';
        }),
        '',
        'KONU DURUMU · EN DÜŞÜK 5 İLERLEME',
        if (topicRows.isEmpty) 'Konu ilerlemesi kaydı bulunmuyor.'
        else ...topicRows.map((row) => '- ${row["subject"] ?? "Ders"} / ${row["topic"] ?? "Konu"}: %${row["percent"] ?? 0}${row["completed"] == true ? " · Tamamlandı" : ""}'),
        '',
        'SON 7 GÜNDE ATANAN KOÇ GÖREVLERİ',
        'Tamamlanan: $doneTasks / ${taskRows.length}',
        'Tamamlanan süre: $doneMinutes / $totalMinutes dakika',
        if (taskRows.isEmpty) 'Bu hafta koç görevi kaydı bulunmuyor.'
        else ...taskRows.map((row) => '- [${row["status"] == "completed" ? "TAMAMLANDI" : "BEKLİYOR"}] ${row["title"] ?? "Görev"} · ${row["subject"] ?? "Genel"} · ${row["minutes"] ?? 0} dk'),
        '',
        'Not: Rapor, Supabase üzerinde bulunan ve erişim izni olan öğrenci kayıtlarından oluşturulmuştur. Konu listesi en düşük ilerlemeli 5 kaydı gösterir.',
      ].join('\n');
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Haftalık rapor · $name'),
          content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: SelectableText(report))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat')),
            FilledButton.icon(onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (dialogContext.mounted) Navigator.pop(dialogContext);
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Haftalık rapor kopyalandı.')));
            }, icon: const Icon(Icons.copy), label: const Text('Raporu kopyala')),
          ],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Haftalık rapor alınamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Haftalık rapor oluşturulamadı. Bağlantıyı kontrol et.')));
    }
  }

  Future<void> _assignCloudTask(Map<String, dynamic> studentRow) async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) return;
    final title = TextEditingController();
    final subject = TextEditingController(text: 'Genel');
    final minutes = TextEditingController(text: '30');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Görev ata: ${studentRow['display_name'] ?? 'Öğrenci'}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Görev / konu'), autofocus: true),
          TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')),
          TextField(controller: minutes, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Süre (dakika)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Görevi ata')),
        ],
      ),
    );
    if (confirmed != true || !mounted) { title.dispose(); subject.dispose(); minutes.dispose(); return; }
    final duration = int.tryParse(minutes.text.trim());
    if (title.text.trim().isEmpty || duration == null || duration < 1 || duration > 1440) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev adı ve 1–1440 dakika arasında geçerli süre gir.')));
      title.dispose(); subject.dispose(); minutes.dispose();
      return;
    }
    try {
      await Supabase.instance.client.from('study_tasks').insert({
        'student_user_id': studentRow['id'],
        'title': title.text.trim(),
        'subject': subject.text.trim().isEmpty ? 'Genel' : subject.text.trim(),
        'minutes': duration,
        'status': 'pending',
        'source': 'coach',
        'created_by_user_id': Supabase.instance.client.auth.currentUser!.id,
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev öğrenciye atandı.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Görev atanamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev atanamadı. Daha sonra tekrar dene.')));
    }
    title.dispose(); subject.dispose(); minutes.dispose();
  }

  Future<void> _loadStudentCloudTasks() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    try {
      final rows = await Supabase.instance.client.from('study_tasks').select('id,title,subject,minutes,status,created_at').eq('student_user_id', Supabase.instance.client.auth.currentUser!.id).eq('source', 'coach').order('created_at', ascending: false);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Koç görevlerim'),
          content: SizedBox(width: double.maxFinite, child: (rows as List).isEmpty
            ? const Text('Henüz koç tarafından atanmış görev bulunmuyor.')
            : ListView(shrinkWrap: true, children: (rows as List).map((row) {
                final done = row['status'] == 'completed';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(done ? Icons.check_circle : Icons.assignment_outlined, color: done ? Colors.green : blue),
                  title: Text(row['title'] as String),
                  subtitle: Text('${row['subject']} • ${row['minutes']} dk • ${done ? 'Tamamlandı' : 'Bekliyor'}'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.comment_outlined),
                        tooltip: 'Görev yorumları',
                        onPressed: () => _openCloudTaskComments(row['id'].toString()),
                      ),
                      if (!done)
                        IconButton(icon: const Icon(Icons.check_circle_outline), tooltip: 'Tamamlandı işaretle', onPressed: () async {
                          try {
                            await Supabase.instance.client.from('study_tasks').update({'status': 'completed'}).eq('id', row['id']).eq('student_user_id', Supabase.instance.client.auth.currentUser!.id);
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                            if (mounted) _loadStudentCloudTasks();
                          } catch (_) {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görev güncellenemedi.')));
                          }
                        }),
                    ],
                  ),
                );
              }).toList()),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Kapat'))],
        ),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Koç görevleri alınamadı: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç görevleri alınamadı.')));
    }
  }

  Widget _institutionMemberGroup(String title, List<Map<String, dynamic>> members, IconData icon) {
    return ExpansionTile(
      leading: Icon(icon, color: blue, size: 20),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      trailing: Chip(label: Text('${members.length}')),
      children: members.isEmpty
          ? [const ListTile(dense: true, title: Text('Bu rolde henüz aktif üye yok.', style: TextStyle(color: Colors.blueGrey)))]
          : members.map((member) {
              final name = (member['display_name'] ?? '').toString().trim();
              return ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 16,
                  backgroundColor: const Color(0xFFEAF2FF),
                  child: Icon(icon, size: 17, color: blue),
                ),
                title: Text(name.isEmpty ? 'İsimsiz üye' : name),
                subtitle: Text('Üye hesabı'),
              );
            }).toList(),
    );
  }

  Widget _coachPreview() => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      if (widget.initialRole == 'coach') ...[
        Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(gradient: const LinearGradient(colors: [navy, blue]), borderRadius: BorderRadius.circular(24)), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.supervisor_account, color: Colors.white, size: 32),
          SizedBox(height: 12),
          Text('KOCIO KOÇ PANELİ', style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w900)),
          SizedBox(height: 5),
          Text('Öğrenci takibi ve akademik yönlendirme çalışma alanı', style: TextStyle(color: Colors.white70)),
        ])),
        const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Canlı koç bağlantısı', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
        const SizedBox(height: 6),
        const Text('Kurum yöneticisi tarafından hesabına atanmış öğrencileri güvenli biçimde getir.'),
        const SizedBox(height: 10),
        FilledButton.icon(onPressed: coachStudentsLoading ? null : _loadCoachStudents, icon: coachStudentsLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.cloud_download_outlined), label: Text(coachStudentsLoading ? 'Yükleniyor...' : 'Öğrencilerimi getir')),
        if (coachStudentsError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(coachStudentsError!, style: const TextStyle(color: Colors.blueGrey))),
        if (cloudCoachStudents.isNotEmpty) ...[
          const Divider(height: 24),
          Text('${cloudCoachStudents.length} atanmış öğrenci', style: const TextStyle(fontWeight: FontWeight.w800)),
          ...cloudCoachStudents.map((item) => ListTile(
            contentPadding: EdgeInsets.zero,
            onTap: () => _openCloudStudentDetail(item),
            leading: const CircleAvatar(child: Icon(Icons.school_outlined)),
            title: Text((item['display_name'] as String?)?.isNotEmpty == true ? item['display_name'] as String : 'İsimsiz öğrenci'),
            subtitle: Text('${item['exam_goal'] ?? 'Sınav hedefi yok'} • ${item['target_note'] ?? 'Hedef belirtilmedi'}'),
            trailing: Wrap(children: [
              if (item['independent_link'] == true)
                IconButton(tooltip: 'Akademik rapor', icon: const Icon(Icons.assessment_outlined, color: blue), onPressed: () => _showIndependentCoachStudentReport(item)),
              IconButton(tooltip: 'Haftalık rapor', icon: const Icon(Icons.summarize_outlined, color: blue), onPressed: () => _showWeeklyStudentReport(item)),
              IconButton(tooltip: 'Çalışma planı oluştur', icon: const Icon(Icons.auto_awesome, color: blue), onPressed: () => _createSuggestedCoachPlan(item)),
              IconButton(tooltip: 'Geri bildirim gönder', icon: const Icon(Icons.rate_review_outlined, color: blue), onPressed: () => _sendCloudFeedback(item)),
              IconButton(tooltip: 'Görev ata', icon: const Icon(Icons.add_task, color: blue), onPressed: () => _assignCloudTask(item)),
              IconButton(tooltip: 'Öğrenciyle sohbet', icon: const Icon(Icons.chat_outlined, color: blue), onPressed: () => _openCloudCoachChat(item)),
            ]),
          )),
        ],
      ]))),
      ],
      if (widget.initialRole == 'institution_admin') ...[
      const SizedBox(height: 14),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(children: [
            Icon(Icons.admin_panel_settings_outlined, color: blue),
            SizedBox(width: 8),
            Expanded(child: Text('Kurum yöneticisi paneli', style: TextStyle(fontWeight: FontWeight.w800, color: navy))),
          ]),
          const SizedBox(height: 6),
          const Text('Kurum üyelerini görüntüle, öğrencileri koçlara ata ve mevcut atamaları yönet.'),
          const SizedBox(height: 10),
          SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: institutionLoading ? null : _loadInstitutionAdminData,
            icon: institutionLoading ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.sync),
            label: Text(institutionLoading ? 'Kurum yükleniyor...' : 'Kurum verilerini getir'),
          )),
          if (institutionError != null) Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(institutionError!, style: const TextStyle(color: Colors.blueGrey)),
          ),
          if (adminInstitutionId != null) ...[
            const Divider(height: 22),
            Text(adminInstitutionName, style: const TextStyle(fontWeight: FontWeight.w900, color: navy, fontSize: 17)),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Chip(avatar: const Icon(Icons.supervisor_account, size: 16), label: Text('${institutionCoaches.length} koç')),
              Chip(avatar: const Icon(Icons.school_outlined, size: 16), label: Text('${institutionStudents.length} öğrenci')),
              Chip(avatar: const Icon(Icons.family_restroom, size: 16), label: Text('${institutionParents.length} veli')),
              Chip(avatar: const Icon(Icons.link, size: 16), label: Text('${institutionAssignments.length} aktif atama')),
            ]),
            const SizedBox(height: 8),
            Card(
              margin: EdgeInsets.zero,
              child: ExpansionTile(
                leading: const Icon(Icons.groups_outlined, color: blue),
                title: const Text('Kurum üyeleri', style: TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text('${institutionCoaches.length + institutionStudents.length + institutionParents.length} aktif üye'),
                children: [
                  _institutionMemberGroup('Öğrenciler', institutionStudents, Icons.school_outlined),
                  _institutionMemberGroup('Koçlar', institutionCoaches, Icons.supervisor_account_outlined),
                  _institutionMemberGroup('Veliler', institutionParents, Icons.family_restroom_outlined),
                ],
              ),
            ),
            SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
              onPressed: _createInstitutionInvite,
              icon: const Icon(Icons.key_outlined),
              label: const Text('Üye davet kodu oluştur'),
            )),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: FilledButton.icon(
              onPressed: _studentExcelLoading ? null : _pickAndPreviewStudentExcel,
              icon: _studentExcelLoading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.file_upload_outlined),
              label: Text(_studentExcelLoading ? 'Excel aktarılıyor...' : 'Excel’den toplu öğrenci aktar'),
            )),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Text('SINIF VE ŞUBE YÖNETİMİ', style: TextStyle(fontWeight: FontWeight.w900, color: navy, letterSpacing: .5))),
              TextButton.icon(onPressed: _createInstitutionClass, icon: const Icon(Icons.add), label: const Text('Sınıf ekle')),
            ]),
            if (institutionClasses.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('Henüz sınıf oluşturulmamış.', style: TextStyle(color: Colors.blueGrey)))
            else
              ...institutionClasses.map((classItem) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: const CircleAvatar(backgroundColor: Color(0xFFEAF2FF), child: Icon(Icons.class_outlined, color: blue)),
                  title: Text(classItem['name']?.toString() ?? 'Sınıf', style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                  subtitle: Text('${classItem['grade_level'] ?? ''} ${classItem['section'] ?? ''} · ${classItem['academic_year']}\n${classItem['student_count']} öğrenci · ${classItem['coach_count']} koç'),
                  isThreeLine: true,
                  trailing: IconButton(tooltip: 'Sınıf üyelerini yönet', onPressed: () => _manageInstitutionClassMembers(classItem), icon: const Icon(Icons.group_add_outlined, color: blue)),
                ),
              )),
            const SizedBox(height: 8),

            const SizedBox(height: 14),
            const Text('Son davetler', style: TextStyle(fontWeight: FontWeight.w800, color: navy)),
            if (institutionInvites.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('Henüz oluşturulmuş davet yok.', style: TextStyle(color: Colors.blueGrey)))
            else
              ...institutionInvites.take(8).map((invite) {
                final roleLabels = {'student': 'Öğrenci', 'coach': 'Koç', 'parent': 'Veli', 'institution_admin': 'Kurum yöneticisi'};
                final statusLabels = {'active': 'Aktif', 'redeemed': 'Kullanıldı', 'expired': 'Süresi doldu', 'revoked': 'İptal edildi'};
                final status = invite['status']?.toString() ?? 'active';
                final createdAt = DateTime.tryParse(invite['created_at']?.toString() ?? '')?.toLocal();
                final canRevoke = status == 'active';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.vpn_key_outlined, color: blue),
                  title: Text('${roleLabels[invite['role']] ?? invite['role']} daveti'),
                  subtitle: Text('${statusLabels[status] ?? status} • ${createdAt == null ? 'Tarih yok' : '${createdAt.day}.${createdAt.month}.${createdAt.year}'}'),
                  trailing: canRevoke ? IconButton(
                    tooltip: 'Daveti iptal et',
                    icon: const Icon(Icons.block_outlined, color: Colors.redAccent),
                    onPressed: () => _revokeInstitutionInvite(invite),
                  ) : null,
                );
              }),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _assignGuardianStudent,
              icon: const Icon(Icons.family_restroom),
              label: const Text('Veli-öğrenci eşleştir'),
            )),
            const SizedBox(height: 8),
            SizedBox(width: double.infinity, child: OutlinedButton.icon(
              onPressed: _assignInstitutionStudent,
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Öğrenciyi koça ata'),
            )),
            if (institutionAssignments.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('Aktif öğrenci-koç eşleşmeleri', style: TextStyle(fontWeight: FontWeight.w800)),
              ...institutionAssignments.map((assignment) {
                final coachMatches = institutionCoaches.where((row) => row['id'] == assignment['coach_user_id']).toList();
                final studentMatches = institutionStudents.where((row) => row['id'] == assignment['student_user_id']).toList();
                final coachName = coachMatches.isEmpty ? 'Koç' : (coachMatches.first['display_name'] as String? ?? 'Koç');
                final studentName = studentMatches.isEmpty ? 'Öğrenci' : (studentMatches.first['display_name'] as String? ?? 'Öğrenci');
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.link, color: blue),
                  title: Text(studentName),
                  subtitle: Text('Koç: $coachName'),
                  trailing: IconButton(
                    tooltip: 'Atamayı sonlandır',
                    icon: const Icon(Icons.link_off, color: Colors.redAccent),
                    onPressed: () => _endInstitutionAssignment(assignment['id'] as String),
                  ),
                );
              }),
            ],
          ],
        ],
      ))),
      ],
      if (widget.initialRole == 'coach') ...[
      _sectionTitle('Öğrenci kartı taslağı'),
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(student, style: const TextStyle(fontWeight: FontWeight.w900, color: navy, fontSize: 18)),
        Text(examGoal, style: const TextStyle(color: Colors.blueGrey)),
        const Divider(height: 24),
        _profileLine(Icons.badge_outlined, 'Yerel kayıt kodu', studentId),
        _profileLine(Icons.account_balance_outlined, 'Kurum', institutionName.isEmpty ? 'Belirtilmedi' : institutionName),
        _profileLine(Icons.person_pin_outlined, 'Sorumlu koç', coachName.isEmpty ? 'Atanmadı' : coachName),
        _profileLine(Icons.flag_outlined, 'Hedef', targetNote),
        const Divider(height: 24),
        Text('Günlük görev: ' + completed.toString() + '/' + tasks.length.toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
        Text('Konu ilerlemesi: %' + averageTopicProgress.round().toString()),
        Text('Son deneme ortalaması: ' + averageRecentNet.toStringAsFixed(2) + ' net'),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: studentId));
              if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Yerel öğrenci kodu kopyalandı.')));
            },
            icon: const Icon(Icons.copy, size: 18),
            label: const Text('Kodu kopyala'),
          )),
          const SizedBox(width: 8),
          Expanded(child: FilledButton.icon(
            onPressed: _copyProgressReport,
            icon: const Icon(Icons.description_outlined, size: 18),
            label: const Text('Raporu kopyala'),
          )),
        ]),
      ]))),
      _sectionTitle('Koç takip akışı'),
      Card(child: Column(children: [
        _coachStep(Icons.person_search_outlined, '1', 'Öğrenciyi tanı', 'Hedef sınavı, kurum bilgisi ve öğrenci kodunu doğrula.'),
        const Divider(height: 1, indent: 52),
        _coachStep(Icons.analytics_outlined, '2', 'Gelişimi değerlendir', 'Deneme sonuçlarını, konu ilerlemesini ve görev devamlılığını incele.'),
        const Divider(height: 1, indent: 52),
        _coachStep(Icons.assignment_add, '3', 'Görev ve hedef belirle', 'Öğrenciye haftalık, ölçülebilir çalışma adımları ata.'),
        const Divider(height: 1, indent: 52),
        _coachStep(Icons.fact_check_outlined, '4', 'Takip görüşmesi yap', 'Tamamlanan işleri ve yeni ihtiyaçları sonraki görüşmede değerlendir.'),
      ])),
      Card(child: ListTile(leading: const Icon(Icons.assignment_outlined, color: blue), title: const Text('Görev yönetimi'), subtitle: Text(coachAssignments.length.toString() + ' yerel görev kaydı · Ortak koç ataması henüz etkin değil'))),
      Card(child: ListTile(leading: const Icon(Icons.analytics_outlined, color: blue), title: const Text('Koçun göreceği gelişim özeti'), subtitle: Text('Bekleyen günlük görev: ' + pendingTasks.toString() + ' · Haftalık program: ' + weekPlan.length.toString() + ' kayıt'))),
      ],
    ],
  );

  Widget _coachStep(IconData icon, String number, String title, String detail) => ListTile(
    leading: CircleAvatar(
      backgroundColor: const Color(0xFFEAF2FF),
      child: Text(number, style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
    ),
    title: Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
    subtitle: Text(detail),
    trailing: Icon(icon, color: blue, size: 20),
  );

  Widget _profileLine(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(children: [
      Icon(icon, size: 18, color: blue),
      const SizedBox(width: 9),
      SizedBox(width: 104, child: Text(label, style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
      Expanded(child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        softWrap: false,
        style: TextStyle(
          color: navy,
          fontWeight: FontWeight.w700,
          fontSize: label == 'Yerel kayıt kodu' ? 12 : 14,
          fontFeatures: label == 'Yerel kayıt kodu' ? const [FontFeature.tabularFigures()] : null,
        ),
      )),
    ]),
  );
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
      _stat(Icons.calendar_month, '$weeklyGoalHours saat', 'Haftalık hedef'),
      _stat(Icons.school_outlined, examGoal.isEmpty ? 'Seçilmedi' : examGoal, 'Hedef sınav'),
    ]),
    const SizedBox(height: 16),
    Card(child: ListTile(leading: const Icon(Icons.flag_outlined, color: blue), title: const Text('Kişisel hedefim'), subtitle: Text(targetNote), trailing: const Icon(Icons.edit_outlined), onTap: _editProfile)),
    _sectionTitle('Bugünün çalışma planı', onTap: () => setState(() => tab = 1)),
    ...tasks.take(3).map((t) => _taskTile(t)),
    const SizedBox(height: 12),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.insights_outlined, color: blue),
            SizedBox(width: 8),
            Text('KOCIO gelişim özeti', style: TextStyle(color: navy, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 10),
          if (weakestTopic == null)
            const Text('Konu takibindeki bütün başlıkları tamamladın. Yeni konular ekleyerek devam et.')
          else ...[
            Text('Öncelikli konu: ${weakestTopic!.topic}', style: const TextStyle(fontWeight: FontWeight.w800)),
            Text('${weakestTopic!.subject} · mevcut ilerleme %${weakestTopic!.percent}', style: const TextStyle(color: Colors.blueGrey)),
            const SizedBox(height: 8),
            const Text('Öneri: Bu konuya kısa bir tekrar ve ardından soru çözümü ayır.', style: TextStyle(color: navy)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _addPriorityTopicToToday,
                icon: const Icon(Icons.add_task),
                label: const Text('Bugünkü planıma ekle · 40 dk'),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Genel konu ilerlemesi', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
            Text('%${averageTopicProgress.round()}', style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 5),
          LinearProgressIndicator(value: averageTopicProgress / 100, minHeight: 7),
          if (exams.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('Son ${exams.take(3).length} deneme ortalaması: ${averageRecentNet.toStringAsFixed(2)} net', style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
          ],
        ]),
      ),
    ),
    if (subjectTrends.isNotEmpty)
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.show_chart, color: blue), SizedBox(width: 8), Text('Ders bazlı gelişim trendi', style: TextStyle(color: navy, fontWeight: FontWeight.w900))]),
        const SizedBox(height: 6),
        const Text('Son iki denemede derslerin net başarı oranı değişimi', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
        const SizedBox(height: 8),
        ...subjectTrends.take(5).map((trend) => Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
          Expanded(child: Text(trend.subject, style: const TextStyle(fontWeight: FontWeight.w700, color: navy))),
          Text(trend.direction, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: trend.change < -0.005 ? Colors.red.shade700 : trend.change > 0.005 ? Colors.green.shade700 : Colors.blueGrey)),
          const SizedBox(width: 8),
          Text('${trend.percent > 0 ? '+' : ''}${trend.percent.toStringAsFixed(1)} puan', style: const TextStyle(fontWeight: FontWeight.w900, color: navy)),
        ]))),
        if (mostDecliningSubject != null) ...[
          const Divider(height: 18),
          Text('Plan önerisi: ${mostDecliningSubject!.subject} için tekrar ve soru çözümüne daha fazla zaman ayır.', style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
        ],
      ]))),
    if (weakestExamSubject != null)
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [Icon(Icons.priority_high, color: blue), SizedBox(width: 8), Text('Denemeden gelen ders önceliği', style: TextStyle(color: navy, fontWeight: FontWeight.w900))]),
        const SizedBox(height: 8),
        Text(weakestExamSubject!.subject, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
        Text('Son denemede ${weakestExamSubject!.net.toStringAsFixed(2)} net · D ${weakestExamSubject!.correct} / Y ${weakestExamSubject!.wrong} / B ${weakestExamSubject!.empty}', style: const TextStyle(color: Colors.blueGrey)),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: FilledButton.tonalIcon(onPressed: _addWeakSubjectToToday, icon: const Icon(Icons.add_task), label: const Text('Bu dersi bugünkü plana ekle · 40 dk'))),
      ]))),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.support_agent, color: blue),
            SizedBox(width: 8),
            Text('KOCIO koç müdahale merkezi', style: TextStyle(color: navy, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Text(coachingIntervention, style: const TextStyle(color: navy, height: 1.35)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFF1F6FF), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('NEDEN BU ÖNERİ?', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
              const SizedBox(height: 4),
              Text(coachingImpact, style: const TextStyle(color: navy, fontSize: 12, height: 1.35)),
            ]),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: [
            Chip(avatar: const Icon(Icons.pending_actions, size: 16), label: Text('$pendingTasks bekleyen günlük görev')),
            Chip(avatar: const Icon(Icons.calendar_month, size: 16), label: Text('$pendingWeekEntries haftalık görev')),
          ]),
          const SizedBox(height: 6),
          SizedBox(width: double.infinity, child: FilledButton.tonalIcon(
            onPressed: pendingTasks >= 3 ? _openDailyRecovery : _addCoachingAction,
            icon: Icon(pendingTasks >= 3 ? Icons.checklist : Icons.playlist_add_check),
            label: Text(pendingTasks >= 3 ? 'Günlük görevleri önceliklendir' : 'Öneriyi bugünkü plana ekle · 35 dk'),
          )),
        ]),
      ),
    ),
    Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.assignment_turned_in_outlined, color: blue),
            const SizedBox(width: 8),
            const Expanded(child: Text('Koçla belirlenen adımlar', style: TextStyle(color: navy, fontWeight: FontWeight.w900))),
            Text('${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty && e.actionDone).length}/${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).length}', style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Builder(builder: (context) {
            final followUps = coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).toList();
            final done = followUps.where((e) => e.actionDone).length;
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              LinearProgressIndicator(value: followUps.isEmpty ? 0 : done / followUps.length, minHeight: 7),
              const SizedBox(height: 7),
              Text(followUps.isEmpty ? 'Koç görüşmesinden sonra belirlenen adımlar burada görünecek.' : '${followUps.length - done} adım bekliyor · ${done} adım tamamlandı', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: OutlinedButton.icon(
                onPressed: () => setState(() => tab = 3),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Koç kayıtlarını görüntüle'),
              )),
            ]);
          }),
        ]),
      ),
    ),
    _sectionTitle('Konu takibi', onTap: () => setState(() => tab = 4)),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${topics.where((t) => t.completed).length}/${topics.length} konu tamamlandı', style: const TextStyle(fontWeight: FontWeight.bold, color: navy)), const SizedBox(height: 8), LinearProgressIndicator(value: topics.isEmpty ? 0 : topics.fold<int>(0, (a, t) => a + t.percent) / (topics.length * 100)), const SizedBox(height: 6), Text('Ortalama konu ilerlemesi %${topics.isEmpty ? 0 : (topics.fold<int>(0, (a, t) => a + t.percent) / topics.length).round()}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12))]))),
    _sectionTitle('Son deneme', onTap: () => setState(() => tab = 2)),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: exams.isEmpty ? const Text('Henüz deneme kaydı yok. İlk denemeni ekleyebilirsin.') : Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(exams.first.name, style: const TextStyle(fontWeight: FontWeight.bold)), Text('${exams.first.net.toStringAsFixed(2)} net', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 20))]))),
  ]);

  Widget _stat(IconData icon, String value, String label) => Card(clipBehavior: Clip.antiAlias, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, color: blue, size: 23), const SizedBox(height: 6), FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, maxLines: 1, style: const TextStyle(color: navy, fontSize: 22, fontWeight: FontWeight.w900))), const SizedBox(height: 2), Flexible(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.blueGrey, fontSize: 11, height: 1.1)))])));
  Widget _sectionTitle(String title, {VoidCallback? onTap}) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(title, style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 18)), if (onTap != null) TextButton(onPressed: onTap, child: const Text('Tümünü gör'))]));
  Widget _taskTile(StudyTask task) => Card(child: CheckboxListTile(value: task.done, activeColor: blue, onChanged: (v) { setState(() => task.done = v ?? false); _save(); }, title: Text(task.title, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${task.subject} · ${task.minutes} dakika'), secondary: IconButton(tooltip: 'Görevi sil', icon: const Icon(Icons.delete_outline, color: Colors.blueGrey), onPressed: () { setState(() => tasks.remove(task)); _save(); }), controlAffinity: ListTileControlAffinity.leading, contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2)));

  Widget _plan() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Çalışma planım'),
    const Text('Görevleri tamamladıkça işaretle. İlerlemen otomatik kaydedilir.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    ...tasks.map((t) => _taskTile(t)),
    const SizedBox(height: 10),
    OutlinedButton.icon(onPressed: _addTask, icon: const Icon(Icons.add), label: const Text('Görev ekle')),
  ]);

  Future<void> _syncStudentExamProfilesToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) return;
    final catalogRows = await client.from('exam_catalog')
        .select('id,code,name').eq('is_active', true);
    final catalog = List<Map<String, dynamic>>.from(catalogRows);
    final selected = <String>{...examGoals, examGoal}
        .where((value) => value.trim().isNotEmpty).toList();
    final aliases = <String, String>{
      'KPSS': 'KPSS_LISANS',
      'KPSS LİSANS': 'KPSS_LISANS',
      'KPSS ÖN LİSANS': 'KPSS_ONLISANS',
      'KPSS ON LISANS': 'KPSS_ONLISANS',
      'KPSS ORTAÖĞRETİM': 'KPSS_ORTAOGRETIM',
      'KPSS ORTAOGRETIM': 'KPSS_ORTAOGRETIM',
      'KPSS DHBT': 'KPSS_DHBT',
      'AGS': 'AGS',
      'MEB-AGS': 'AGS',
      'ÖABT': 'OABT',
      'İOKBS': 'IOKBS',
      'YÖKDİL': 'YOKDIL',
      'E-YDS': 'E_YDS',
      'E-TEP': 'E_TEP',
      'TR-YÖS': 'TR_YOS',
      'MSÜ': 'MSU',
    };
    final rows = <Map<String, dynamic>>[];
    for (final value in selected) {
      final normalized = value.trim().toLowerCase();
      final upper = value.trim().toUpperCase();
      final code = aliases[upper] ??
          upper.replaceAll(RegExp(r'[^A-Z0-9]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
      final matches = catalog.where((row) =>
        (row['code'] as String).toUpperCase() == code ||
        (row['name'] as String).trim().toLowerCase() == normalized
      ).toList();
      if (matches.isNotEmpty) {
        rows.add({
          'student_user_id': user.id,
          'exam_id': matches.first['id'],
          'is_primary': value.trim().toLowerCase() == examGoal.trim().toLowerCase(),
        });
      }
    }
    final selectedIds = rows.map((row) => row['exam_id'].toString()).toSet();
    final existingRows = await client.from('student_exam_profiles')
        .select('exam_id').eq('student_user_id', user.id);
    for (final existing in List<Map<String, dynamic>>.from(existingRows)) {
      final existingId = existing['exam_id'].toString();
      if (!selectedIds.contains(existingId)) {
        await client.from('student_exam_profiles').delete()
            .eq('student_user_id', user.id).eq('exam_id', existingId);
      }
    }
    if (rows.isNotEmpty) {
      await client.from('student_exam_profiles').update({'is_primary': false})
          .eq('student_user_id', user.id);
      await client.from('student_exam_profiles').upsert(
        rows,
        onConflict: 'student_user_id,exam_id',
      );
    }
  }

  Future<void> _loadStudentExamStructures() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      if (mounted) setState(() => examStructureError = 'Sınav programını buluttan görüntülemek için KOCIO hesabına giriş yap.');
      return;
    }
    if (mounted) setState(() { examStructureLoading = true; examStructureError = null; });
    try {
      final client = Supabase.instance.client;
      final userId = client.auth.currentUser!.id;
      final profileRows = await client.from('student_exam_profiles')
          .select('exam_id,is_primary,exam_catalog(id,code,name,category,education_level,description)')
          .eq('student_user_id', userId);
      final structures = <Map<String, dynamic>>[];
      for (final raw in List<Map<String, dynamic>>.from(profileRows)) {
        final catalogValue = raw['exam_catalog'];
        if (catalogValue is! Map) continue;
        final catalog = Map<String, dynamic>.from(catalogValue);
        final examId = catalog['id'].toString();
        final sessionsRaw = await client.from('exam_sessions')
            .select('id,code,name,duration_minutes,question_count,valid_from,valid_until,source_title,source_url,verified_at')
            .eq('exam_id', examId).eq('is_active', true).order('sort_order');
        final subjectsRaw = await client.from('exam_subjects')
            .select('id,code,name,question_count,session_id,source_title,source_url,verified_at')
            .eq('exam_id', examId).eq('is_active', true).order('sort_order');
        final subjects = List<Map<String, dynamic>>.from(subjectsRaw);
        for (final subject in subjects) {
          final topicRows = await client.from('exam_topics')
              .select('id,name,parent_topic_id,source_title,source_url,verified_at,curriculum_year,verification_status')
              .eq('subject_id', subject['id']).eq('is_active', true).order('sort_order');
          subject['topics'] = List<Map<String, dynamic>>.from(topicRows);
        }
        structures.add({
          ...catalog,
          'is_primary': raw['is_primary'] == true,
          'sessions': List<Map<String, dynamic>>.from(sessionsRaw),
          'subjects': subjects,
        });
      }
      structures.sort((a, b) => (a['is_primary'] == true ? 0 : 1).compareTo(b['is_primary'] == true ? 0 : 1));
      if (mounted) setState(() => studentExamStructures = structures);
    } on PostgrestException catch (e) {
      if (mounted) setState(() => examStructureError = 'Sınav programı yüklenemedi: ${e.message}');
    } catch (_) {
      if (mounted) setState(() => examStructureError = 'Sınav programı alınamadı. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => examStructureLoading = false);
    }
  }

  Widget _examProgram() => RefreshIndicator(
    onRefresh: _loadStudentExamStructures,
    child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [navy, blue], begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.school_rounded, color: Colors.white, size: 30),
          const SizedBox(height: 10),
          const Text('SINAV PROGRAMIM', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 5),
          Text(examGoal, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900)),
          const SizedBox(height: 5),
          Text('${examGoals.length} hedef sınav · ${studentExamStructures.length} bulut kaydı', style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 12),
          if (targetNote.isNotEmpty) Text(targetNote, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        ]),
      ),
      const SizedBox(height: 14),
      Row(children: [
        const Expanded(child: Text('Hedef sınavlarım', style: TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 17))),
        IconButton(onPressed: _loadStudentExamStructures, tooltip: 'Yenile', icon: const Icon(Icons.refresh, color: blue)),
        TextButton.icon(onPressed: _editProfile, icon: const Icon(Icons.edit_outlined, size: 17), label: const Text('Düzenle')),
      ]),
      if (examStructureLoading) const Padding(padding: EdgeInsets.all(22), child: Center(child: CircularProgressIndicator())),
      if (examStructureError != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Text(examStructureError!, style: const TextStyle(color: Colors.blueGrey)))),
      if (!examStructureLoading && studentExamStructures.isEmpty && examStructureError == null)
        const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Henüz buluta eşitlenmiş sınav bulunmuyor. Profilinden sınavlarını seçip KOCIO hesabına giriş yaptıktan sonra yenile.', style: TextStyle(color: Colors.blueGrey)))),
      ...studentExamStructures.map((exam) {
        final sessions = List<Map<String, dynamic>>.from(exam['sessions'] as List);
        final subjects = List<Map<String, dynamic>>.from(exam['subjects'] as List);
        final sourceTitle = sessions.isNotEmpty
            ? (sessions.first['source_title'] ?? '').toString()
            : (subjects.isNotEmpty ? (subjects.first['source_title'] ?? '').toString() : '');
        final sourceUrl = sessions.isNotEmpty
            ? (sessions.first['source_url'] ?? '').toString()
            : (subjects.isNotEmpty ? (subjects.first['source_url'] ?? '').toString() : '');
        return Card(
          child: Padding(padding: const EdgeInsets.all(15), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(width: 42, height: 42, decoration: BoxDecoration(color: blue.withValues(alpha: .1), borderRadius: BorderRadius.circular(13)), child: const Icon(Icons.school_outlined, color: blue)),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((exam['name'] ?? '').toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 16)),
                Text('${exam['category']} · ${exam['education_level']}', style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
              ])),
              if (exam['is_primary'] == true) const Chip(label: Text('Ana hedef'), visualDensity: VisualDensity.compact, labelStyle: TextStyle(color: navy, fontSize: 10)),
            ]),
            if ((exam['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(exam['description'].toString(), style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
            ],
            const Divider(height: 22),
            Row(children: [
              Expanded(child: _examMetric(Icons.event_note_outlined, '${sessions.length}', 'Oturum')),
              Expanded(child: _examMetric(Icons.menu_book_outlined, '${subjects.length}', 'Ders')),
              Expanded(child: _examMetric(Icons.account_tree_outlined, '${subjects.fold<int>(0, (sum, subject) => sum + ((subject['topics'] as List?)?.length ?? 0))}', 'Konu')),
            ]),
            if (sessions.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('SINAV OTURUMLARI', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
              ...sessions.map((session) => ListTile(
                dense: true, contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_outlined, color: blue, size: 19),
                title: Text(session['name'].toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                subtitle: Text([
                  if (session['duration_minutes'] != null) '${session['duration_minutes']} dakika',
                  if (session['question_count'] != null) '${session['question_count']} soru',
                ].join(' · ')),
              )),
            ],
            if (subjects.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Text('DERS VE KONU BAŞLIKLARI', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5)),
              ...subjects.map((subject) {
                final subjectTopics = List<Map<String, dynamic>>.from(subject['topics'] as List);
                return ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(left: 12, bottom: 8),
                  leading: const Icon(Icons.menu_book_outlined, color: blue, size: 20),
                  title: Text(subject['name'].toString(), style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                  subtitle: Text('${subjectTopics.length} konu${subject['question_count'] == null ? '' : ' · ${subject['question_count']} soru'}'),
                  children: subjectTopics.isEmpty
                      ? [const ListTile(dense: true, title: Text('Bu ders için konu başlığı henüz eklenmedi.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)))]
                      : subjectTopics.map((topic) {
                        final topicStatus = (topic['verification_status'] ?? 'draft').toString();
                        final topicSource = (topic['source_title'] ?? '').toString();
                        final topicYear = (topic['curriculum_year'] ?? '').toString();
                        return ListTile(
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Icon(topicStatus == 'verified' ? Icons.verified_rounded : Icons.circle_outlined, size: 15, color: topicStatus == 'verified' ? Colors.teal : Colors.blueGrey),
                          title: Text(topic['name'].toString(), style: const TextStyle(fontSize: 13)),
                          subtitle: topicSource.isEmpty && topicYear.isEmpty
                              ? const Text('Kaynak doğrulaması bekleniyor', style: TextStyle(fontSize: 10, color: Colors.blueGrey))
                              : Text([if (topicYear.isNotEmpty) topicYear, if (topicSource.isNotEmpty) topicSource, if (topicStatus != 'verified') 'Doğrulama bekliyor'].join(' · '), style: const TextStyle(fontSize: 10, color: Colors.blueGrey)),
                        );
                      }).toList(),
                );
              }),
            ],
            if (sessions.isEmpty && subjects.isEmpty) const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Bu sınav için oturum, ders ve konu içerikleri henüz tanımlanmamış. Resmî kılavuz doğrulanmadan içerik veya puanlama kuralı gösterilmeyecek.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
            ),
            if (sourceTitle.isNotEmpty) ...[
              const Divider(height: 20),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.verified_outlined, color: Colors.teal, size: 17),
                const SizedBox(width: 7),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('RESMÎ KAYNAK BİLGİSİ', style: TextStyle(color: Colors.teal, fontSize: 10, fontWeight: FontWeight.w900)),
                  Text(sourceTitle, style: const TextStyle(color: navy, fontSize: 11, fontWeight: FontWeight.w700)),
                  if (sourceUrl.isNotEmpty) SelectableText(sourceUrl, style: const TextStyle(color: blue, fontSize: 10)),
                ])),
              ]),
            ],
          ])),
        );
      }),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: _loadStudentExamStructures, icon: const Icon(Icons.cloud_sync_outlined), label: const Text('Sınav programını yenile')),
    ]),
  );

  Widget _examMetric(IconData icon, String value, String label) => Column(children: [
    Icon(icon, color: blue, size: 19),
    const SizedBox(height: 4),
    Text(value, style: const TextStyle(color: navy, fontSize: 17, fontWeight: FontWeight.w900)),
    Text(label, style: const TextStyle(color: Colors.blueGrey, fontSize: 10)),
  ]);

  Future<void> _syncProfileToCloud() async {
    if (!supabaseConfigured) return;
    await _activateAccountStorage();
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    try {
      final remote = await client.from('profiles')
          .select('display_name,exam_goal,target_note')
          .eq('id', user.id)
          .maybeSingle();
      if (remote != null && mounted) {
        setState(() {
          final remoteName = (remote['display_name'] ?? '').toString().trim();
          final remoteGoal = (remote['exam_goal'] ?? '').toString().trim();
          final remoteTarget = (remote['target_note'] ?? '').toString().trim();
          if (remoteName.isNotEmpty && student == 'Demo Öğrenci') student = remoteName;
          if (remoteGoal.isNotEmpty && examGoal.isEmpty) examGoal = remoteGoal;
          if (remoteTarget.isNotEmpty && targetNote == 'Hedefini belirle') targetNote = remoteTarget;
        });
      }
      await client.from('profiles').update({
        'display_name': student,
        'exam_goal': examGoal,
        'target_note': targetNote,
      }).eq('id', user.id);
      await _syncStudentExamProfilesToCloud();
      await _restoreCloudLearningData();
      await _save();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profil, deneme sonuçları ve konu ilerlemen KOCIO hesabıyla eşitlendi.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Bulut eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bulut eşitleme tamamlanamadı. Daha sonra tekrar dene.')));
    }
  }

  Future<void> _syncStudentTasksToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (tasks.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek günlük görev bulunmuyor.')));
      return;
    }
    try {
      await client.from('study_tasks').upsert(
        tasks.map((task) => {
          'student_user_id': user.id,
          'client_key': task.id,
          'title': task.title,
          'subject': task.subject,
          'minutes': task.minutes,
          'status': task.done ? 'completed' : 'pending',
          'source': 'student',
          'created_by_user_id': user.id,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${tasks.length} günlük görev bulutla eşitlendi.')),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Görev eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Günlük görevler eşitlenemedi. Daha sonra tekrar dene.')));
    }
  }

  Future<void> _restoreCloudLearningData() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) return;
    final remoteTopics = await client.from('student_topic_progress')
        .select('topic_id,progress_percent,questions_solved,correct_count,wrong_count,empty_count,last_studied_at,exam_topics!inner(name,exam_subjects!inner(name))')
        .eq('student_user_id', user.id);
    final topicMap = <String, TopicProgress>{
      for (final topic in topics) '${topic.subject.toLowerCase()}|${topic.topic.toLowerCase()}': topic,
    };
    for (final row in remoteTopics) {
      final topicRow = Map<String, dynamic>.from(row['exam_topics'] as Map);
      final subjectRow = Map<String, dynamic>.from(topicRow['exam_subjects'] as Map);
      final item = TopicProgress(
        (subjectRow['name'] ?? 'Genel').toString(),
        (topicRow['name'] ?? 'Konu').toString(),
        (row['progress_percent'] as num?)?.toInt() ?? 0,
        completed: (row['progress_percent'] as num?)?.toInt() == 100,
        topicId: row['topic_id']?.toString(),
        questionsSolved: (row['questions_solved'] as num?)?.toInt() ?? 0,
        correctCount: (row['correct_count'] as num?)?.toInt() ?? 0,
        wrongCount: (row['wrong_count'] as num?)?.toInt() ?? 0,
        emptyCount: (row['empty_count'] as num?)?.toInt() ?? 0,
        lastStudiedAt: row['last_studied_at']?.toString(),
      );
      topicMap['${item.subject.toLowerCase()}|${item.topic.toLowerCase()}'] = item;
    }
    if (mounted && remoteTopics.isNotEmpty) setState(() => topics = topicMap.values.toList());
    final remoteTasks = await client.from('study_tasks')
        .select('client_key,title,subject,minutes,status')
        .eq('student_user_id', user.id)
        .eq('source', 'student');
    final taskMap = <String, StudyTask>{
      for (final task in tasks) task.id: task,
    };
    for (final row in remoteTasks) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      taskMap[key] = StudyTask(
        row['title'] as String,
        (row['subject'] ?? 'Genel') as String,
        (row['minutes'] as num).toInt(),
        done: row['status'] == 'completed',
        id: key,
      );
    }
    final remoteExams = await client.from('exam_records')
        .select('name,taken_at,correct,wrong,empty,subject_results')
        .eq('student_user_id', user.id)
        .order('taken_at', ascending: false);
    final examMap = <String, ExamRecord>{
      for (final exam in exams)
        '${exam.name}|${exam.date}|${exam.correct}|${exam.wrong}|${exam.empty}': exam,
    };
    for (final row in remoteExams) {
      final date = DateTime.parse(row['taken_at'] as String).toLocal().toIso8601String().substring(0, 10);
      final results = ((row['subject_results'] as List?) ?? [])
          .map((item) => SubjectExamResult.fromJson(Map<String, dynamic>.from(item as Map)))
          .toList();
      final exam = ExamRecord(
        row['name'] as String,
        date,
        (row['correct'] as num).toInt(),
        (row['wrong'] as num).toInt(),
        (row['empty'] as num).toInt(),
        subjectResults: results,
      );
      examMap['${exam.name}|${exam.date}|${exam.correct}|${exam.wrong}|${exam.empty}'] = exam;
    }
    final remoteWeekPlan = await client.from('week_plan_entries')
        .select('client_key,day,subject,task,minutes,done')
        .eq('student_user_id', user.id);
    final remoteNotes = await client.from('student_notes')
        .select('client_key,content')
        .eq('student_user_id', user.id)
        .order('updated_at', ascending: false);
    final noteMap = <String, StudentNote>{for (final note in notes) note.id: note};
    for (final row in remoteNotes) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      noteMap[key] = StudentNote(row['content'] as String, id: key);
    }
    final remoteFocusSessions = await client.from('focus_sessions')
        .select('client_key,session_date,minutes')
        .eq('student_user_id', user.id)
        .order('session_date', ascending: false);
    final focusMap = <String, FocusSession>{for (final session in focusSessions) session.id: session};
    for (final row in remoteFocusSessions) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      final date = DateTime.parse(row['session_date'] as String).toIso8601String();
      focusMap[key] = FocusSession(date, (row['minutes'] as num).toInt(), id: key);
    }
    final weekPlanMap = <String, WeekPlanEntry>{
      for (final entry in weekPlan) entry.id: entry,
    };
    for (final row in remoteWeekPlan) {
      final key = (row['client_key'] ?? '').toString();
      if (key.isEmpty) continue;
      weekPlanMap[key] = WeekPlanEntry(
        row['day'] as String,
        row['subject'] as String,
        row['task'] as String,
        (row['minutes'] as num).toInt(),
        done: row['done'] == true,
        id: key,
      );
    }
    if (!mounted) return;
    setState(() {
      topics = topicMap.values.toList();
      tasks = taskMap.values.toList();
      exams = examMap.values.toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      weekPlan = weekPlanMap.values.toList();
      notes = noteMap.values.toList();
      focusSessions = focusMap.values.toList()
        ..sort((a, b) => b.date.compareTo(a.date));
    });
  }

  Future<void> _syncWeekPlanToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')),
      );
      return;
    }
    if (weekPlan.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Eşitlenecek haftalık görev bulunmuyor.')),
      );
      return;
    }
    try {
      await client.from('week_plan_entries').upsert(
        weekPlan.map((entry) => {
          'student_user_id': user.id,
          'client_key': entry.id,
          'day': entry.day,
          'subject': entry.subject,
          'task': entry.task,
          'minutes': entry.minutes,
          'done': entry.done,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${weekPlan.length} haftalık görev bulutla eşitlendi.')),
        );
      }
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Haftalık plan eşitleme başarısız: ${e.message}')),
      );
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Haftalık plan eşitlenemedi. Supabase 0009 migration dosyasını kontrol et.')),
      );
    }
  }

  Future<void> _syncStudentNotesToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (notes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek öğrenci notu bulunmuyor.')));
      return;
    }
    try {
      await client.from('student_notes').upsert(
        notes.map((note) => {
          'student_user_id': user.id,
          'client_key': note.id,
          'content': note.content,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${notes.length} öğrenci notu bulutla eşitlendi.')),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Not eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Notlar eşitlenemedi. Supabase 0009 migration dosyasını kontrol et.')));
    }
  }

  Future<void> _syncFocusSessionsToCloud() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (!supabaseConfigured || user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (focusSessions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek odak oturumu bulunmuyor.')));
      return;
    }
    try {
      await client.from('focus_sessions').upsert(
        focusSessions.map((session) => {
          'student_user_id': user.id,
          'client_key': session.id,
          'session_date': DateTime.parse(session.date).toLocal().toIso8601String().substring(0, 10),
          'minutes': session.minutes,
        }).toList(),
        onConflict: 'student_user_id,client_key',
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${focusSessions.length} odak oturumu bulutla eşitlendi.')),
      );
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Odak geçmişi eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Odak geçmişi eşitlenemedi. Supabase 0009 migration dosyasını kontrol et.')));
    }
  }

  Future<void> _syncExamsToCloud() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce Supabase hesabına giriş yapmalısın.')));
      return;
    }
    if (exams.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek deneme sonucu bulunmuyor.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Deneme sonuçlarını eşitle'),
        content: Text('${exams.length} yerel deneme sonucu kontrol edilecek. Bulutta zaten bulunan kayıtlar yeniden eklenmeyecek. Devam edilsin mi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kontrol et ve eşitle')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final userId = Supabase.instance.client.auth.currentUser!.id;
    try {
      final client = Supabase.instance.client;
      final existingRows = await client.from('exam_records').select('name,taken_at,correct,wrong,empty').eq('student_user_id', userId);
      String recordKey(String name, DateTime takenAt, int correct, int wrong, int empty) =>
          '${name.trim()}|${takenAt.toUtc().millisecondsSinceEpoch}|$correct|$wrong|$empty';
      final existingKeys = existingRows.map((row) => recordKey(
        row['name'] as String,
        DateTime.parse(row['taken_at'] as String),
        (row['correct'] as num).toInt(),
        (row['wrong'] as num).toInt(),
        (row['empty'] as num).toInt(),
      )).toSet();
      final pendingRows = <Map<String, dynamic>>[];
      for (final exam in exams) {
        final parsedDate = DateTime.tryParse(exam.date) ?? DateTime.now();
        final takenAt = parsedDate.toUtc();
        final key = recordKey(exam.name, takenAt, exam.correct, exam.wrong, exam.empty);
        if (existingKeys.add(key)) {
          pendingRows.add({
            'student_user_id': userId,
            'name': exam.name,
            'taken_at': takenAt.toIso8601String(),
            'correct': exam.correct,
            'wrong': exam.wrong,
            'empty': exam.empty,
            'subject_results': exam.subjectResults.map((result) => result.toJson()).toList(),
          });
        }
      }
      if (pendingRows.isEmpty) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bütün deneme sonuçları zaten bulutta kayıtlı. Yeni kayıt eklenmedi.')));
        return;
      }
      await client.from('exam_records').insert(pendingRows);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${pendingRows.length} yeni deneme buluta aktarıldı. ${exams.length - pendingRows.length} tekrar kayıt atlandı.')));
    } on PostgrestException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Deneme eşitleme başarısız: ${e.message}')));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme sonuçları eşitlenemedi. Daha sonra tekrar dene.')));
    }
  }
  Future<String?> _resolveTopicId(TopicProgress topic) async {
    if (topic.topicId != null) return topic.topicId;
    final rows = await Supabase.instance.client.from('exam_topics')
        .select('id,name,exam_subjects!inner(name)')
        .eq('name', topic.topic)
        .eq('is_active', true);
    for (final row in rows) {
      final subjectRow = Map<String, dynamic>.from(row['exam_subjects'] as Map);
      if ((subjectRow['name'] ?? '').toString().toLowerCase() == topic.subject.toLowerCase()) {
        topic.topicId = row['id'].toString();
        return topic.topicId;
      }
    }
    return null;
  }

  Future<void> _saveTopicProgress(TopicProgress topic, {bool showMessage = false}) async {
    await _save();
    final user = Supabase.instance.client.auth.currentUser;
    if (!supabaseConfigured || user == null) return;
    try {
      final topicId = await _resolveTopicId(topic);
      if (topicId == null) {
        if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Bu konu sınav konu kataloğunda bulunamadı. Yerel kaydın korundu.')),
        );
        return;
      }
      await Supabase.instance.client.from('student_topic_progress').upsert({
        'student_user_id': user.id,
        'topic_id': topicId,
        'progress_percent': topic.completed ? 100 : topic.percent,
        'questions_solved': topic.questionsSolved,
        'correct_count': topic.correctCount,
        'wrong_count': topic.wrongCount,
        'empty_count': topic.emptyCount,
        'last_studied_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'student_user_id,topic_id');
      if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Konu ilerlemesi güvenli bulut hesabına kaydedildi.')),
      );
    } on PostgrestException catch (e) {
      if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Bulut kaydı yapılamadı: ${e.message}')),
      );
    } catch (_) {
      if (showMessage && mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bulut kaydı yapılamadı. Yerel kayıt korundu.')),
      );
    }
  }

  Future<void> _syncTopicsToCloud() async {
    final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce KOCIO hesabına giriş yapmalısın.')));
      return;
    }
    if (topics.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Eşitlenecek konu ilerlemesi bulunmuyor.')));
      return;
    }
    var saved = 0;
    var unmatched = 0;
    for (final topic in topics) {
      final topicId = await _resolveTopicId(topic);
      if (topicId == null) { unmatched++; continue; }
      await Supabase.instance.client.from('student_topic_progress').upsert({
        'student_user_id': user.id,
        'topic_id': topicId,
        'progress_percent': topic.completed ? 100 : topic.percent,
        'questions_solved': topic.questionsSolved,
        'correct_count': topic.correctCount,
        'wrong_count': topic.wrongCount,
        'empty_count': topic.emptyCount,
        'last_studied_at': topic.lastStudiedAt ?? DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'student_user_id,topic_id');
      saved++;
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${saved} konu buluta aktarıldı.${unmatched > 0 ? ' ${unmatched} konu katalogla eşleşmedi; yerel kaydı korundu.' : ''}'),
    ));
  }

  Map<String, dynamic> _buildLocalBackup() => {
    'format': 'kocio-local-backup',
    'version': 1,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'student': student, 'studentId': studentId, 'institutionName': institutionName,
    'coachName': coachName, 'examGoal': examGoal, 'examGoals': examGoals, 'targetNote': targetNote,
    'tasks': tasks.map((e) => e.toJson()).toList(),
    'notes': notes.map((e) => e.toJson()).toList(), 'coachingHistory': coachingHistory, 'coachAgenda': coachAgenda,
    'coachFeedbacks': coachFeedbacks.map((e) => e.toJson()).toList(),
    'coachAssignments': coachAssignments.map((e) => e.toJson()).toList(),
    'exams': exams.map((e) => e.toJson()).toList(),
    'topics': topics.map((e) => e.toJson()).toList(),
    'weeklyGoalHours': weeklyGoalHours,
    'focusSessions': focusSessions.map((e) => e.toJson()).toList(),
    'weekPlan': weekPlan.map((e) => e.toJson()).toList(),
  };

  Future<void> _copyLocalBackup() async {
    await Clipboard.setData(ClipboardData(text: const JsonEncoder.withIndent('  ').convert(_buildLocalBackup())));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('KOCIO yedeği panoya kopyalandı. Güvenli bir yerde sakla.')));
  }

  Future<void> _restoreLocalBackup() async {
    final clipboard = await Clipboard.getData('text/plain');
    final raw = clipboard?.text;
    if (raw == null || raw.trim().isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Panoda yedek verisi bulunamadı.')));
      return;
    }
    Map<String, dynamic> backup;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) throw const FormatException('Yedek biçimi geçersiz.');
      backup = Map<String, dynamic>.from(decoded);
      if (backup['format'] != 'kocio-local-backup' || backup['version'] != 1) throw const FormatException('Bu KOCIO yedeği desteklenmiyor.');
      for (final key in ['tasks','notes','coachingHistory','coachAgenda','coachFeedbacks','coachAssignments','exams','topics','focusSessions','weekPlan']) {
        if (backup[key] != null && backup[key] is! List) throw FormatException('Yedekte $key alanı hatalı.');
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yedek okunamadı: $e')));
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yedek geri yüklensin mi?'),
        content: const Text('Mevcut cihaz verilerinin yerini panodaki KOCIO yedeği alacak. Önce mevcut verilerini yedeklemen önerilir.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Geri yükle')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      setState(() {
        student = backup['student'] as String? ?? 'Öğrenci';
        studentId = backup['studentId'] as String? ?? studentId;
        institutionName = backup['institutionName'] as String? ?? '';
        coachName = backup['coachName'] as String? ?? '';
        examGoal = backup['examGoal'] as String? ?? '';
        examGoals = List<String>.from((backup['examGoals'] as List?) ?? (examGoal.isEmpty ? <String>[] : <String>[examGoal]));
        targetNote = backup['targetNote'] as String? ?? 'Hedefini belirle';
        tasks = ((backup['tasks'] as List?) ?? []).map((e) => StudyTask.fromJson(Map<String, dynamic>.from(e))).toList();
        notes = ((backup['notes'] as List?) ?? []).map((item) {
          if (item is Map) return StudentNote.fromJson(Map<String, dynamic>.from(item));
          return StudentNote(item.toString());
        }).toList();
        coachingHistory = List<String>.from((backup['coachingHistory'] as List?) ?? []);
        coachAgenda = List<String>.from((backup['coachAgenda'] as List?) ?? []);
        coachFeedbacks = ((backup['coachFeedbacks'] as List?) ?? []).map((e) => CoachFeedback.fromJson(Map<String, dynamic>.from(e))).toList();
        coachAssignments = ((backup['coachAssignments'] as List?) ?? []).map((e) => CoachAssignment.fromJson(Map<String, dynamic>.from(e))).toList();
        exams = ((backup['exams'] as List?) ?? []).map((e) => ExamRecord.fromJson(Map<String, dynamic>.from(e))).toList();
        topics = ((backup['topics'] as List?) ?? []).map((e) => TopicProgress.fromJson(Map<String, dynamic>.from(e))).toList();
        weeklyGoalHours = ((backup['weeklyGoalHours'] as num?)?.toInt() ?? 24).clamp(1, 100).toInt();
        focusSessions = ((backup['focusSessions'] as List?) ?? []).map((e) => FocusSession.fromJson(Map<String, dynamic>.from(e))).toList();
        weekPlan = ((backup['weekPlan'] as List?) ?? []).map((e) => WeekPlanEntry.fromJson(Map<String, dynamic>.from(e))).toList();
      });
      await _save();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('KOCIO yedeği geri yüklendi.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Yedek geri yüklenemedi: $e')));
    }
  }
  Future<void> _loadExamCatalog() async {
    if (!supabaseConfigured || Supabase.instance.client.auth.currentUser == null) {
      if (mounted) setState(() => examCatalogError = 'Sınav kataloğunu görüntülemek için KOCIO hesabına giriş yap. Mevcut sınav adlarını elle de girebilirsin.');
      return;
    }
    if (mounted) setState(() { examCatalogLoading = true; examCatalogError = null; });
    try {
      final rows = await Supabase.instance.client.from('exam_catalog')
          .select('id,code,name,category,education_level,description')
          .eq('is_active', true).order('sort_order');
      if (!mounted) return;
      setState(() => examCatalog = List<Map<String, dynamic>>.from(rows));
    } on PostgrestException catch (e) {
      if (mounted) setState(() => examCatalogError = 'Sınav kataloğu alınamadı: ${e.message}');
    } catch (_) {
      if (mounted) setState(() => examCatalogError = 'Sınav kataloğu şu anda yüklenemiyor.');
    } finally {
      if (mounted) setState(() => examCatalogLoading = false);
    }
  }

  Future<void> _editProfile() async {
    await _loadExamCatalog();
    if (!mounted) return;
    final name = TextEditingController(text: student);
    final institution = TextEditingController(text: institutionName);
    final coach = TextEditingController(text: coachName);
    final exam = TextEditingController(text: examGoal);
    final examsController = TextEditingController(text: examGoals.join(', '));
    final target = TextEditingController(text: targetNote);
    final searchController = TextEditingController();
    final selectedCatalogNames = <String>{...examGoals};
    final ok = await showDialog<bool>(context: context, builder: (dialogContext) {
      return StatefulBuilder(builder: (context, refreshDialog) {
        final query = searchController.text.trim().toLowerCase();
        final filteredCatalog = examCatalog.where((item) {
          final searchable = '${item['name']} ${item['category']} ${item['education_level']} ${item['description']}'.toLowerCase();
          return query.isEmpty || searchable.contains(query);
        }).toList();
        final grouped = <String, List<Map<String, dynamic>>>{};
        for (final item in filteredCatalog) {
          grouped.putIfAbsent((item['category'] ?? 'Diğer').toString(), () => []).add(item);
        }
        return AlertDialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
          titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
          contentPadding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
          title: const Row(children: [
            CircleAvatar(backgroundColor: Color(0xFFEAF2FF), child: Icon(Icons.person_outline_rounded, color: navy)),
            SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Profil ve kişisel bilgiler', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: navy)),
              SizedBox(height: 2),
              Text('Hesap bilgilerini ve çalışma hedeflerini yönet', style: TextStyle(fontSize: 11, color: Colors.blueGrey, fontWeight: FontWeight.normal)),
            ])),
          ]),
          content: SizedBox(
            width: 520,
            height: MediaQuery.of(context).size.height * .68,
            child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  title: const Text('Cihazdaki yerel kayıt kodu', style: TextStyle(fontSize: 12, color: Colors.blueGrey)),
                  subtitle: SelectableText(studentId, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
                  trailing: IconButton(
                    tooltip: 'Kodu kopyala',
                    icon: const Icon(Icons.copy, color: blue),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: studentId));
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öğrenci kodu kopyalandı.')));
                    },
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text('Bilgi: Bu kod KOCIO giriş hesabın veya kurum davet kodun değildir. Yalnızca bu cihazdaki yerel öğrenci kaydını tanımlar.', style: TextStyle(fontSize: 12, height: 1.35, color: Colors.blueGrey)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _redeemInstitutionInvite,
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Kurum davet koduyla katıl'),
              ),
              const SizedBox(height: 12),
              const Text('VERİ VE YEDEKLEME', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: navy, letterSpacing: 0.6)),
              const SizedBox(height: 6),
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                OutlinedButton.icon(onPressed: _copyLocalBackup, icon: const Icon(Icons.backup_outlined), label: const Text('Yedeği kopyala')),
                const SizedBox(height: 8),
                OutlinedButton.icon(onPressed: _restoreLocalBackup, icon: const Icon(Icons.restore), label: const Text('Yedeği yükle')),
              ]),
              const Text('Yedek panoya JSON olarak kopyalanır. Başka cihazda aynı yedek metnini panoya kopyalayıp geri yükleyebilirsin.', style: TextStyle(fontSize: 11, color: Colors.blueGrey)),
              const SizedBox(height: 12),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Ad soyad')),
              TextField(controller: institution, decoration: const InputDecoration(labelText: 'Kurum / okul (isteğe bağlı)')),
              TextField(controller: coach, decoration: const InputDecoration(labelText: 'Sorumlu koç (isteğe bağlı)')),
              const SizedBox(height: 14),
              const Text('HEDEF SINAVLAR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: navy, letterSpacing: .6)),
              const SizedBox(height: 6),
              TextField(controller: exam, decoration: const InputDecoration(labelText: 'Birincil hedef sınav', helperText: 'Örn. KPSS Lisans, LGS veya TYT')),
              const SizedBox(height: 8),
              TextField(controller: examsController, maxLines: 2, decoration: const InputDecoration(labelText: 'Diğer sınavlar (isteğe bağlı)', hintText: 'Örn. AGS, ÖABT', helperText: 'Katalog dışındaki sınavları virgülle ayırarak ekleyebilirsin.')),
              const SizedBox(height: 14),
              Row(children: [
                const Expanded(child: Text('Katalogdan sınav seç', style: TextStyle(fontWeight: FontWeight.w900, color: navy))),
                if (examCatalogLoading) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                Text('${selectedCatalogNames.length} seçili', style: const TextStyle(fontSize: 11, color: blue, fontWeight: FontWeight.w800)),
              ]),
              const SizedBox(height: 8),
              TextField(
                controller: searchController,
                onChanged: (_) => refreshDialog(() {}),
                decoration: InputDecoration(
                  hintText: 'Sınav, kategori veya eğitim düzeyi ara',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(onPressed: () { searchController.clear(); refreshDialog(() {}); }, icon: const Icon(Icons.close)),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  isDense: true,
                ),
              ),
              if (examCatalogError != null) ...[
                const SizedBox(height: 8),
                Text(examCatalogError!, style: const TextStyle(color: Colors.deepOrange, fontSize: 12)),
              ],
              if (examCatalog.isNotEmpty) ...grouped.entries.map((group) => Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(group.key.toUpperCase(), style: const TextStyle(fontSize: 10, letterSpacing: .5, color: Colors.blueGrey, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 5),
                  Wrap(spacing: 7, runSpacing: 6, children: group.value.map((item) {
                    final label = (item['name'] ?? '').toString();
                    final isSelected = selectedCatalogNames.contains(label);
                    return FilterChip(
                      selected: isSelected,
                      showCheckmark: true,
                      label: Text(label),
                      onSelected: (value) => refreshDialog(() {
                        if (value) {
                          selectedCatalogNames.add(label);
                        } else {
                          selectedCatalogNames.remove(label);
                        }
                      }),
                      selectedColor: blue.withValues(alpha: .12),
                      checkmarkColor: blue,
                      labelStyle: TextStyle(color: isSelected ? navy : Colors.blueGrey, fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500),
                      side: BorderSide(color: isSelected ? blue.withValues(alpha: .5) : const Color(0xFFE2E8F0)),
                    );
                  }).toList()),
                ]),
              )),
              if (examCatalog.isEmpty && !examCatalogLoading)
                const Text('Katalog listesi şu anda kullanılamıyor. Sınav adlarını yukarıdaki alanlara elle girebilirsin.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
              const SizedBox(height: 14),
              TextField(controller: target, decoration: const InputDecoration(labelText: 'Hedefin / hedef puanın')),
              const SizedBox(height: 14),
              const Text('VERİ EŞİTLEME', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: navy, letterSpacing: .6)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(onPressed: _loadStudentCloudTasks, icon: const Icon(Icons.assignment_outlined), label: const Text('Koç görevleri')),
                  OutlinedButton.icon(onPressed: _loadCloudFeedbackForMe, icon: const Icon(Icons.feedback_outlined), label: const Text('Geri bildirimler')),
                  OutlinedButton.icon(onPressed: _syncTopicsToCloud, icon: const Icon(Icons.menu_book_outlined), label: const Text('Konuları eşitle')),
                  OutlinedButton.icon(onPressed: _syncExamsToCloud, icon: const Icon(Icons.bar_chart_outlined), label: const Text('Denemeleri eşitle')),
                  OutlinedButton.icon(onPressed: _syncStudentTasksToCloud, icon: const Icon(Icons.checklist_outlined), label: const Text('Günlük görevler')),
                ],
              ),
            ])),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Kaydet')),
          ],
        );
      });
    });
    if (ok == true && mounted) {
      setState(() {
        student = name.text.trim().isEmpty ? 'Öğrenci' : name.text.trim();
        institutionName = institution.text.trim();
        coachName = coach.text.trim();
        examGoal = exam.text.trim();
        final typedExams = examsController.text.split(',').map((value) => value.trim()).where((value) => value.isNotEmpty);
        examGoals = <String>{if (examGoal.isNotEmpty) examGoal, ...selectedCatalogNames, ...typedExams}.toList();
        targetNote = target.text.trim().isEmpty ? 'Hedefini belirle' : target.text.trim();
      });
      await _save();
      if (supabaseConfigured && Supabase.instance.client.auth.currentUser != null) {
        await _syncProfileToCloud();
      }
    }
    name.dispose(); institution.dispose(); coach.dispose(); exam.dispose();
    examsController.dispose(); target.dispose(); searchController.dispose();
  }

  void _addPriorityTopicToToday() {
    final topic = weakestTopic;
    if (topic == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Öncelikli eksik konu bulunmuyor.')));
      return;
    }
    final exists = tasks.any((t) => !t.done && t.title == topic.topic && t.subject == topic.subject);
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu konu bugünkü planında zaten var.')));
      return;
    }
    setState(() => tasks.insert(0, StudyTask('${topic.topic} konu tekrarı ve soru çözümü', topic.subject, 40)));
    _save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${topic.topic} bugünkü planına eklendi.')));
  }

  void _addWeakSubjectToToday() {
    final result = weakestExamSubject;
    if (result == null) return;
    final exists = tasks.any((t) => !t.done && t.subject == result.subject && t.title.contains('deneme analizi'));
    if (exists) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bu ders için analiz görevi bugünkü planında zaten var.')));
      return;
    }
    setState(() => tasks.insert(0, StudyTask('${result.subject} deneme analizi ve soru çözümü', result.subject, 40)));
    _save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${result.subject} bugünkü planına eklendi.')));
  }

  Future<void> _addTask() async {
    final title = TextEditingController();
    final subject = TextEditingController();
    final duration = TextEditingController(text: '30');
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Çalışma görevi ekle'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: title, decoration: const InputDecoration(labelText: 'Görev adı')), TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')), TextField(controller: duration, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dakika'))]), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ekle'))]));
    if (ok == true && title.text.trim().isNotEmpty && mounted) { setState(() => tasks.add(StudyTask(title.text.trim(), subject.text.trim().isEmpty ? 'Genel' : subject.text.trim(), (int.tryParse(duration.text) ?? 30).clamp(5, 600).toInt()))); _save(); }
    title.dispose(); subject.dispose(); duration.dispose();
  }

  Future<void> _addTopic() async {
    final subject = TextEditingController();
    final topic = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Konu ekle'), content: Column(mainAxisSize: MainAxisSize.min, children: [TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')), TextField(controller: topic, decoration: const InputDecoration(labelText: 'Konu'))]), actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ekle'))]));
    if (ok == true && subject.text.trim().isNotEmpty && topic.text.trim().isNotEmpty && mounted) { setState(() => topics.add(TopicProgress(subject.text.trim(), topic.text.trim(), 0))); _save(); }
    subject.dispose(); topic.dispose();
  }

  Future<void> _editTopicStats(TopicProgress topic) async {
    final solved = TextEditingController(text: topic.questionsSolved.toString());
    final correct = TextEditingController(text: topic.correctCount.toString());
    final wrong = TextEditingController(text: topic.wrongCount.toString());
    final empty = TextEditingController(text: topic.emptyCount.toString());
    final ok = await showDialog<bool>(context: context, builder: (dialogContext) => AlertDialog(
      title: Text('${topic.topic} · Soru istatistikleri'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: solved, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Çözülen soru')),
        TextField(controller: correct, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Doğru')),
        TextField(controller: wrong, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Yanlış')),
        TextField(controller: empty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Boş')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
        FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kaydet')),
      ],
    ));
    if (ok == true && mounted) {
      final values = [solved, correct, wrong, empty].map((c) => int.tryParse(c.text.trim())).toList();
      if (values.any((v) => v == null || v < 0) || values[1]! + values[2]! + values[3]! > values[0]!) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Soru sayıları geçersiz. Doğru + yanlış + boş, çözülen soru sayısını aşamaz.')));
      } else {
        setState(() {
          topic.questionsSolved = values[0]!;
          topic.correctCount = values[1]!;
          topic.wrongCount = values[2]!;
          topic.emptyCount = values[3]!;
          topic.lastStudiedAt = DateTime.now().toUtc().toIso8601String();
        });
        await _saveTopicProgress(topic, showMessage: true);
      }
    }
    solved.dispose(); correct.dispose(); wrong.dispose(); empty.dispose();
  }

  Widget _topics() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Konu takip sistemi'),
    const Text('İlerlemen cihazına kaydedilir; giriş yaptığında konu kataloğuyla eşleşen kayıtlar hesabınla güvenli biçimde eşitlenir.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    if (topics.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Henüz konu eklenmedi. Sınav programından konu seçebilir veya kendin ekleyebilirsin.'))),
    ...topics.map((t) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.subject, style: const TextStyle(color: blue, fontSize: 12, fontWeight: FontWeight.bold)),
          Text(t.topic, style: const TextStyle(color: navy, fontWeight: FontWeight.w800, fontSize: 16)),
        ])),
        Text('%${t.percent}', style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 18)),
        IconButton(tooltip: 'Soru istatistikleri', onPressed: () => _editTopicStats(t), icon: const Icon(Icons.analytics_outlined, color: blue)),
        IconButton(tooltip: 'Konuyu sil', onPressed: () { setState(() => topics.remove(t)); _save(); }, icon: const Icon(Icons.delete_outline, color: Colors.blueGrey)),
      ]),
      const SizedBox(height: 8),
      LinearProgressIndicator(value: t.percent / 100, minHeight: 7, borderRadius: BorderRadius.circular(8)),
      Slider(value: t.percent.toDouble(), min: 0, max: 100, divisions: 20, label: '%${t.percent}', onChanged: (v) => setState(() => t.percent = v.round()), onChangeEnd: (_) => _saveTopicProgress(t)),
      Text('Çözülen: ${t.questionsSolved}  •  D: ${t.correctCount}  Y: ${t.wrongCount}  B: ${t.emptyCount}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
      CheckboxListTile(contentPadding: EdgeInsets.zero, dense: true, value: t.completed, title: const Text('Bu konuyu tamamladım'), onChanged: (v) {
        setState(() { t.completed = v ?? false; if (t.completed) t.percent = 100; });
        _saveTopicProgress(t);
      }),
    ])))),
    const SizedBox(height: 8),
    OutlinedButton.icon(onPressed: _addTopic, icon: const Icon(Icons.add), label: const Text('Konu ekle')),
    const SizedBox(height: 8),
    FilledButton.icon(onPressed: _syncTopicsToCloud, icon: const Icon(Icons.cloud_upload_outlined), label: const Text('Konu ilerlemelerini buluta eşitle')),
  ]);

  Widget _analysis() {
    final subjectTotals = <String, List<int>>{};
    for (final exam in exams) {
      for (final result in exam.subjectResults) {
        final totals = subjectTotals.putIfAbsent(result.subject, () => [0, 0, 0]);
        totals[0] += result.correct;
        totals[1] += result.wrong;
        totals[2] += result.empty;
      }
    }
    final subjectPerformance = subjectTotals.entries.toList()
      ..sort((a, b) {
        final aTotal = a.value[0] + a.value[1];
        final bTotal = b.value[0] + b.value[1];
        final aRate = aTotal == 0 ? 0.0 : a.value[0] / aTotal;
        final bRate = bTotal == 0 ? 0.0 : b.value[0] / bTotal;
        return aRate.compareTo(bRate);
      });
    final subjectHistory = <String, List<double>>{};
    for (final exam in exams) {
      for (final result in exam.subjectResults) {
        final history = subjectHistory.putIfAbsent(result.subject, () => <double>[]);
        history.add(result.net);
      }
    }
    final subjectTrends = subjectHistory.entries
      .where((entry) => entry.value.length >= 2)
      .map((entry) => SubjectTrend(entry.key, entry.value.first, entry.value[1], entry.value.length))
      .toList()
      ..sort((a, b) => a.change.compareTo(b.change));
    final topicTotals = <String, List<int>>{};
    for (final exam in exams) {
      for (final subject in exam.subjectResults) {
        for (final topic in subject.topicResults) {
          final key = '${subject.subject}|${topic.topic}';
          final totals = topicTotals.putIfAbsent(key, () => [0, 0, 0]);
          totals[0] += topic.correct;
          totals[1] += topic.wrong;
          totals[2] += topic.empty;
        }
      }
    }
    final topicPerformance = topicTotals.entries.toList()
      ..sort((a, b) {
        final aAnswered = a.value[0] + a.value[1];
        final bAnswered = b.value[0] + b.value[1];
        final aRate = aAnswered == 0 ? 0.0 : a.value[0] / aAnswered;
        final bRate = bAnswered == 0 ? 0.0 : b.value[0] / bAnswered;
        return aRate.compareTo(bRate);
      });
    return ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Deneme analizi'),
    const Text('Doğru, yanlış ve boş sayılarını gir. Net hesabı 4 yanlış = 1 doğru götürür kuralıyla yapılır.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 12),
    if (subjectPerformance.isNotEmpty) ...[
      _sectionTitle('Denemeler genelinde ders performansı'),
      const Text('Ders bazlı kayıt bulunan denemelerin toplam sonuçlarıdır. En düşük doğru oranına sahip dersler önce listelenir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: subjectPerformance.map((entry) {
            final correct = entry.value[0];
            final wrong = entry.value[1];
            final empty = entry.value[2];
            final answered = correct + wrong;
            final rate = answered == 0 ? 0.0 : correct / answered;
            final net = correct - wrong / 4;
            return ListTile(
              title: Text(entry.key, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text('D $correct · Y $wrong · B $empty · Net ${net.toStringAsFixed(2)}'),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('%${(rate * 100).toStringAsFixed(0)}', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 18)),
                  const Text('Doğru oranı', style: TextStyle(color: Colors.blueGrey, fontSize: 10)),
                ],
              ),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 12),
    ],
    if (subjectTrends.isNotEmpty) ...[
      _sectionTitle('Ders bazlı gelişim takibi'),
      const Text('Son iki denemede ders netlerinin karşılaştırması. Pozitif fark gelişimi, negatif fark gerilemeyi gösterir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: subjectTrends.map((trend) {
            final improved = trend.change > 0.005;
            final declined = trend.change < -0.005;
            final color = improved ? Colors.green.shade700 : declined ? Colors.red.shade700 : Colors.blueGrey;
            final icon = improved ? Icons.trending_up : declined ? Icons.trending_down : Icons.trending_flat;
            final sign = trend.change > 0 ? '+' : '';
            return ListTile(
              leading: Icon(icon, color: color),
              title: Text(trend.subject, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text('Son: ${trend.latest.toStringAsFixed(2)} · Önceki: ${trend.previous.toStringAsFixed(2)} · ${trend.examCount} deneme'),
              trailing: Text('$sign${trend.change.toStringAsFixed(2)}', style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 16)),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 12),
    ],
    if (topicPerformance.isNotEmpty) ...[
      _sectionTitle('Konu bazlı gelişim ve eksik analizi'),
      const Text('Deneme sonuçlarına girilen konu verileri birleştirilir. En düşük doğru oranına sahip konular önce gösterilir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: topicPerformance.take(12).map((entry) {
            final parts = entry.key.split('|');
            final correct = entry.value[0];
            final wrong = entry.value[1];
            final empty = entry.value[2];
            final answered = correct + wrong;
            final rate = answered == 0 ? 0.0 : correct / answered;
            final net = correct - wrong / 4;
            return ListTile(
              title: Text(parts.length > 1 ? parts[1] : entry.key, style: const TextStyle(fontWeight: FontWeight.w800, color: navy)),
              subtitle: Text('${parts.first} · D $correct · Y $wrong · B $empty · Net ${net.toStringAsFixed(2)}'),
              trailing: Text('%${(rate * 100).toStringAsFixed(0)}', style: TextStyle(color: rate < 0.5 ? Colors.red.shade700 : blue, fontWeight: FontWeight.w900, fontSize: 17)),
            );
          }).toList(),
        ),
      ),
      const SizedBox(height: 12),
    ],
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
      final c = int.tryParse(correctController.text);
      final w = int.tryParse(wrongController.text);
      final e = int.tryParse(emptyController.text);
      final name = examController.text.trim();
      if (name.isEmpty || c == null || w == null || e == null || c < 0 || w < 0 || e < 0 || c + w + e == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme adını ve doğru, yanlış, boş sayılarını geçerli ve sıfırdan küçük olmayacak şekilde gir.')));
        return;
      }
      setState(() { exams.insert(0, ExamRecord(name, DateTime.now().toLocal().toString().substring(0, 10), c, w, e)); });
      correctController.clear(); wrongController.clear(); emptyController.clear(); _save();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme sonucu kaydedildi.')));
    }, icon: const Icon(Icons.save_outlined), label: const Text('Denemeyi kaydet')),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () async {
        if (exams.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce bir deneme kaydet.')));
          return;
        }
        final results = await _editSubjectResults();
        if (results == null || results.isEmpty || !mounted) return;
        setState(() => exams.first.subjectResults = results);
        await _save();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ders bazlı sonuçlar son denemeye eklendi.')));
      },
      icon: const Icon(Icons.subject),
      label: const Text('Son denemeye ders bazlı sonuç ekle'),
    ),
    const SizedBox(height: 8),
    OutlinedButton.icon(
      onPressed: () async {
        if (exams.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Önce bir deneme kaydet.')));
          return;
        }
        final result = await _editTopicExamResults();
        if (result == null || result.isEmpty || !mounted) return;
        setState(() {
          for (final entry in result.entries) {
            final existingIndex = exams.first.subjectResults.indexWhere((item) => item.subject.toLowerCase() == entry.key.toLowerCase());
            if (existingIndex >= 0) {
              exams.first.subjectResults[existingIndex].topicResults = entry.value;
            } else {
              final correct = entry.value.fold<int>(0, (sum, item) => sum + item.correct);
              final wrong = entry.value.fold<int>(0, (sum, item) => sum + item.wrong);
              final empty = entry.value.fold<int>(0, (sum, item) => sum + item.empty);
              exams.first.subjectResults.add(SubjectExamResult(entry.key, correct, wrong, empty, topicResults: entry.value));
            }
          }
        });
        await _save();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Konu bazlı sonuçlar son denemeye eklendi.')));
      },
      icon: const Icon(Icons.account_tree_outlined),
      label: const Text('Son denemeye konu bazlı sonuç ekle'),
    ),
    const SizedBox(height: 16),
    _sectionTitle('Deneme geçmişim'),
    if (exams.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('Henüz deneme kaydı yok.'))),
    if (exams.isNotEmpty) ...[
      _sectionTitle('Net gelişim grafiği'),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: SizedBox(
            height: 150,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: exams.take(7).toList().reversed.map((e) {
                final maxNet = exams.take(7).fold<double>(1, (m, x) => x.net > m ? x.net : m);
                final barHeight = (e.net / maxNet * 100).clamp(4, 100).toDouble();
                return Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(e.net.toStringAsFixed(0), style: const TextStyle(fontSize: 10, color: navy)),
                        const SizedBox(height: 4),
                        Container(height: barHeight, decoration: BoxDecoration(color: blue, borderRadius: BorderRadius.circular(6))),
                        const SizedBox(height: 5),
                        Text(e.date.substring(5), style: const TextStyle(fontSize: 9, color: Colors.blueGrey)),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ),
    ],
    ...exams.map((e) => Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
      ListTile(
        title: Text(e.name, style: const TextStyle(fontWeight: FontWeight.bold)),
        subtitle: Text('${e.date} · D ${e.correct} / Y ${e.wrong} / B ${e.empty}${e.subjectResults.isEmpty ? '' : ' · ${e.subjectResults.length} ders analizi'}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(e.net.toStringAsFixed(2), style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 18)),
          IconButton(tooltip: 'Denemeyi sil', icon: const Icon(Icons.delete_outline, color: Colors.blueGrey), onPressed: () {
            setState(() => exams.remove(e));
            _save();
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Deneme kaydı silindi.')));
          }),
        ]),
      ),
      if (e.subjectResults.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          child: Column(
            children: e.subjectResults.map((r) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(child: Text(r.subject, style: const TextStyle(fontWeight: FontWeight.w700, color: navy))),
                    Text('D ${r.correct} · Y ${r.wrong} · B ${r.empty}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
                    const SizedBox(width: 10),
                    Text(r.net.toStringAsFixed(2), style: const TextStyle(color: blue, fontWeight: FontWeight.w900)),
                  ]),
                  if (r.topicResults.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, top: 5),
                      child: Column(
                        children: r.topicResults.map((topic) => Row(children: [
                          Expanded(child: Text('• ${topic.topic}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12))),
                          Text('D ${topic.correct} · Y ${topic.wrong} · B ${topic.empty} · ${topic.net.toStringAsFixed(2)} net', style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
                        ])).toList(),
                      ),
                    ),
                ],
              ),
            )).toList(),
          ),
        ),
    ])))),
  ]);
  }

  Future<Map<String, List<TopicExamBreakdown>>?> _editTopicExamResults() async {
    final rows = <Map<String, TextEditingController>>[];
    void addRow([String subject = '', String topic = '']) => rows.add({
      'subject': TextEditingController(text: subject),
      'topic': TextEditingController(text: topic),
      'correct': TextEditingController(text: '0'),
      'wrong': TextEditingController(text: '0'),
      'empty': TextEditingController(text: '0'),
    });
    addRow('Türkçe', 'Paragraf');
    addRow('Matematik', 'Problemler');
    final result = await showDialog<Map<String, List<TopicExamBreakdown>>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('Konu bazlı deneme analizi'),
        content: SizedBox(width: 540, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Her satırda ders, konu ve doğru/yanlış/boş sayılarını gir. Aynı derse birden fazla konu ekleyebilirsin.', style: TextStyle(color: Colors.blueGrey)),
          const SizedBox(height: 10),
          ...rows.map((row) => Card(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [
            TextField(controller: row['subject'], decoration: const InputDecoration(labelText: 'Ders')),
            TextField(controller: row['topic'], decoration: const InputDecoration(labelText: 'Konu')),
            Row(children: [for (final key in ['correct', 'wrong', 'empty']) ...[
              if (key != 'correct') const SizedBox(width: 6),
              Expanded(child: TextField(controller: row[key], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: key == 'correct' ? 'Doğru' : key == 'wrong' ? 'Yanlış' : 'Boş'))),
            ]]),
          ])))),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => setDialog(() => addRow()), icon: const Icon(Icons.add), label: const Text('Konu satırı ekle'))),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () {
            final parsed = <String, List<TopicExamBreakdown>>{};
            for (final row in rows) {
              final subject = row['subject']!.text.trim();
              final topic = row['topic']!.text.trim();
              final c = int.tryParse(row['correct']!.text), w = int.tryParse(row['wrong']!.text), e = int.tryParse(row['empty']!.text);
              if (subject.isEmpty || topic.isEmpty || c == null || w == null || e == null || c < 0 || w < 0 || e < 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ders, konu ve soru sayılarını kontrol et.')));
                return;
              }
              if (c + w + e > 0) parsed.putIfAbsent(subject, () => []).add(TopicExamBreakdown(topic, c, w, e));
            }
            Navigator.pop(dialogContext, parsed);
          }, child: const Text('Konu sonuçlarını kaydet')),
        ],
      )),
    );
    for (final row in rows) { for (final controller in row.values) { controller.dispose(); } }
    return result;
  }

  Future<List<SubjectExamResult>?> _editSubjectResults() async {
    final rows = <Map<String, TextEditingController>>[];
    void addRow([String subject = '']) => rows.add({
      'subject': TextEditingController(text: subject),
      'correct': TextEditingController(text: '0'),
      'wrong': TextEditingController(text: '0'),
      'empty': TextEditingController(text: '0'),
    });
    addRow('Türkçe'); addRow('Matematik'); addRow('Tarih'); addRow('Coğrafya'); addRow('Vatandaşlık');
    final result = await showDialog<List<SubjectExamResult>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
        title: const Text('Ders bazlı deneme analizi'),
        content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Her ders için doğru, yanlış ve boş sayılarını gir. İstersen ders satırı ekleyebilirsin.', style: TextStyle(color: Colors.blueGrey)),
          const SizedBox(height: 10),
          ...rows.map((row) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Column(children: [
            TextField(controller: row['subject'], decoration: const InputDecoration(labelText: 'Ders adı')),
            Row(children: [for (final key in ['correct', 'wrong', 'empty']) ...[
              if (key != 'correct') const SizedBox(width: 6),
              Expanded(child: TextField(controller: row[key], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: key == 'correct' ? 'Doğru' : key == 'wrong' ? 'Yanlış' : 'Boş'))),
            ]]),
          ]))),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => setDialog(() => addRow()), icon: const Icon(Icons.add), label: const Text('Ders ekle'))),
        ]))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Vazgeç')),
          FilledButton(onPressed: () {
            final parsed = <SubjectExamResult>[];
            for (final row in rows) {
              final subject = row['subject']!.text.trim();
              final c = int.tryParse(row['correct']!.text), w = int.tryParse(row['wrong']!.text), e = int.tryParse(row['empty']!.text);
              if (subject.isEmpty || c == null || w == null || e == null || c < 0 || w < 0 || e < 0) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ders adlarını ve sayıları kontrol et.')));
                return;
              }
              if (c + w + e > 0) parsed.add(SubjectExamResult(subject, c, w, e));
            }
            Navigator.pop(dialogContext, parsed);
          }, child: const Text('Ders sonuçlarını kaydet')),
        ],
      )),
    );
    for (final row in rows) { for (final controller in row.values) { controller.dispose(); } }
    return result;
  }

  void _toggleFocus() {
    if (focusRunning) {
      focusTicker?.cancel();
      setState(() => focusRunning = false);
      return;
    }
    setState(() => focusRunning = true);
    focusTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) { timer.cancel(); return; }
      if (focusSeconds <= 1) {
        timer.cancel();
        setState(() { focusSeconds = 0; focusRunning = false; focusSessions.insert(0, FocusSession(DateTime.now().toIso8601String(), 25)); });
        _save();
      } else {
        setState(() => focusSeconds--);
      }
    });
  }

  Future<void> _addWeekEntry() async {
    final subject = TextEditingController();
    final task = TextEditingController();
    final mins = TextEditingController(text: '40');
    final days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    var day = selectedDay;
    final ok = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
      title: const Text('Programa görev ekle'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(value: day, decoration: const InputDecoration(labelText: 'Gün'), items: days.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(), onChanged: (v) { if (v != null) setDialog(() => day = v); }),
        TextField(controller: subject, decoration: const InputDecoration(labelText: 'Ders')),
        TextField(controller: task, decoration: const InputDecoration(labelText: 'Konu / görev')),
        TextField(controller: mins, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Dakika')),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ekle'))],
    )));
    if (ok == true && subject.text.trim().isNotEmpty && task.text.trim().isNotEmpty && mounted) {
      setState(() { selectedDay = day; weekPlan.add(WeekPlanEntry(day, subject.text.trim(), task.text.trim(), (int.tryParse(mins.text) ?? 40).clamp(5, 600).toInt())); });
      _save();
    }
    subject.dispose(); task.dispose(); mins.dispose();
  }

  Future<void> _generateSmartPlan() async {
    final daily = TextEditingController(text: '180');
    final count = TextEditingController(text: '6');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Akıllı haftalık plan'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('KOCIO; konu ilerlemesi, deneme trendleri ve en zayıf dersinizi hesaba katarak haftalık plan oluştursun.'),
          const SizedBox(height: 12),
          TextField(controller: daily, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Günlük çalışma süresi (dakika)')),
          TextField(controller: count, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Haftada çalışılacak gün (1–7)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Plan oluştur')),
        ],
      ),
    );
    if (ok != true || !mounted) { daily.dispose(); count.dispose(); return; }
    final dailyMinutes = (int.tryParse(daily.text) ?? 180).clamp(30, 600).toInt();
    final studyDays = (int.tryParse(count.text) ?? 6).clamp(1, 7).toInt();
    daily.dispose(); count.dispose();
    const days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final selectedStudyDays = days.take(studyDays).toList();
    final priorityTopics = topics.where((topic) => !topic.completed && topic.percent < 100).toList()
      ..sort((a, b) {
        int score(TopicProgress topic) {
          var value = (100 - topic.percent) * 2;
          final subject = topic.subject.trim().toLowerCase();
          if (mostDecliningSubject?.subject.trim().toLowerCase() == subject) value += 50;
          if (weakestExamSubject?.subject.trim().toLowerCase() == subject) value += 35;
          final lastStudied = DateTime.tryParse(topic.lastStudiedAt ?? '');
          if (lastStudied != null && DateTime.now().difference(lastStudied).inDays >= 7) value += 15;
          return value;
        }
        final byPriority = score(b).compareTo(score(a));
        return byPriority != 0 ? byPriority : a.percent.compareTo(b.percent);
      });

    final sessions = <Map<String, String>>[];
    for (var i = 0; i < priorityTopics.length && i < 8; i++) {
      final topic = priorityTopics[i];
      sessions.add({
        'subject': topic.subject,
        'task': '${topic.topic} konu tekrarı',
      });
      sessions.add({
        'subject': topic.subject,
        'task': '${topic.topic} hedefli soru çözümü',
      });
    }
    if (sessions.isEmpty) {
      if (weakestExamSubject != null) {
        sessions
          ..add({'subject': weakestExamSubject!.subject, 'task': '${weakestExamSubject!.subject} dersinde yanlış analizi'})
          ..add({'subject': weakestExamSubject!.subject, 'task': '${weakestExamSubject!.subject} hedefli soru çözümü'});
      } else {
        sessions
          ..add({'subject': examGoal, 'task': 'Genel tekrar ve konu özeti'})
          ..add({'subject': examGoal, 'task': 'Hedefli deneme ve sonuç analizi'});
      }
    }

    final pendingCount = weekPlan.where((entry) => !entry.done).length;
    if (pendingCount > 0) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Mevcut haftalık plan'),
          content: Text('$pendingCount tamamlanmamış görev mevcut. Yeni plan oluşturulduğunda bunlar kaldırılacak; tamamlanan görevler korunacak.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('İptal')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Planı yenile')),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }

    final studyCapacity = dailyMinutes * studyDays;
    final generated = <WeekPlanEntry>[];
    final dayMinutes = List<int>.filled(studyDays, 0);
    for (var i = 0; i < sessions.length; i++) {
      var placed = false;
      for (var offset = 0; offset < studyDays && !placed; offset++) {
        final dayIndex = (i + offset) % studyDays;
        if (dayMinutes[dayIndex] + 30 <= dailyMinutes) {
          generated.add(WeekPlanEntry(
            selectedStudyDays[dayIndex],
            sessions[i]['subject']!,
            sessions[i]['task']!,
            30,
          ));
          dayMinutes[dayIndex] += 30;
          placed = true;
        }
      }
      if (!placed) break;
    }
    final plannedMinutes = generated.fold<int>(0, (sum, entry) => sum + entry.minutes);
    if (plannedMinutes > studyCapacity) {
      generated.removeRange(generated.length - ((plannedMinutes - studyCapacity) / 30).ceil(), generated.length);
    }
    setState(() {
      weekPlan = [
        ...weekPlan.where((entry) => entry.done),
        ...generated,
      ];
      selectedDay = selectedStudyDays.first;
    });
    await _save();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${generated.length} akıllı görev oluşturuldu; toplam çalışma hedefi ${generated.fold<int>(0, (sum, entry) => sum + entry.minutes)} dakika.')),
    );
  }


  Future<void> _rebalanceWeekPlan() async {
    const days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final pending = weekPlan.where((e) => !e.done).toList();
    if (pending.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Yeniden dağıtılacak tamamlanmamış görev yok.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Programı yeniden dengele'),
        content: Text('${pending.length} tamamlanmamış görev, seçili gün olan $selectedDay başlangıç alınarak haftaya dağıtılacak. Tamamlanan görevlerin korunacak.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Yeniden dağıt')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final start = days.indexOf(selectedDay).clamp(0, 6);
    setState(() {
      for (var i = 0; i < pending.length; i++) {
        pending[i].day = days[(start + i) % days.length];
      }
      selectedDay = days[start];
    });
    await _save();
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${pending.length} görev haftalık programa yeniden dağıtıldı.')));
  }

  Widget _weeklyPlanner() {
    const days = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
    final dayItems = weekPlan.where((e) => e.day == selectedDay).toList();
    final total = weekPlan.fold<int>(0, (sum, e) => sum + e.minutes);
    final done = weekPlan.where((e) => e.done).fold<int>(0, (sum, e) => sum + e.minutes);
    return ListView(padding: const EdgeInsets.all(16), children: [
      _sectionTitle('Haftalık çalışma programı'),
      const Text('Haftanın günlerine ders ve konu ekle; tamamladıklarını işaretle.', style: TextStyle(color: Colors.blueGrey)),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Haftalık plan: $done / $total dakika tamamlandı', style: const TextStyle(color: navy, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: total == 0 ? 0 : done / total, minHeight: 8),
      ]))),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: days.map((d) => ChoiceChip(
          visualDensity: VisualDensity.compact,
          label: Text(d),
          selected: selectedDay == d,
          onSelected: (_) => setState(() => selectedDay = d),
        )).toList(),
      ),
      const SizedBox(height: 12),
      if (dayItems.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Bu gün için plan yok. Yeni görev ekleyebilirsin.'))),
      ...dayItems.map((e) => Card(child: CheckboxListTile(value: e.done, onChanged: (v) { setState(() => e.done = v ?? false); _save(); }, title: Text(e.task, style: const TextStyle(fontWeight: FontWeight.w700)), subtitle: Text('${e.subject} · ${e.minutes} dakika'), secondary: IconButton(icon: const Icon(Icons.delete_outline), onPressed: () { setState(() => weekPlan.remove(e)); _save(); })))),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _rebalanceWeekPlan,
        icon: const Icon(Icons.shuffle),
        label: const Text('Tamamlanmayan görevleri yeniden dağıt'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _generateSmartPlan,
        icon: const Icon(Icons.auto_awesome),
        label: const Text('Eksik konularımdan akıllı plan oluştur'),
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: _syncWeekPlanToCloud,
        icon: const Icon(Icons.cloud_sync_outlined),
        label: const Text('Haftalık programı bulutla eşitle'),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(onPressed: _addWeekEntry, icon: const Icon(Icons.add), label: const Text('Güne görev ekle')),
    ]);
  }

  Future<void> _editWeeklyGoal() async {
    final controller = TextEditingController(text: weeklyGoalHours.toString());
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Haftalık çalışma hedefi'),
      content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Saat / hafta')),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Kaydet'))],
    ));
    if (ok == true && mounted) { setState(() => weeklyGoalHours = (int.tryParse(controller.text) ?? weeklyGoalHours).clamp(1, 100).toInt()); _save(); }
    controller.dispose();
  }

  Future<void> _editDailyReminder() async {
    var hour = dailyReminderHour;
    var minute = dailyReminderMinute;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Günlük çalışma hatırlatıcı'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Her gün seçtiğin saatte KOCIO çalışma hatırlatıcısı gönderilir.', style: TextStyle(color: Colors.blueGrey)),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await showTimePicker(
                  context: dialogContext,
                  initialTime: TimeOfDay(hour: hour, minute: minute),
                );
                if (picked != null) setDialogState(() {
                  hour = picked.hour;
                  minute = picked.minute;
                });
              },
              icon: const Icon(Icons.schedule),
              label: Text('${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kaydet')),
          ],
        ),
      ),
    );
    if (ok == true && mounted) {
      setState(() {
        dailyReminderHour = hour;
        dailyReminderMinute = minute;
        dailyReminderEnabled = true;
      });
      await _scheduleDailyReminder(hour, minute);
      await _save();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Günlük hatırlatıcı ${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')} saatine ayarlandı.')),
        );
      }
    }
  }

  Future<void> _toggleDailyReminder(bool enabled) async {
    setState(() => dailyReminderEnabled = enabled);
    if (enabled) {
      await _scheduleDailyReminder(dailyReminderHour, dailyReminderMinute);
    } else {
      await _notificationPlugin.cancel(1001);
    }
    await _save();
  }

  Widget _focus() => ListView(padding: const EdgeInsets.all(20), children: [
    _sectionTitle('Odaklanma zamanı'),
    Align(alignment: Alignment.centerRight, child: TextButton.icon(
      onPressed: _syncFocusSessionsToCloud,
      icon: const Icon(Icons.cloud_sync_outlined),
      label: const Text('Odak geçmişini eşitle'),
    )),
    const Text('Pomodoro yöntemiyle dikkatini tek bir işe ver. 25 dakika çalış, ardından mola ver.', style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 28),
    Card(child: Padding(padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20), child: Column(children: [
      const Icon(Icons.self_improvement, color: blue, size: 42),
      const SizedBox(height: 16),
      Text('${(focusSeconds ~/ 60).toString().padLeft(2, '0')}:${(focusSeconds % 60).toString().padLeft(2, '0')}', style: const TextStyle(color: navy, fontSize: 54, fontWeight: FontWeight.w900, fontFeatures: [FontFeature.tabularFigures()])),
      const SizedBox(height: 8),
      Text(focusSeconds == 0 ? 'Oturum tamamlandı' : (focusRunning ? 'Odak oturumu sürüyor' : 'Hazır olduğunda başla'), style: const TextStyle(color: Colors.blueGrey)),
      const SizedBox(height: 24),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        FilledButton.icon(onPressed: focusSeconds == 0 ? null : _toggleFocus, icon: Icon(focusRunning ? Icons.pause : Icons.play_arrow), label: Text(focusRunning ? 'Duraklat' : 'Başlat')),
        const SizedBox(width: 10),
        OutlinedButton.icon(onPressed: () { focusTicker?.cancel(); setState(() { focusRunning = false; focusSeconds = 25 * 60; }); }, icon: const Icon(Icons.refresh), label: const Text('Sıfırla')),
      ]),
    ]))),
    const SizedBox(height: 14),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Haftalık odak hedefi', style: TextStyle(fontWeight: FontWeight.w800, color: navy)), TextButton(onPressed: _editWeeklyGoal, child: const Text('Düzenle'))]), Text('${(weeklyFocusMinutes / 60).toStringAsFixed(1)} / $weeklyGoalHours saat', style: const TextStyle(color: blue, fontWeight: FontWeight.w900, fontSize: 20)), const SizedBox(height: 8), LinearProgressIndicator(value: (weeklyFocusMinutes / (weeklyGoalHours * 60)).clamp(0, 1).toDouble(), minHeight: 8), const SizedBox(height: 6), Text('Son 7 günde tamamlanan odak oturumları: ${focusSessions.where((e) { final d = DateTime.tryParse(e.date); return d != null && DateTime.now().difference(d).inDays < 7 && !d.isAfter(DateTime.now()); }).length}', style: const TextStyle(color: Colors.blueGrey, fontSize: 12))]))),
    const SizedBox(height: 14),
    Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            value: dailyReminderEnabled,
            onChanged: _toggleDailyReminder,
            secondary: const Icon(Icons.notifications_active_outlined, color: blue),
            title: const Text('Günlük çalışma hatırlatıcısı', style: TextStyle(color: navy, fontWeight: FontWeight.w800)),
            subtitle: Text(dailyReminderEnabled
                ? 'Her gün ${dailyReminderHour.toString().padLeft(2, '0')}:${dailyReminderMinute.toString().padLeft(2, '0')}'
                : 'Hatırlatıcı kapalı'),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _editDailyReminder,
              icon: const Icon(Icons.schedule),
              label: const Text('Hatırlatma saatini ayarla'),
            ),
          ),
        ],
      ),
    ),
    _sectionTitle('Odak geçmişim'),
    if (focusSessions.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('Henüz tamamlanmış odak oturumu yok.'))),
    ...focusSessions.take(8).map((e) => Card(child: ListTile(leading: const Icon(Icons.check_circle, color: blue), title: Text('${e.minutes} dakika odak çalışması'), subtitle: Text(e.date.replaceFirst('T', ' ').substring(0, 16))))),
    const Card(child: ListTile(leading: Icon(Icons.tips_and_updates_outlined, color: blue), title: Text('Küçük ipucu'), subtitle: Text('Telefon bildirimlerini kapat ve bu oturum boyunca tek bir göreve odaklan.'))),
  ]);



  void _toggleCoachAssignment(CoachAssignment assignment, bool done) {
    setState(() {
      assignment.done = done;
      assignment.completedAt = done ? DateTime.now().toIso8601String() : null;
    });
    _save();
  }

  Future<void> _addCoachFeedback() async {
    final coach = TextEditingController();
    final feedback = TextEditingController();
    final action = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Koç geri bildirimi ekle'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: coach, decoration: const InputDecoration(labelText: 'Koç adı (isteğe bağlı)')),
          TextField(controller: feedback, minLines: 2, maxLines: 4, decoration: const InputDecoration(labelText: 'Görüşme notu')),
          TextField(controller: action, minLines: 2, maxLines: 3, decoration: const InputDecoration(labelText: 'Kararlaştırılan sonraki adım')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Kaydet')),
        ],
      ),
    );
    if (saved == true && mounted) {
      if (feedback.text.trim().isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görüşme notu boş bırakılamaz.')));
      } else {
        setState(() => coachFeedbacks.insert(0, CoachFeedback(
          coach.text.trim().isEmpty ? 'Koç' : coach.text.trim(),
          feedback.text.trim(), action.text.trim(), DateTime.now().toIso8601String(),
        )));
        _save();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Koç geri bildirimi kaydedildi.')));
      }
    }
    coach.dispose(); feedback.dispose(); action.dispose();
  }

  void _toggleCoachAction(CoachFeedback entry, bool value) {
    setState(() => entry.actionDone = value);
    _save();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(value ? 'Koçunla belirlediğin adım tamamlandı.' : 'Adım yeniden bekliyor olarak işaretlendi.'),
    ));
  }

  Future<void> _deleteCoachFeedback(int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Geri bildirim silinsin mi?'),
        content: const Text('Bu kayıt öğrenci cihazından kaldırılacak.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Sil')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() => coachFeedbacks.removeAt(index));
      _save();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Geri bildirim silindi.')));
    }
  }

  String _buildProgressReport() {
    final completedWeek = weekPlan.where((e) => e.done).length;
    final latestExams = exams.take(3).toList();
    final followUps = coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).toList();
    final completedFollowUps = followUps.where((e) => e.actionDone).length;
    final pendingFollowUps = followUps.length - completedFollowUps;
    final followUpLines = followUps.isEmpty
        ? 'Koç tarafından takip adımı belirlenmedi.'
        : followUps.take(10).map((e) => '- [${e.actionDone ? 'TAMAMLANDI' : 'BEKLİYOR'}] ${e.nextAction} · ${e.coach}').join('\\n');
    final topicLines = topics.take(8).map((t) => '- ${t.subject}: ${t.topic} (%${t.percent}${t.completed ? ', tamamlandı' : ''})').join('\\n');
    final examLines = latestExams.isEmpty
        ? 'Henüz deneme kaydı yok.'
        : latestExams.map((e) => '- ${e.name} (${e.date}): ${e.net.toStringAsFixed(2)} net').join('\\n');
    return [
      'KOCIO | ÖĞRENCİ GELİŞİM RAPORU',
      'Öğrenci: $student',
      'Öğrenci kayıt kodu: $studentId',
      'Kurum: ${institutionName.isEmpty ? 'Belirtilmedi' : institutionName}',
      'Sorumlu koç: ${coachName.isEmpty ? 'Atanmadı' : coachName}',
      'Hedef sınav: ${examGoal.isEmpty ? 'Henüz seçilmedi' : examGoal}',
      'Hedef: $targetNote',
      '',
      'GÜNLÜK ÇALIŞMA',
      'Tamamlanan görev: $completed / ${tasks.length}',
      'Tamamlanan görev süresi: $minutes dakika',
      '',
      'HAFTALIK PROGRAM',
      'Tamamlanan görev: $completedWeek / ${weekPlan.length}',
      'Tamamlanan süre: ${weekPlan.where((e) => e.done).fold<int>(0, (s, e) => s + e.minutes)} / ${weekPlan.fold<int>(0, (s, e) => s + e.minutes)} dakika',
      '',
      'KONU İLERLEMESİ',
      topicLines.isEmpty ? 'Konu kaydı yok.' : topicLines,
      '',
      'SON DENEMELER',
      examLines,
      '',
      'KOCIO KOÇ DEĞERLENDİRMESİ',
      coachingIntervention,
      '',
      'ÖĞRENCİNİN KOÇ GÖRÜŞME GÜNDEMİ',
      coachAgenda.isEmpty ? 'Öğrenci henüz görüşme gündemi oluşturmadı.' : coachAgenda.asMap().entries.map((e) => '${e.key + 1}. ${e.value}').join('\\n'),
      '',
      'KOÇ TARAFINDAN ATANAN GÖREVLER',
      coachAssignments.isEmpty ? 'Atanmış görev yok.' : coachAssignments.map((e) => '- [${e.done ? 'TAMAMLANDI' : 'BEKLİYOR'}] ${e.title} · ${e.subject} · ${e.minutes} dk · Son tarih: ${e.dueDate}').join('\\n'),
      '',
      'KOÇ GERİ BİLDİRİMLERİ',
      coachFeedbacks.isEmpty ? 'Henüz koç geri bildirimi girilmedi.' : coachFeedbacks.take(5).map((e) => '- ${e.date} · ${e.coach}: ${e.feedback} ${e.nextAction.isEmpty ? '' : '| Sonraki adım: ${e.nextAction}'}').join('\\n'),
      '',
      'KOÇ TARAFINDAN VERİLEN TAKİP ADIMLARI',
      'Tamamlanan: $completedFollowUps · Bekleyen: $pendingFollowUps',
      followUpLines,
      '',
      'SON KOÇ MÜDAHALELERİ',
      coachingHistory.isEmpty ? 'Henüz koç müdahalesi kaydedilmedi.' : coachingHistory.take(5).join('\\n'),
      '',
      'Not: Bu rapor uygulamadaki kayıtlar kullanılarak otomatik oluşturulmuştur. Koç ile paylaşmak için raporu kopyalayın; otomatik gönderim ve ortak sunucu eşitlemesi henüz etkin değildir.'
    ].join('\\n');
  }

  Future<void> _copyProgressReport() async {
    await Clipboard.setData(ClipboardData(text: _buildProgressReport()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Öğrenci gelişim raporu panoya kopyalandı.')),
      );
    }
  }

  Widget _notes() => ListView(padding: const EdgeInsets.all(16), children: [
    _sectionTitle('Öğrenci gelişim raporu'),
    const Text('Deneme, konu, çalışma ve koç değerlendirmesini tek raporda topla.' , style: TextStyle(color: Colors.blueGrey)),
    const SizedBox(height: 10),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(student, style: const TextStyle(fontWeight: FontWeight.w900, color: navy, fontSize: 17)),
      Text('Hedef: $examGoal · Günlük görev: $completed / ${tasks.length}', style: const TextStyle(color: Colors.blueGrey)),
      const Divider(height: 22),
      Text('Konu ortalaması: %${averageTopicProgress.round()}'),
      Text('Son denemelerin ortalama neti: ${averageRecentNet.toStringAsFixed(2)}'),
      Text('Haftalık odak: ${(weeklyFocusMinutes / 60).toStringAsFixed(1)} saat'),
      Text('Koç takip adımları: ${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty && e.actionDone).length} / ${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty).length} tamamlandı'),
      Text('Bekleyen koç adımı: ${coachFeedbacks.where((e) => e.nextAction.trim().isNotEmpty && !e.actionDone).length}'),
      const SizedBox(height: 8),
      Text(coachingIntervention, style: const TextStyle(color: navy)),
      const SizedBox(height: 12),
      SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _copyProgressReport, icon: const Icon(Icons.copy_all), label: const Text('Raporu kopyala'))),
    ]))),
    const SizedBox(height: 14),
    _sectionTitle('Koç müdahale geçmişi'),
    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        const Text('Son koç aksiyonları', style: TextStyle(color: navy, fontWeight: FontWeight.w900)),
        Text('${coachingHistory.length} kayıt', style: const TextStyle(color: Colors.blueGrey, fontSize: 12)),
      ]),
      const SizedBox(height: 8),
      if (coachingHistory.isEmpty)
        const Text('Henüz koç müdahalesi kaydedilmedi. Önerileri uyguladıkça geçmiş burada oluşacak.', style: TextStyle(color: Colors.blueGrey))
      else
        ...coachingHistory.take(5).map((entry) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.history, color: blue, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(entry.replaceFirst('T', ' ').substring(0, entry.length > 16 ? 16 : entry.length) + (entry.length > 16 ? entry.substring(16) : ''), style: const TextStyle(fontSize: 12, height: 1.35))),
          ]),
        )),
    ]))),
    const SizedBox(height: 14),
    _sectionTitle('Koçtan gelen görevler'),
    const Text('Koçunun sana atadığı görevleri burada takip edebilirsin. Görev atama yetkisi koç paneline aittir. Bu sürümde ortak hesap ve sunucu eşitlemesi henüz etkin değildir.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    const SizedBox(height: 8),
    if (coachAssignments.isEmpty)
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Henüz koç tarafından atanmış görev yok.', style: TextStyle(fontWeight: FontWeight.w700, color: navy)),
        SizedBox(height: 5),
        Text('Koç hesabı ve ortak bağlantı etkinleştirildiğinde atanan görevler burada görünecek.', style: TextStyle(color: Colors.blueGrey)),
      ])))
    else
      ...coachAssignments.map((assignment) => Card(child: CheckboxListTile(
        value: assignment.done,
        onChanged: (value) => _toggleCoachAssignment(assignment, value ?? false),
        title: Text(assignment.title, style: TextStyle(color: navy, fontWeight: FontWeight.w800, decoration: assignment.done ? TextDecoration.lineThrough : null)),
        subtitle: Text('${assignment.subject} · ${assignment.minutes} dk · Son tarih: ${assignment.dueDate} · ${assignment.assignedBy}'),
        controlAffinity: ListTileControlAffinity.leading,
      ))),
    const SizedBox(height: 14),
    _sectionTitle('Koç geri bildirimleri'),
    const Text('Koç görüşmesinden sonra alınan notları ve kararlaştırılan adımları kaydet.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    const SizedBox(height: 8),
    SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _openCloudChatForMe, icon: const Icon(Icons.chat_outlined), label: const Text('Koçumla sohbet'))),
    const SizedBox(height: 8),
    SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _addCoachFeedback, icon: const Icon(Icons.rate_review_outlined), label: const Text('Geri bildirim kaydet'))),
    if (coachFeedbacks.isEmpty)
      const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('Henüz koç geri bildirimi yok.', style: TextStyle(color: Colors.blueGrey))))
    else
      ...coachFeedbacks.take(5).map((entry) => Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.verified_user_outlined, color: blue, size: 18),
          const SizedBox(width: 7),
          Expanded(child: Text(entry.coach, style: const TextStyle(color: navy, fontWeight: FontWeight.w900))),
          Text(entry.date.length >= 10 ? entry.date.substring(0, 10) : entry.date, style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
          IconButton(tooltip: 'Geri bildirimi sil', visualDensity: VisualDensity.compact, onPressed: () => _deleteCoachFeedback(coachFeedbacks.indexOf(entry)), icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 19)),
        ]),
        const SizedBox(height: 8), Text(entry.feedback),
        if (entry.nextAction.isNotEmpty) ...[
          const Divider(height: 18),
          const Text('SONRAKİ ADIM', style: TextStyle(color: blue, fontSize: 10, fontWeight: FontWeight.w900)),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: entry.actionDone,
            onChanged: (value) => _toggleCoachAction(entry, value ?? false),
            title: Text(entry.nextAction, style: TextStyle(color: navy, decoration: entry.actionDone ? TextDecoration.lineThrough : null)),
            subtitle: Text(entry.actionDone ? 'Tamamlandı' : 'Takip bekliyor'),
          ),
        ],
      ])))),
    const SizedBox(height: 14),
    _sectionTitle('Koç görüşme gündemim'),
    const Text('Koçunla görüşürken ele almak istediğin konuları hazırla. Bu liste şu anda yalnızca bu cihazda saklanır; henüz koça otomatik gönderilmez.', style: TextStyle(color: Colors.blueGrey, fontSize: 12)),
    const SizedBox(height: 8),
    TextField(controller: coachAgendaController, minLines: 2, maxLines: 3, decoration: const InputDecoration(hintText: 'Örn. Matematik netlerimdeki düşüşü değerlendirmek istiyorum.', border: OutlineInputBorder())),
    const SizedBox(height: 8),
    Row(children: [
      Expanded(child: FilledButton.icon(
        onPressed: () {
          final value = coachAgendaController.text.trim();
          if (value.isEmpty) return;
          setState(() { coachAgenda.insert(0, value); coachAgendaController.clear(); });
          _save();
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görüşme gündemine eklendi.')));
        },
        icon: const Icon(Icons.add),
        label: const Text('Gündeme ekle'),
      )),
      const SizedBox(width: 8),
      IconButton.filledTonal(
        tooltip: 'Gündemi kopyala',
        onPressed: coachAgenda.isEmpty ? null : () {
          Clipboard.setData(ClipboardData(text: 'KOCIO · KOÇ GÖRÜŞME GÜNDEMİ\\n' + coachAgenda.map((e) => '• $e').join('\\n')));
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Görüşme gündemi kopyalandı.')));
        },
        icon: const Icon(Icons.copy),
      ),
    ]),
    if (coachAgenda.isNotEmpty) ...[
      const SizedBox(height: 8),
      ...coachAgenda.asMap().entries.map((entry) => Card(
        child: ListTile(
          leading: const Icon(Icons.chat_bubble_outline, color: blue),
          title: Text(entry.value),
          trailing: IconButton(
            tooltip: 'Gündemden çıkar',
            icon: const Icon(Icons.close),
            onPressed: () { setState(() => coachAgenda.removeAt(entry.key)); _save(); },
          ),
        ),
      )),
    ],
    const SizedBox(height: 14),
    _sectionTitle('Koç notlarım'),
    TextField(controller: noteController, minLines: 2, maxLines: 4, decoration: const InputDecoration(hintText: 'Yeni notunu yaz...', border: OutlineInputBorder())),
    const SizedBox(height: 8),
    Row(children: [
      Expanded(child: FilledButton.icon(onPressed: () {
        final value = noteController.text.trim();
        if (value.isEmpty) return;
        setState(() { notes.insert(0, StudentNote(value)); noteController.clear(); });
        _save();
      }, icon: const Icon(Icons.add), label: const Text('Not ekle'))),
      const SizedBox(width: 8),
      OutlinedButton.icon(onPressed: _syncStudentNotesToCloud, icon: const Icon(Icons.cloud_sync_outlined), label: const Text('Eşitle')),
    ]),
    const SizedBox(height: 12),
    ...notes.map((note) => Dismissible(
      key: ValueKey(note.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) async {
        setState(() => notes.removeWhere((item) => item.id == note.id));
        _save();
        final user = supabaseConfigured ? Supabase.instance.client.auth.currentUser : null;
        if (user != null) {
          try {
            await Supabase.instance.client.from('student_notes')
                .delete().eq('student_user_id', user.id).eq('client_key', note.id);
          } catch (_) { /* Local deletion remains available offline. */ }
        }
      },
      background: Container(alignment: Alignment.centerRight, padding: const EdgeInsets.only(right: 20), color: Colors.red.shade100, child: const Icon(Icons.delete_outline, color: Colors.red)),
      child: Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(note.content))),
    )),
  ]);
}