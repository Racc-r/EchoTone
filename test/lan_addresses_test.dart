import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/network/lan_addresses.dart';

void main() {
  test('Wi-Fi 地址优先于 VPN 和移动数据网卡', () {
    final wifiScore = LanAddressUtils.preference(
      address: '192.168.1.20',
      interfaceName: 'wlan0',
    );
    final vpnScore = LanAddressUtils.preference(
      address: '10.0.0.20',
      interfaceName: 'tun0',
    );
    final cellularScore = LanAddressUtils.preference(
      address: '10.1.1.20',
      interfaceName: 'rmnet_data0',
    );

    expect(wifiScore, lessThan(vpnScore));
    expect(wifiScore, lessThan(cellularScore));
  });

  test('识别常见私网地址', () {
    expect(LanAddressUtils.isPrivateLan('10.20.30.40'), isTrue);
    expect(LanAddressUtils.isPrivateLan('172.16.5.6'), isTrue);
    expect(LanAddressUtils.isPrivateLan('172.31.255.255'), isTrue);
    expect(LanAddressUtils.isPrivateLan('172.32.0.1'), isFalse);
    expect(LanAddressUtils.isPrivateLan('192.168.1.1'), isTrue);
    expect(LanAddressUtils.isPrivateLan('8.8.8.8'), isFalse);
  });

  test('按常见网段生成定向广播地址', () {
    expect(
      LanAddressUtils.directedBroadcasts('192.168.1.20'),
      containsAll(<String>['192.168.1.255', '192.168.255.255']),
    );
    expect(
      LanAddressUtils.directedBroadcasts('10.2.3.4'),
      containsAll(<String>['10.2.3.255', '10.2.255.255', '10.255.255.255']),
    );
    expect(
      LanAddressUtils.directedBroadcasts('172.16.8.9'),
      containsAll(<String>['172.16.8.255', '172.16.255.255']),
    );
    expect(LanAddressUtils.directedBroadcasts('invalid'), isEmpty);
  });
}
