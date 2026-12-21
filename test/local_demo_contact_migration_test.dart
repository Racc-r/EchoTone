import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/account/account_controller.dart';

void main() {
  AccountUser buildUser({
    String username = 'xiaorceshi',
    String phone = '13800000000',
    String email = 'old@example.com',
  }) {
    return AccountUser(
      id: 'demo-xiaorceshi',
      username: username,
      nickname: '小测试用户',
      bio: '本地测试账号',
      phone: phone,
      email: email,
      tier: 'none',
      createdAt: 0,
    );
  }

  test('migrates persisted local demo contacts to current definitions', () {
    final result = AccountController.migrateLocalDemoContact(
      user: buildUser(),
      localSession: true,
      token: 'local-demo-xiaorceshi',
    );

    expect(result, isNotNull);
    expect(result!.phone, '12312312312');
    expect(result.email, 'echotone@ceshi.com');
  });

  test('recognizes token-prefixed local sessions without stored flag', () {
    final result = AccountController.migrateLocalDemoContact(
      user: buildUser(),
      localSession: false,
      token: 'local-demo-wangxiceshi',
    );

    expect(result, isNotNull);
    expect(result!.phone, '12312312312');
    expect(result.email, 'echotone@ceshi.com');
  });

  test('does not migrate server sessions or already-current contacts', () {
    final server = AccountController.migrateLocalDemoContact(
      user: buildUser(),
      localSession: false,
      token: 'server-token',
    );
    expect(server, isNull);

    final current = AccountController.migrateLocalDemoContact(
      user: buildUser(
        phone: '12312312312',
        email: 'echotone@ceshi.com',
      ),
      localSession: true,
      token: 'local-demo-xiaorceshi',
    );
    expect(current, isNull);
  });
}
