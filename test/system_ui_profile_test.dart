import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/device_info.dart';
import 'package:remote_control_app/core/platform_compatibility.dart';
import 'package:remote_control_app/ui/other_system_ui_placeholder.dart';

SystemDeviceProfile profile({
  String manufacturer = '',
  String brand = '',
  String device = '',
  String product = '',
  String display = '',
  String fingerprint = '',
}) {
  return SystemDeviceProfile(
    manufacturer: manufacturer,
    brand: brand,
    device: device,
    product: product,
    display: display,
    fingerprint: fingerprint,
  );
}

void main() {
  test('机型代号 Zircon 固定归入其他系统', () {
    final zircon = profile(
      manufacturer: 'Xiaomi',
      brand: 'Xiaomi',
      device: 'zircon',
      product: 'zircon',
      display: 'MIUI 14.0.1',
    );

    expect(detectUsesCurrentSystemUi(zircon), isFalse);
  });

  test('MIUI 与 HyperOS 系统字符串保留当前界面', () {
    final miui = profile(brand: 'Xiaomi', display: 'MIUI 14.0.1');
    final hyperOs = profile(brand: 'Xiaomi', display: 'HyperOS 2.0.1.0');

    expect(detectUsesCurrentSystemUi(miui), isTrue);
    expect(detectUsesCurrentSystemUi(hyperOs), isTrue);
  });

  test('未识别为 MIUI / HyperOS 的系统进入占位界面', () {
    final samsung = profile(brand: 'samsung', display: 'One UI 7.0');

    expect(detectUsesCurrentSystemUi(samsung), isFalse);
  });

  testWidgets('其他系统占位界面可以正常构建', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: OtherSystemUiPlaceholder(reason: '测试识别原因'),
      ),
    );

    expect(find.text('其他系统界面占位'), findsOneWidget);
    expect(find.text('测试识别原因'), findsOneWidget);
  });
}
