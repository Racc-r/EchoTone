import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/verification_code.dart';

void main() {
  group('normalizeVerificationCode', () {
    test('去除首尾和中间的空白字符', () {
      expect(normalizeVerificationCode(' 123 456 '), '123456');
      expect(normalizeVerificationCode('123\n456\t789'), '123456789');
    });

    test('将全角数字转换为半角数字', () {
      expect(normalizeVerificationCode('１２３４５６'), '123456');
      expect(normalizeVerificationCode(' １２３ ４５６ '), '123456');
    });

    test('不改变普通数字内容', () {
      expect(normalizeVerificationCode('012345'), '012345');
    });
  });
}
