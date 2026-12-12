import 'dart:async';
import 'dart:convert';

import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Throwaway Host (Authority + QR) screen for Phase 1.
class SpikeHostScreen extends StatefulWidget {
  /// Creates the spike host screen.
  const SpikeHostScreen({super.key});

  @override
  State<SpikeHostScreen> createState() => _SpikeHostScreenState();
}

class _SpikeHostScreenState extends State<SpikeHostScreen> {
  SpikeAuthorityServer? _server;
  StreamSubscription<SpikeServerSnapshot>? _sub;
  SpikeServerSnapshot? _snapshot;
  List<String> _ips = const <String>[];
  String? _selectedIp;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_startHost());
  }

  Future<void> _startHost() async {
    try {
      final ips = await discoverLocalIpv4Addresses();
      SpikeAuthorityServer server;
      try {
        server = await SpikeAuthorityServer.start(port: 8765);
      } on Object {
        server = await SpikeAuthorityServer.start(port: 0);
      }

      if (!mounted) {
        await server.close();
        return;
      }

      _server = server;
      _ips = ips;
      _selectedIp = ips.isNotEmpty ? ips.first : null;
      _snapshot = server.currentSnapshot;
      _sub = server.snapshots.listen((snap) {
        if (mounted) {
          setState(() {
            _snapshot = snap;
          });
        }
      });
      setState(() {});
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to start server: $e';
        });
      }
    }
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_server?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snapshot;
    final ip = _selectedIp;

    return Scaffold(
      appBar: AppBar(title: const Text('Phase 1 Host (Authority)')),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            )
          : snap == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: <Widget>[
                if (ip != null)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      color: Colors.white,
                      child: QrImageView(
                        data: jsonEncode(<String, dynamic>{
                          'ip': ip,
                          'port': snap.port,
                          'sessionId': snap.sessionId,
                          'joinCode': snap.joinCode,
                        }),
                        size: 200,
                      ),
                    ),
                  )
                else
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No local IPv4 address found. Enable Hotspot or Wi-Fi and reopen.',
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (_ips.isNotEmpty) ...<Widget>[
                  const Text(
                    'Select Host IP (tap if hotspot IP differs):',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: _ips
                        .map(
                          (candidate) => ChoiceChip(
                            label: Text(candidate),
                            selected: candidate == _selectedIp,
                            onSelected: (_) {
                              setState(() {
                                _selectedIp = candidate;
                              });
                            },
                          ),
                        )
                        .toList(growable: false),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('IP: ${ip ?? "unknown"}'),
                        Text('Port: ${snap.port}'),
                        Text('Session ID: ${snap.sessionId}'),
                        Text(
                          'Join Code: ${snap.joinCode}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Shared Counter: ${snap.counter} (seq ${snap.serverSeq})',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text('Last Event: ${snap.lastEvent}'),
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          onPressed: _server?.broadcastHostPing,
                          icon: const Icon(Icons.send),
                          label: const Text('Broadcast Host Ping'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Players (${snap.players.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                if (snap.players.isEmpty)
                  const Text('No players joined yet.')
                else
                  ...snap.players.map(
                    (p) => ListTile(
                      dense: true,
                      leading: Icon(
                        Icons.circle,
                        size: 12,
                        color: p.connected ? Colors.green : Colors.red,
                      ),
                      title: Text('${p.playerName} (${p.playerId})'),
                      subtitle: Text(
                        p.connected ? 'Connected' : 'Disconnected',
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
