import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:networking/networking.dart';

/// Throwaway Client (QR Scan + Manual IP + Rejoin) screen for Phase 1.
class SpikeClientScreen extends StatefulWidget {
  /// Creates the spike client screen.
  const SpikeClientScreen({super.key});

  @override
  State<SpikeClientScreen> createState() => _SpikeClientScreenState();
}

class _SpikeClientScreenState extends State<SpikeClientScreen> {
  final TextEditingController _nameController = TextEditingController(
    text: 'Phone',
  );
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: '8765',
  );
  final TextEditingController _sessionController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  SpikeClient? _client;
  StreamSubscription<SpikeStateUpdate>? _stateSub;
  StreamSubscription<SpikeProtocolError>? _errSub;
  StreamSubscription<bool>? _connSub;

  SpikeStateUpdate? _latestState;
  bool _connected = false;
  String? _statusMessage;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    _ipController.dispose();
    _portController.dispose();
    _sessionController.dispose();
    _codeController.dispose();
    unawaited(_disposeClient());
    super.dispose();
  }

  Future<void> _disposeClient() async {
    await _stateSub?.cancel();
    await _errSub?.cancel();
    await _connSub?.cancel();
    await _client?.dispose();
    _client = null;
  }

  Future<void> _scanQr() async {
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const _QrScannerPage()),
    );
    if (scanned == null || !mounted) return;

    try {
      final decoded = jsonDecode(scanned);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('QR payload is not a JSON object.');
      }
      _ipController.text = decoded['ip'] as String? ?? '';
      _portController.text = '${decoded['port'] ?? 8765}';
      _sessionController.text = decoded['sessionId'] as String? ?? '';
      _codeController.text = decoded['joinCode'] as String? ?? '';
      await _connect(fresh: true);
    } on Object catch (e) {
      setState(() {
        _statusMessage = 'Invalid QR code: $e';
      });
    }
  }

  Future<void> _connect({required bool fresh}) async {
    setState(() {
      _busy = true;
      _statusMessage = fresh ? 'Connecting...' : 'Rejoining...';
    });

    try {
      if (fresh || _client == null) {
        await _disposeClient();
        final port = int.tryParse(_portController.text.trim()) ?? 8765;
        final client = SpikeClient(
          host: _ipController.text.trim(),
          port: port,
          sessionId: _sessionController.text.trim(),
          joinCode: _codeController.text.trim(),
          playerName: _nameController.text.trim(),
        );
        _client = client;
        _stateSub = client.states.listen((state) {
          if (mounted) {
            setState(() {
              _latestState = state;
            });
          }
        });
        _errSub = client.errors.listen((err) {
          if (mounted) {
            setState(() {
              _statusMessage = 'Error [${err.code}]: ${err.message}';
            });
          }
        });
        _connSub = client.connectionChanges.listen((isConn) {
          if (mounted) {
            setState(() {
              _connected = isConn;
            });
          }
        });
      }

      await _client!.connect();
      if (mounted) {
        setState(() {
          _connected = true;
          _statusMessage = _client!.wasRejoined
              ? 'Rejoined as ${_client!.playerId}'
              : 'Joined as ${_client!.playerId}';
        });
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _connected = false;
          _statusMessage = 'Connection failed: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _simulateDrop() async {
    await _client?.disconnect();
    if (mounted) {
      setState(() {
        _connected = false;
        _statusMessage = 'Disconnected (token kept for rejoin).';
      });
    }
  }

  void _sendPing() {
    try {
      _client?.sendAction('ping');
    } on Object catch (e) {
      setState(() {
        _statusMessage = 'Send failed: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final client = _client;
    final state = _latestState;

    return Scaffold(
      appBar: AppBar(title: const Text('Phase 1 Client')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          TextField(
            controller: _nameController,
            decoration: const InputDecoration(labelText: 'Player Name'),
          ),
          const SizedBox(height: 8),
          ElevatedButton.icon(
            onPressed: _busy ? null : _scanQr,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan Host QR Code'),
          ),
          const Divider(height: 24),
          TextField(
            controller: _ipController,
            decoration: const InputDecoration(labelText: 'Host IP'),
          ),
          TextField(
            controller: _portController,
            decoration: const InputDecoration(labelText: 'Port'),
            keyboardType: TextInputType.number,
          ),
          TextField(
            controller: _sessionController,
            decoration: const InputDecoration(labelText: 'Session ID'),
          ),
          TextField(
            controller: _codeController,
            decoration: const InputDecoration(labelText: 'Join Code'),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              ElevatedButton(
                onPressed: _busy ? null : () => _connect(fresh: true),
                child: const Text('Join'),
              ),
              ElevatedButton(
                onPressed: _connected ? _sendPing : null,
                child: const Text('Send Ping Action'),
              ),
              OutlinedButton(
                onPressed: _connected ? _simulateDrop : null,
                child: const Text('Simulate Drop'),
              ),
              ElevatedButton(
                onPressed:
                    (!_busy && !_connected && client?.reconnectToken != null)
                    ? () => _connect(fresh: false)
                    : null,
                child: const Text('Rejoin Session'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_statusMessage != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_statusMessage!),
              ),
            ),
          if (state != null) ...<Widget>[
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'Shared Counter: ${state.counter} (seq ${state.seq})',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('Last Event: ${state.lastEvent}'),
                    const SizedBox(height: 8),
                    const Text(
                      'Players:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    ...state.players.map(
                      (p) => Text(
                        '• ${p.playerName} (${p.playerId}): '
                        '${p.connected ? "online" : "offline"}',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan Host QR')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          for (final barcode in capture.barcodes) {
            final value = barcode.rawValue;
            if (value != null && value.isNotEmpty) {
              _handled = true;
              Navigator.of(context).pop(value);
              break;
            }
          }
        },
      ),
    );
  }
}
