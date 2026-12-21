import 'dart:async';
import 'dart:convert';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Host Lobby screen backed by [BluffSessionAuthority].
///
/// Displays the live room code, QR code, host IP selector, and real-time
/// connected player list from the authority.
class HostLobbyScreen extends ConsumerStatefulWidget {
  /// Creates the host lobby screen.
  const HostLobbyScreen({super.key, this.hostName = 'Host'});

  /// Display name for the host device.
  final String hostName;

  @override
  ConsumerState<HostLobbyScreen> createState() => _HostLobbyScreenState();
}

class _HostLobbyScreenState extends ConsumerState<HostLobbyScreen> {
  Timer? _ipRefreshTimer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (mounted && !_leaving) {
        unawaited(
          ref
              .read(sessionControllerProvider.notifier)
              .startHosting(hostName: widget.hostName),
        );
      }
    });
    _ipRefreshTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) {
        unawaited(
          ref.read(sessionControllerProvider.notifier).refreshHostIps(),
        );
      }
    });
  }

  @override
  void dispose() {
    _ipRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _cancelHosting() async {
    if (_leaving) return;
    _leaving = true;
    _ipRefreshTimer?.cancel();
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  void _openConfig() {
    unawaited(
      Navigator.of(context).push(
        BluffRoute(
          builder: (_) => const CreateBluffGameScreen(isMultiplayer: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final controller = ref.read(sessionControllerProvider.notifier);
    final lobby = session.snapshot?.lobby;
    final ip = session.selectedHostIp;

    final qrPayload = lobby == null
        ? ''
        : jsonEncode(<String, dynamic>{
            'v': 1,
            'ip': ip ?? '',
            'ips': session.hostIps
                .where((c) => c.category != 'cellular' && c.category != 'vpn')
                .map((c) => c.ip)
                .toList(growable: false),
            'port': session.port,
            'sessionId': lobby.sessionId,
            'joinCode': lobby.joinCode,
          });

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_cancelHosting());
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Host Lobby'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _cancelHosting,
          ),
          actions: <Widget>[
            if (kDebugMode && lobby != null)
              IconButton(
                tooltip: 'Host Diagnostics',
                icon: const Icon(Icons.bug_report_outlined, size: 20),
                onPressed: () {
                  unawaited(
                    showDialog<void>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        backgroundColor: const Color(0xFF121212),
                        title: const Text('Host Diagnostics'),
                        content: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                'Bound: ${session.boundAddress}:${session.port}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'QR: $qrPayload',
                                style: const TextStyle(fontSize: 11),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Interfaces:',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                              ...session.hostIps.map(
                                (c) => Text(
                                  '• ${c.interfaceName}: ${c.ip} [${c.category}] (loop=${c.isLoopback}, linkLocal=${c.isLinkLocal})',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ),
                        ),
                        actions: <Widget>[
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Close'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            TextButton(
              onPressed: _cancelHosting,
              child: const Text(
                'Cancel',
                style: TextStyle(color: Colors.white60),
              ),
            ),
          ],
        ),
        body: session.isBusy || lobby == null
            ? Center(
                child: session.localError != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          session.localError!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.redAccent),
                        ),
                      )
                    : const CircularProgressIndicator(color: kCardClubGreen),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101010),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF262626)),
                    ),
                    child: Column(
                      children: <Widget>[
                        const Text(
                          'ROOM CODE',
                          style: TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          lobby.joinCode,
                          style: const TextStyle(
                            color: kCardClubGreen,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 6,
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (ip != null)
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: QrImageView(data: qrPayload, size: 176),
                          )
                        else
                          const Text(
                            'Enable Hotspot or Wi-Fi so players can connect.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white60,
                              fontSize: 13,
                            ),
                          ),
                        const SizedBox(height: 10),
                        if (ip != null)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Text(
                                'Host: $ip:${session.port}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Refresh IPs',
                                icon: const Icon(
                                  Icons.refresh,
                                  size: 16,
                                  color: kCardClubGreen,
                                ),
                                onPressed: () =>
                                    unawaited(controller.refreshHostIps()),
                              ),
                            ],
                          ),
                        if (session.hostIps.any((c) => c.category == 'vpn'))
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text(
                              'VPN detected — turn OFF VPN if other phones cannot connect.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.amberAccent,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        if (ip != null && ip.startsWith('10.0.2.'))
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text(
                              'Emulator NAT IP (10.0.2.x) cannot be reached by a physical phone directly. Host on the physical phone instead, or run: adb forward tcp:8765 tcp:8765',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.amberAccent,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        if (session.hostIps.length > 1) ...<Widget>[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.center,
                            children: session.hostIps
                                .map(
                                  (candidate) => ChoiceChip(
                                    label: Text(
                                      '${candidate.interfaceName}: ${candidate.ip}',
                                    ),
                                    selected: candidate.ip == ip,
                                    selectedColor: const Color(0xFF0A2414),
                                    labelStyle: TextStyle(
                                      color: candidate.ip == ip
                                          ? kCardClubGreen
                                          : Colors.white70,
                                      fontSize: 12,
                                    ),
                                    onSelected: (_) =>
                                        controller.selectHostIp(candidate.ip),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF101010),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF262626)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Connected Players (${lobby.players.where((p) => p.connected).length})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...lobby.players.map(
                          (p) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: <Widget>[
                                Icon(
                                  Icons.circle,
                                  size: 10,
                                  color: p.connected
                                      ? kCardClubGreen
                                      : Colors.red,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    p.connected
                                        ? p.name
                                        : '${p.name} (Disconnected)',
                                    style: TextStyle(
                                      color: p.connected
                                          ? Colors.white
                                          : Colors.white54,
                                    ),
                                  ),
                                ),
                                if (p.isHost)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0A2414),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: kCardClubGreen),
                                    ),
                                    child: const Text(
                                      'HOST',
                                      style: TextStyle(
                                        color: kCardClubGreen,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton(
                    onPressed: _openConfig,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kCardClubGreen,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text(
                      'Configure Game',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
