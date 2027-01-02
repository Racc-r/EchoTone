import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/network/lan_endpoint.dart';

void main() {
  test('连接候选地址去重并排除未指定地址', () {
    final endpoint = LanEndpoint(
      host: '192.168.1.20',
      port: 47821,
      hosts: const <String>[
        '192.168.1.20',
        '10.0.0.20',
        '0.0.0.0',
      ],
    );

    expect(
      endpoint.connectionHosts,
      <String>['192.168.1.20', '10.0.0.20'],
    );
  });

  test('备用网卡地址也能识别为本机端点', () {
    final local = LanEndpoint(
      host: '192.168.1.20',
      port: 47821,
      hosts: const <String>['10.0.0.20'],
    );
    final sameDeviceViaVpn = LanEndpoint(
      host: '10.0.0.20',
      port: 47821,
    );

    expect(local.isSelfEndpoint(sameDeviceViaVpn), isTrue);
  });

  test('广播解析保留全部候选地址', () {
    final endpoint = LanEndpoint.fromMap(<String, dynamic>{
      'host': '192.168.1.20',
      'hosts': <String>['10.0.0.20'],
      'port': 47821,
    });

    expect(endpoint.host, '192.168.1.20');
    expect(
      endpoint.hosts,
      <String>['192.168.1.20', '10.0.0.20'],
    );
    expect(endpoint.toMap()['hosts'], <String>['192.168.1.20', '10.0.0.20']);
  });

  test('Windows 发现报文显示为 Windows设备且允许空 androidId/imei', () {
    final endpoint = LanEndpoint.fromMap(<String, dynamic>{
      'host': '192.168.2.245',
      'hosts': <String>['198.18.0.1'],
      'port': 47821,
      'deviceName': 'PC-NAME',
      'pairingCode': '123456',
      'model': 'Windows PC',
      'nickname': '我的电脑',
      'deviceId': 'windows-device-1',
      'androidId': null,
      'imei': null,
      'isLocal': true,
    });

    expect(endpoint.isWindows, isTrue);
    expect(endpoint.hasPairingCode, isTrue);
    expect(endpoint.displayName, '我的电脑-Windows设备');
    expect(endpoint.androidId, isNull);
    expect(endpoint.imei, isNull);
    expect(endpoint.isLocal, isFalse);
  });

  test('无昵称的 Windows 设备显示为 Windows设备', () {
    final endpoint = LanEndpoint(
      host: '192.168.1.40',
      port: 47831,
      model: LanEndpoint.windowsModel,
    );

    expect(endpoint.displayName, 'Windows设备');
    expect(endpoint.isWindows, isTrue);
  });

  test('空配对码不算有效验证码', () {
    final endpoint = LanEndpoint.fromMap(<String, dynamic>{
      'host': '192.168.1.21',
      'port': 47821,
      'pairingCode': '  ',
      'model': 'Windows PC',
    });

    expect(endpoint.hasPairingCode, isFalse);
  });

  test('手动 IPv4[:port] 地址按默认端口解析，Windows 设备标签正确', () {
    final noPort = LanEndpoint.parseManualAddress(
      '192.168.1.20',
      defaultPort: 47821,
      model: LanEndpoint.windowsModel,
    );
    final withPort = LanEndpoint.parseManualAddress(
      ' 192.168.1.21:47831 ',
      defaultPort: 47821,
      model: LanEndpoint.windowsModel,
    );

    expect(noPort, isNotNull);
    expect(noPort!.host, '192.168.1.20');
    expect(noPort.port, 47821);
    expect(noPort.isManual, isFalse);
    expect(noPort.displayName, 'Windows设备');
    expect(noPort.isWindows, isTrue);
    expect(withPort, isNotNull);
    expect(withPort!.host, '192.168.1.21');
    expect(withPort.port, 47831);
  });

  test('手动地址可标记来源并在复制时保留，发现端点默认非手动', () {
    final manual = LanEndpoint.parseManualAddress(
      '192.168.1.30:47831',
      defaultPort: 47831,
      model: LanEndpoint.windowsModel,
      isManual: true,
    );

    expect(manual, isNotNull);
    expect(manual!.isManual, isTrue);
    expect(manual.copyWith(isManual: true).isManual, isTrue);
    expect(
      LanEndpoint.fromMap(<String, dynamic>{
        'host': '192.168.1.30',
        'port': 47831,
        'model': 'Windows PC',
      }).isManual,
      isFalse,
    );
  });

  test('手动地址拒绝非法端口、IPv6、域名和 0.0.0.0', () {
    for (final input in <String>[
      '192.168.1.20:abc',
      '192.168.1.20:0',
      '192.168.1.20:70000',
      '::1',
      'example.com',
      '0.0.0.0',
    ]) {
      expect(
        LanEndpoint.parseManualAddress(input, defaultPort: 47821),
        isNull,
        reason: input,
      );
    }
  });
}
