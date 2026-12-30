import 'dart:async';

import 'lan_endpoint.dart';

/// BLE 配对广播占位。
class BlePairing {
  static const String servicePrefix = 'RC-PAIR:';
  static final RegExp _codePattern = RegExp(r'^\d{6}$');

  final StreamController<PairingAdvertisement> _advertised =
      StreamController<PairingAdvertisement>.broadcast();

  Stream<PairingAdvertisement> get advertised => _advertised.stream;

  static String buildPayload(String code) => '$servicePrefix$code';

  static String? extractCode(String payload) {
    if (!payload.startsWith(servicePrefix)) return null;
    final code = payload.substring(servicePrefix.length);
    return _codePattern.hasMatch(code) ? code : null;
  }

  void emitHostAdvertisement({required String code, LanEndpoint? endpoint}) {
    _advertised.add(PairingAdvertisement(code: code, endpoint: endpoint));
  }

  Future<void> dispose() => _advertised.close();
}

class PairingAdvertisement {
  PairingAdvertisement({required this.code, this.endpoint});

  final String code;
  final LanEndpoint? endpoint;
}
