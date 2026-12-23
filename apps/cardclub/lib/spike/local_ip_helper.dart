import 'dart:io';

import 'package:network_info_plus/network_info_plus.dart';

/// Candidate local IPv4 address paired with interface diagnostics.
class LocalIpCandidate {
  /// Creates a local IP candidate.
  const LocalIpCandidate({
    required this.ip,
    required this.interfaceName,
    required this.isLoopback,
    required this.isLinkLocal,
    required this.category,
  });

  /// IPv4 address string.
  final String ip;

  /// OS network interface name (e.g. `wlan0`, `ap0`, `rmnet_data0`).
  final String interfaceName;

  /// Whether the address is loopback (`127.x.x.x`).
  final bool isLoopback;

  /// Whether the address is link-local (`169.254.x.x`).
  final bool isLinkLocal;

  /// Interface classification (`hotspot_wifi`, `cellular`, `vpn`, `emulator_nat`, `other`).
  final String category;

  /// Whether this IP is the standard Android emulator NAT address (`10.0.2.x`).
  bool get isEmulatorNat => ip.startsWith('10.0.2.');
}

/// Discovers candidate local IPv4 addresses with full interface diagnostics,
/// prioritizing hotspot/Wi-Fi interfaces over cellular (`rmnet`), VPN (`tun`),
/// or emulator NAT (`10.0.2.`).
Future<List<LocalIpCandidate>> discoverLocalIpCandidates() async {
  final byIp = <String, _ScoredCandidate>{};

  try {
    final wifiIp = await NetworkInfo().getWifiIP();
    if (wifiIp != null && wifiIp.isNotEmpty && !wifiIp.startsWith('127.')) {
      final category = _classifyInterface(ip: wifiIp, interfaceName: 'wifi');
      byIp[wifiIp] = _ScoredCandidate(
        candidate: LocalIpCandidate(
          ip: wifiIp,
          interfaceName: 'wifi',
          isLoopback: false,
          isLinkLocal: wifiIp.startsWith('169.254.'),
          category: category,
        ),
        score: _scoreCandidate(ip: wifiIp, interfaceName: 'wifi') + 10,
      );
    }
  } on Object {
    // Ignore platform errors and fall back to NetworkInterface.list.
  }

  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLinkLocal: true,
    );
    for (final iface in interfaces) {
      final ifaceName = iface.name.toLowerCase();
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (!addr.isLoopback && !addr.isLinkLocal && !ip.startsWith('127.')) {
          final category = _classifyInterface(ip: ip, interfaceName: ifaceName);
          final score = _scoreCandidate(ip: ip, interfaceName: ifaceName);
          final prev = byIp[ip];
          if (prev == null || score >= prev.score) {
            byIp[ip] = _ScoredCandidate(
              candidate: LocalIpCandidate(
                ip: ip,
                interfaceName: iface.name,
                isLoopback: addr.isLoopback,
                isLinkLocal: addr.isLinkLocal,
                category: category,
              ),
              score: score,
            );
          }
        }
      }
    }
  } on Object {
    // Ignore interface enumeration errors.
  }

  final sorted = byIp.values.toList(growable: false)
    ..sort((a, b) => b.score.compareTo(a.score));
  return sorted.map((e) => e.candidate).toList(growable: false);
}

/// Convenience helper returning just the sorted IP strings.
Future<List<String>> discoverLocalIpv4Addresses() async {
  final candidates = await discoverLocalIpCandidates();
  return candidates.map((c) => c.ip).toList(growable: false);
}

/// On a client phone connected to a host's mobile hotspot, the host phone
/// acts as the Wi-Fi gateway. Returns the gateway IPv4 address if available.
Future<String?> discoverHotspotGatewayIp() async {
  try {
    final gw = await NetworkInfo().getWifiGatewayIP();
    if (gw != null && gw.isNotEmpty && !gw.startsWith('127.')) {
      return gw;
    }
  } on Object {
    // Ignore platform errors.
  }
  return null;
}

class _ScoredCandidate {
  const _ScoredCandidate({required this.candidate, required this.score});

  final LocalIpCandidate candidate;
  final int score;
}

String _classifyInterface({required String ip, required String interfaceName}) {
  if (ip.startsWith('10.0.2.')) return 'emulator_nat';
  if (RegExp(r'^(rmnet|ccmni|seth|pdp|wwan|v4-rmnet|v4-ccmni)')
      .hasMatch(interfaceName)) {
    return 'cellular';
  }
  if (RegExp(r'^(tun|ppp|wg|ipsec|utun)').hasMatch(interfaceName)) {
    return 'vpn';
  }
  if (interfaceName.contains('ap') ||
      interfaceName.contains('wlan') ||
      interfaceName.contains('wifi') ||
      interfaceName.contains('en')) {
    return 'hotspot_wifi';
  }
  return 'other';
}

int _scoreCandidate({required String ip, required String interfaceName}) {
  var score = 0;

  if (interfaceName.contains('ap') ||
      interfaceName.contains('wlan') ||
      interfaceName.contains('wifi') ||
      interfaceName.contains('en')) {
    score += 20;
  }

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
