import 'dart:io';

import 'package:network_info_plus/network_info_plus.dart';

/// Discovers candidate local IPv4 addresses, prioritizing hotspot/Wi-Fi
/// interfaces over cellular (`rmnet`), VPN (`tun`), or emulator NAT (`10.0.2.`).
Future<List<String>> discoverLocalIpv4Addresses() async {
  final scored = <String, int>{};

  try {
    final wifiIp = await NetworkInfo().getWifiIP();
    if (wifiIp != null && wifiIp.isNotEmpty && !wifiIp.startsWith('127.')) {
      scored[wifiIp] = _scoreCandidate(ip: wifiIp, interfaceName: 'wifi') + 10;
    }
  } on Object {
    // Ignore platform errors and fall back to NetworkInterface.list.
  }

  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: false,
    );
    for (final iface in interfaces) {
      final ifaceName = iface.name.toLowerCase();
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (!addr.isLoopback && !ip.startsWith('127.')) {
          final score = _scoreCandidate(ip: ip, interfaceName: ifaceName);
          final prev = scored[ip];
          if (prev == null || score > prev) {
            scored[ip] = score;
          }
        }
      }
    }
  } on Object {
    // Ignore interface enumeration errors.
  }

  final sorted = scored.keys.toList(growable: false)
    ..sort((a, b) => scored[b]!.compareTo(scored[a]!));
  return sorted;
}

int _scoreCandidate({required String ip, required String interfaceName}) {
  var score = 0;

  // Prefer typical Wi-Fi / hotspot interface names
  if (interfaceName.contains('ap') ||
      interfaceName.contains('wlan') ||
      interfaceName.contains('wifi') ||
      interfaceName.contains('en')) {
    score += 20;
  }

  // Deprioritize cellular / VPN / emulator NAT
  if (interfaceName.contains('rmnet') ||
      interfaceName.contains('ccmni') ||
      interfaceName.contains('tun') ||
      interfaceName.contains('ppp')) {
    score -= 20;
  }
  if (ip.startsWith('10.0.2.')) {
    score -= 15;
  }

  if (ip.startsWith('192.168.43.')) {
    score += 12;
  } else if (ip.startsWith('192.168.')) {
    score += 9;
  } else if (ip.startsWith('10.')) {
    score += 6;
  } else if (ip.startsWith('172.')) {
    score += 3;
  }

  return score;
}
