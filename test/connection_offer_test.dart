import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/network/connection_offer.dart';

void main() {
  group('IncomingConnectionGate', () {
    test('同一对端确认未结束时，重复连接被去重', () {
      final gate = IncomingConnectionGate(localHost: '192.168.1.20');

      final first = gate.evaluate(remoteHost: '192.168.1.30');
      final second = gate.evaluate(remoteHost: '192.168.1.30');

      expect(first.accept, isTrue);
      expect(second.accept, isFalse);
      expect(second.reason, ConnectionOfferReasons.duplicate);
    });

    test('已有活动连接时，其他设备不再弹窗', () {
      final gate = IncomingConnectionGate(localHost: '192.168.1.20');
      gate.markAccepted('192.168.1.30', 'peer-30');

      final samePeer = gate.evaluate(
        remoteHost: '192.168.1.30',
        remoteDeviceId: 'peer-30',
      );
      final otherPeer = gate.evaluate(remoteHost: '192.168.1.40');

      expect(samePeer.reason, ConnectionOfferReasons.alreadyConnected);
      expect(otherPeer.reason, ConnectionOfferReasons.busy);
    });

    test('用户拒绝后允许同一对端再次发起，避免永久屏蔽', () {
      final gate = IncomingConnectionGate(localHost: '192.168.1.20');
      expect(gate.evaluate(remoteHost: '192.168.1.30').accept, isTrue);
      gate.markDeclined('192.168.1.30', null);

      expect(gate.evaluate(remoteHost: '192.168.1.30').accept, isTrue);
    });

    test('普通主控端连入不因本机 IP 排序靠后被提前拒绝', () {
      final higherLocalIp = IncomingConnectionGate(localHost: '192.168.1.30');

      final offer = higherLocalIp.evaluate(remoteHost: '192.168.1.10');

      expect(offer.accept, isTrue);
    });

    test('双方同时互连时按稳定 IP 顺序只让一侧进入确认', () {
      final lowerIpWins = IncomingConnectionGate(localHost: '192.168.1.10');
      final higherIpLoses = IncomingConnectionGate(localHost: '192.168.1.30');
      lowerIpWins.markOutgoingAttempt('192.168.1.30', null);
      higherIpLoses.markOutgoingAttempt('192.168.1.10', null);

      expect(lowerIpWins.evaluate(remoteHost: '192.168.1.30').accept, isTrue);
      final losing = higherIpLoses.evaluate(remoteHost: '192.168.1.10');

      expect(losing.accept, isFalse);
      expect(losing.reason, ConnectionOfferReasons.tieLost);
    });

    test('活动连接关闭后释放仲裁位', () {
      final gate = IncomingConnectionGate(localHost: '192.168.1.20');
      gate.markAccepted('192.168.1.30', null);
      expect(
        gate.evaluate(remoteHost: '192.168.1.30').reason,
        ConnectionOfferReasons.alreadyConnected,
      );

      gate.markClosed(remoteHost: '192.168.1.30');

      expect(gate.evaluate(remoteHost: '192.168.1.30').accept, isTrue);
    });

    test('拒绝帧携带明确原因', () {
      final encoded = ConnectionRejection.encode(
        ConnectionOfferReasons.userDenied,
      );

      expect(encoded, contains('"type":"connection_rejected"'));
      expect(encoded, contains('"reason":"user_denied"'));
      expect(
        ConnectionRejection.reasonFromHeader({'reason': 'busy'}),
        ConnectionOfferReasons.busy,
      );
    });
  });
}
