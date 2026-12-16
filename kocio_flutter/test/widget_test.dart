import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:kocio/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  });

  testWidgets('KOCIO rol seçimsiz giriş ekranını gösterir', (tester) async {
    await tester.pumpWidget(const KocioApp());
    await tester.pumpAndSettle();

    expect(find.text('AI EĞİTİM KOÇU'), findsOneWidget);
    expect(find.text('E-POSTA'), findsOneWidget);
    expect(find.text('ŞİFRE'), findsOneWidget);
    expect(find.text('Giriş Yap'), findsOneWidget);
    expect(find.text('Şifremi unuttum'), findsOneWidget);
    expect(find.text('Google ile Giriş Yap'), findsOneWidget);
    expect(find.text('Koç'), findsNothing);
    expect(find.text('Admin'), findsNothing);
    expect(find.text('Öğrenci'), findsNothing);
    expect(find.text('Veli'), findsNothing);
  });

  testWidgets('KOCIO açılış ekranı temel gezinmeyi gösterir', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pumpAndSettle();

    expect(find.text('KOCIO'), findsOneWidget);
    expect(find.text('Ana sayfa'), findsOneWidget);
    expect(find.text('Planım'), findsOneWidget);
    expect(find.text('Denemeler'), findsOneWidget);
    expect(find.text('Diğer'), findsOneWidget);
  });

  testWidgets('Akıllı haftalık plan akışı açılabiliyor', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Diğer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Haftalık program'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Eksik konularımdan akıllı plan oluştur'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Eksik konularımdan akıllı plan oluştur'));
    await tester.pumpAndSettle();

    expect(find.text('Akıllı haftalık plan'), findsOneWidget);
    expect(find.text('Plan oluştur'), findsOneWidget);
  });

  testWidgets('Koç iletişim ekranı görünür', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Koç'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Koçumla sohbet'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Koçumla sohbet'), findsOneWidget);
  });

  testWidgets('Günlük hatırlatıcı ayarı görünür', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: StudentHome()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Diğer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Odak sayacı'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Günlük çalışma hatırlatıcısı'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Günlük çalışma hatırlatıcısı'), findsOneWidget);
  });
  testWidgets('Koç hesabı koç paneliyle açılır', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: StudentHome(initialRole: 'coach')),
    );
    await tester.pumpAndSettle();

    expect(find.text('KOCIO KOÇ PANELİ'), findsOneWidget);
    expect(find.text('Canlı koç bağlantısı'), findsOneWidget);
    expect(find.text('KURUM YÖNETİM PANELİ'), findsNothing);
    expect(find.text('SINIF VE ŞUBE YÖNETİMİ'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Kurum yöneticisi ayrı kurum yönetim ekranıyla açılır', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: StudentHome(initialRole: 'institution_admin')),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kurum yönetim merkezi'), findsOneWidget);
    expect(find.text('KURUM YÖNETİM PANELİ'), findsOneWidget);
    expect(find.text('ÖĞRENCİ YÖNETİMİ'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('KOÇ YÖNETİMİ'), 300);
    await tester.pumpAndSettle();
    expect(find.text('KOÇ YÖNETİMİ'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('SINIF VE ŞUBE YÖNETİMİ'), 300);
    await tester.pumpAndSettle();
    expect(find.text('SINIF VE ŞUBE YÖNETİMİ'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('VELİ VE EŞLEŞTİRME'), 300);
    await tester.pumpAndSettle();
    expect(find.text('VELİ VE EŞLEŞTİRME'), findsOneWidget);
    expect(find.text('Veli daveti oluştur'), findsOneWidget);
    expect(find.text('Veli-öğrenci eşleştir'), findsOneWidget);
    expect(find.text('KOCIO KOÇ PANELİ'), findsNothing);
    expect(find.text('Canlı koç bağlantısı'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
  });

  test('platform admin yetkisi yalnızca aktif izinli roller için geçerlidir', () {
    expect(
      hasActivePlatformAdminAccess({'status': 'active', 'admin_role': 'owner'}),
      isTrue,
    );
    expect(
      hasActivePlatformAdminAccess({'status': 'active', 'admin_role': 'super_admin'}),
      isTrue,
    );
    expect(
      hasActivePlatformAdminAccess({'status': 'active', 'admin_role': 'support'}),
      isTrue,
    );
    expect(
      hasActivePlatformAdminAccess({'status': 'suspended', 'admin_role': 'owner'}),
      isFalse,
    );
    expect(
      hasActivePlatformAdminAccess({'status': 'active', 'admin_role': 'student'}),
      isFalse,
    );
    expect(hasActivePlatformAdminAccess(null), isFalse);
  });

  testWidgets('Veli hesabı öğrenci çalışma alanından ayrıdır', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: StudentHome(initialRole: 'parent')),
    );
    await tester.pumpAndSettle();

    expect(find.text('VELİ GELİŞİM MERKEZİ'), findsOneWidget);
    expect(find.text('Öğrencilerim'), findsOneWidget);
    expect(find.text('Henüz bağlı öğrenci yok'), findsOneWidget);
    expect(find.text('Öğrenci bağlantısı ekle'), findsNWidgets(2));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Ana sayfa'), findsNothing);
    expect(find.text('Planım'), findsNothing);
    expect(find.text('Denemeler'), findsNothing);
  });

  test('institution and consented parent reports are combined without duplicates', () {
    final reports = mergeParentReportRows(
      [
        {'student_id': 'student-a', 'student_name': 'Ada'},
        {'student_id': 'student-b', 'student_name': 'Bora'},
      ],
      [
        {'student_id': 'student-b', 'student_name': 'Bora (consented)'},
        {'student_id': 'student-c', 'student_name': 'Cem'},
        {'student_id': '', 'student_name': 'Invalid'},
      ],
    );

    expect(reports, hasLength(3));
    expect(reports.map((row) => row['student_id']).toSet(),
        {'student-a', 'student-b', 'student-c'});
    expect(
      reports.singleWhere((row) => row['student_id'] == 'student-b')['student_name'],
      'Bora',
    );
  });

  test('coach roster is restricted to the selected institution workspace', () {
    expect(
      resolveCoachInstitutionScope(['institution-a', 'institution-b'], 'institution-b'),
      ['institution-b'],
    );
    expect(
      resolveCoachInstitutionScope(['institution-a', 'institution-b'], ''),
      isEmpty,
    );
    expect(
      resolveCoachInstitutionScope(['institution-a'], 'institution-other'),
      isEmpty,
    );
  });

  test('independent student fallback requires complete role resolution', () {
    bool allowed({
      bool membership = true,
      bool platform = true,
      bool guardian = true,
      bool coach = true,
      bool pendingInvite = false,
      bool profile = true,
    }) => canUseIndependentStudentFallback(
      membershipLookupSucceeded: membership,
      platformAdminLookupSucceeded: platform,
      guardianLookupSucceeded: guardian,
      coachConsentLookupSucceeded: coach,
      hasPendingInviteCode: pendingInvite,
      hasProfile: profile,
    );

    expect(allowed(), isTrue);
    expect(allowed(membership: false), isFalse);
    expect(allowed(platform: false), isFalse);
    expect(allowed(guardian: false), isFalse);
    expect(allowed(coach: false), isFalse);
    expect(allowed(pendingInvite: true), isFalse);
    expect(allowed(profile: false), isFalse);
  });

  test('terminal invitation errors are distinguished from transient failures', () {
    expect(isTerminalInviteRedemptionError('Invitation code is invalid, expired, or already used'), isTrue);
    expect(isTerminalInviteRedemptionError('You are already a member of this institution'), isTrue);
    expect(isTerminalInviteRedemptionError('Bu davet yalnızca davet edilen e-posta hesabıyla kullanılabilir.'), isTrue);
    expect(isTerminalInviteRedemptionError('Invalid invitation code'), isTrue);
    expect(isTerminalInviteRedemptionError('SocketException: connection reset'), isFalse);
    expect(isTerminalInviteRedemptionError('permission denied for table'), isFalse);
  });

}
