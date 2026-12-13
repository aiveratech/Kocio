import 'package:flutter_test/flutter_test.dart';
import 'package:kocio/main.dart';

void main() {
  group('Platform admin access', () {
    test('active owner receives platform access', () {
      expect(
        hasActivePlatformAdminAccess({'admin_role': 'owner', 'status': 'active'}),
        isTrue,
      );
    });

    test('active super admin receives platform access', () {
      expect(
        hasActivePlatformAdminAccess({'admin_role': 'super_admin', 'status': 'active'}),
        isTrue,
      );
    });

    test('active support admin receives platform access', () {
      expect(
        hasActivePlatformAdminAccess({'admin_role': 'support', 'status': 'active'}),
        isTrue,
      );
    });

    test('suspended platform admin is denied access', () {
      expect(
        hasActivePlatformAdminAccess({'admin_role': 'owner', 'status': 'suspended'}),
        isFalse,
      );
    });

    test('unknown role is denied platform access', () {
      expect(
        hasActivePlatformAdminAccess({'admin_role': 'student', 'status': 'active'}),
        isFalse,
      );
    });

    test('missing admin record is denied platform access', () {
      expect(hasActivePlatformAdminAccess(null), isFalse);
    });
  });
}
