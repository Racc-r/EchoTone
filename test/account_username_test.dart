import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/account_username.dart';

void main() {
  group('validateRegistrationUsername', () {
    test('接受合法用户名', () {
      expect(validateRegistrationUsername('Echo_User-01'), isNull);
    });

    test('拒绝长度不足和非法字符', () {
      expect(validateRegistrationUsername('ab'), '用户名需为 3–24 位');
      expect(
        validateRegistrationUsername('echo.user'),
        '用户名只能包含字母、数字、下划线和短横线',
      );
    });
  });

  group('buildTemporaryUsername', () {
    test('将邮箱中的非法字符替换为下划线', () {
      final username = buildTemporaryUsername(
        'a.b+c@example.com',
        random: Random(1),
      );

      expect(username.startsWith('u_a_b_c_'), isTrue);
      expect(username.length, lessThanOrEqualTo(24));
      expect(RegExp(r'^[a-z0-9_-]+$').hasMatch(username), isTrue);
    });

    test('手机号生成合法用户名', () {
      final username = buildTemporaryUsername(
        '13800138000',
        random: Random(2),
      );

      expect(username.startsWith('u_13800138000_'), isTrue);
      expect(username.length, lessThanOrEqualTo(24));
    });

    test('超长本地名被截断且仍符合后端字符规则', () {
      final username = buildTemporaryUsername(
        'very-long-email-local-part@example.com',
        random: Random(3),
      );

      expect(username.length, lessThanOrEqualTo(24));
      expect(RegExp(r'^[a-z0-9_-]+$').hasMatch(username), isTrue);
    });

    test('空本地名使用兜底前缀', () {
      final username = buildTemporaryUsername('@example.com', random: Random(4));

      expect(username.startsWith('u_user_'), isTrue);
      expect(RegExp(r'^[a-z0-9_-]+$').hasMatch(username), isTrue);
    });
  });
}
