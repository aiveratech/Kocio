import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:kocio/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('KOCIO açılış ekranı temel gezinmeyi gösterir', (tester) async {
    await tester.pumpWidget(const KocioApp());
    await tester.pumpAndSettle();

    expect(find.text('KOCIO'), findsOneWidget);
    expect(find.text('Ana sayfa'), findsOneWidget);
    expect(find.text('Planım'), findsOneWidget);
    expect(find.text('Denemeler'), findsOneWidget);
    expect(find.text('Diğer'), findsOneWidget);
  });

  testWidgets('Akıllı haftalık plan akışı açılabiliyor', (tester) async {
    await tester.pumpWidget(const KocioApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Planım'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eksik konularımdan akıllı plan oluştur'));
    await tester.pumpAndSettle();

    expect(find.text('Akıllı haftalık plan'), findsOneWidget);
    expect(find.text('Plan oluştur'), findsOneWidget);
  });
}
