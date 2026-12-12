import 'dart:io';

import 'package:network_info_plus/network_info_plus.dart';

/// Discovers candidate local IPv4 addresses for the Phase 1 hotspot spike.
///
/// On Android, when the device itself is hosting a mobile hotspot,
/// [NetworkInfo.getWifiIP] often returns `null`. We therefore combine it with
/// [NetworkInterface.list] so hotspot interfaces (e.g. `192.168.43.x`) are
/// still surfaced.
Future<List<String>> discoverLocalIpv4Addresses() async {
  final candidates = <String>{};

  try {
    final wifiIp = await NetworkInfo().getWifiIP();
    if (wifiIp != null && wifiIp.isNotEmpty && !wifiIp.startsWith('127.')) {
      candidates.add(wifiIp);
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
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (!addr.isLoopback && !ip.startsWith('127.')) {
          candidates.add(ip);
        }
      }
    }
  } on Object {
    // Ignore interface enumeration errors.
  }

  final sorted = candidates.toList(growable: false)
    ..sort((a, b) => _scoreIp(b).compareTo(_scoreIp(a)));
  return sorted;
}

int _scoreIp(String ip) {
  if (ip.startsWith('192.168.')) return 3;
  if (ip.startsWith('10.')) return 2;
  if (ip.startsWith('172.')) return 1;
  return 0;
}
