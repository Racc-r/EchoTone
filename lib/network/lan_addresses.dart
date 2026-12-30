import 'dart:io';

/// 本机网络接口与局域网地址选择工具。
class LanNetworkAddress {
  const LanNetworkAddress(this.address, this.interfaceName);

  final String address;
  final String interfaceName;

  @override
  String toString() => '$interfaceName:$address';
}

class LanAddressUtils {
  const LanAddressUtils._();

  static bool isValidIPv4(String? value) {
    if (value == null || value.trim().isEmpty) return false;
    final address = InternetAddress.tryParse(value.trim());
    return address != null && address.type == InternetAddressType.IPv4;
  }

  static bool isLoopback(String address) {
    final parts = _octets(address);
    return parts != null && parts[0] == 127;
  }

  static bool isLinkLocal(String address) {
    final parts = _octets(address);
    return parts != null && parts[0] == 169 && parts[1] == 254;
  }

  static bool isPrivateLan(String address) {
    final parts = _octets(address);
    if (parts == null) return false;
    if (parts[0] == 10) return true;
    if (parts[0] == 192 && parts[1] == 168) return true;
    return parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31;
  }

  static int preference({
    required String address,
    String? interfaceName,
  }) {
    final name = interfaceName?.toLowerCase() ?? '';
    if (isLoopback(address)) return 100;
    if (isLinkLocal(address)) return 70;
    var score = 0;
    if (name.contains('wlan') ||
        name.contains('wifi') ||
        name.contains('eth') ||
        name.contains('en')) {
      score -= 10;
    }
    if (name.contains('tun') ||
        name.contains('tap') ||
        name.contains('ppp') ||
        name.contains('vpn')) {
      score += 30;
    }
    if (name.contains('rmnet') ||
        name.contains('cellular') ||
        name.contains('mobile') ||
        name.contains('ccmni')) {
      score += 20;
    }
    if (!isPrivateLan(address)) score += 15;
    return score;
  }

  static List<LanNetworkAddress> sortedInterfaces(
    List<NetworkInterface> interfaces,
  ) {
    final result = <LanNetworkAddress>[];
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4 || address.isLoopback) {
          continue;
        }
        result.add(LanNetworkAddress(address.address, interface.name));
      }
    }
    result.sort((a, b) {
      final scoreA = preference(
        address: a.address,
        interfaceName: a.interfaceName,
      );
      final scoreB = preference(
        address: b.address,
        interfaceName: b.interfaceName,
      );
      if (scoreA != scoreB) return scoreA.compareTo(scoreB);
      return a.address.compareTo(b.address);
    });
    return result;
  }

  static Future<List<LanNetworkAddress>> localInterfaces() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: true,
      );
      return sortedInterfaces(interfaces);
    } catch (_) {
      return <LanNetworkAddress>[];
    }
  }

  static Future<List<String>> localIPv4Addresses() async {
    final addresses = await localInterfaces();
    return addresses.map((item) => item.address).toList();
  }

  static String? preferredAddress(List<LanNetworkAddress> addresses) {
    return addresses.isEmpty ? null : addresses.first.address;
  }

  static List<String> directedBroadcasts(String address) {
    final parts = _octets(address);
    if (parts == null) return <String>[];
    final result = <String>[];
    void add(String candidate) {
      if (isValidIPv4(candidate) && !result.contains(candidate)) {
        result.add(candidate);
      }
    }

    add('${parts[0]}.${parts[1]}.${parts[2]}.255');
    if (parts[0] == 10) {
      add('${parts[0]}.${parts[1]}.255.255');
      add('${parts[0]}.255.255.255');
    } else if (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31) {
      add('${parts[0]}.${parts[1]}.255.255');
      add('${parts[0]}.255.255.255');
    } else if (parts[0] == 192 && parts[1] == 168) {
      add('${parts[0]}.${parts[1]}.255.255');
    }
    return result;
  }

  static List<int>? _octets(String address) {
    final trimmed = address.trim();
    if (!isValidIPv4(trimmed)) return null;
    final parts = trimmed.split('.');
    if (parts.length != 4) return null;
    final values = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return null;
      values.add(value);
    }
    return values;
  }
}
