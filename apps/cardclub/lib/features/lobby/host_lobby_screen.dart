import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/lobby_models.dart';
import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Host Lobby screen: generates room code + QR, shows connected players,
/// and transitions to Game Configuration.
class HostLobbyScreen extends StatefulWidget {
  /// Creates the host lobby screen.
  const HostLobbyScreen({super.key, this.hostName = 'Host'});

  /// Display name for the host device.
  final String hostName;

  @override
  State<HostLobbyScreen> createState() => _HostLobbyScreenState();
}

class _HostLobbyScreenState extends State<HostLobbyScreen> {
  late final String _sessionId;
  late final String _joinCode;
  List<String> _ips = const <String>[];
  String? _selectedIp;
  bool _loadingIp = true;
  late List<LobbyParticipant> _participants;

  @override
  void initState() {
    super.initState();
    final rng = Random();
    _sessionId = 'sess_${rng.nextInt(900000) + 100000}';
    _joinCode = '${rng.nextInt(9000) + 1000}';
    _participants = <LobbyParticipant>[
      LobbyParticipant(
        playerId: 'host',
        name: widget.hostName,
        isHost: true,
        connected: true,
      ),
    ];
    unawaited(_loadIps());
  }

  Future<void> _loadIps() async {
    final ips = await discoverLocalIpv4Addresses();
    if (!mounted) return;
    setState(() {
      _ips = ips;
      _selectedIp = ips.isNotEmpty ? ips.first : null;
      _loadingIp = false;
    });
  }

  void _addPreviewPlayer() {
    final idx = _participants.length;
    setState(() {
      _participants = <LobbyParticipant>[
        ..._participants,
        LobbyParticipant(
          playerId: 'p_$idx',
          name: 'Player $idx',
          isHost: false,
          connected: true,
        ),
      ];
    });
  }

  void _openConfig() {
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              CreateBluffGameScreen(lobbyParticipants: _participants),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ip = _selectedIp;
    final qrPayload = jsonEncode(<String, dynamic>{
      'v': 1,
      'ip': ip ?? '',
      'port': 8765,
      'sessionId': _sessionId,
      'joinCode': _joinCode,
    });

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Host Lobby'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Colors.white60),
            ),
          ),
        ],
      ),
      body: ListView(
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
                  _joinCode,
                  style: const TextStyle(
                    color: kCardClubGreen,
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 6,
                  ),
                ),
                const SizedBox(height: 12),
                if (_loadingIp)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(color: kCardClubGreen),
                  )
                else if (ip != null)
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
                    style: TextStyle(color: Colors.white60, fontSize: 13),
                  ),
                const SizedBox(height: 10),
                if (ip != null)
                  Text(
                    'Host IP: $ip',
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                if (_ips.length > 1) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: _ips
                        .map(
                          (candidate) => ChoiceChip(
                            label: Text(candidate),
                            selected: candidate == _selectedIp,
                            selectedColor: const Color(0xFF0A2414),
                            labelStyle: TextStyle(
                              color: candidate == _selectedIp
                                  ? kCardClubGreen
                                  : Colors.white70,
                              fontSize: 12,
                            ),
                            onSelected: (_) =>
                                setState(() => _selectedIp = candidate),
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
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      'Connected Players (${_participants.length})',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (kDebugMode)
                      TextButton(
                        onPressed: _addPreviewPlayer,
                        child: const Text(
                          '+ Sim Player',
                          style: TextStyle(color: kCardClubGreen, fontSize: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ..._participants.map(
                  (p) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.circle,
                          size: 10,
                          color: p.connected ? kCardClubGreen : Colors.red,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.name,
                            style: const TextStyle(color: Colors.white),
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
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}
