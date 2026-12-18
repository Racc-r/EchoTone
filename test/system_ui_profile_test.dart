import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/device_info.dart';
import 'package:remote_control_app/core/platform_compatibility.dart';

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
  test('机型代号 Zircon 归入非小米玻璃界面', () {
    final zircon = profile(
      manufacturer: 'Xiaomi',
      brand: 'Redmi',
      device: 'zircon',
      product: 'zircon',
      display: 'HyperOS 4.0',
    );
    expect(detectUsesCurrentSystemUi(zircon), isFalse);
  });

  test('MIUI 与 HyperOS 保留小米界面', () {
    expect(
      detectUsesCurrentSystemUi(profile(brand: 'Xiaomi', display: 'MIUI 14')),
      isTrue,
    );
    expect(
      detectUsesCurrentSystemUi(
          profile(brand: 'Xiaomi', display: 'HyperOS 2.0')),
      isTrue,
    );
  });

  test('非 MIUI/HyperOS 系统进入玻璃界面', () {
    expect(
      detectUsesCurrentSystemUi(
          profile(brand: 'samsung', display: 'One UI 7.0')),
      isFalse,
    );
  });
}
