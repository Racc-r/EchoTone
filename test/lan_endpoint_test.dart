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
}
