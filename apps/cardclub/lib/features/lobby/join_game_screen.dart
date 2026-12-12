import 'dart:async';
import 'dart:convert';

import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/lobby_models.dart';
import 'package:cardclub/features/lobby/waiting_lobby_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Join Game screen offering Option A (QR Scan) and Option B (Manual Code + IP).
class JoinGameScreen extends StatefulWidget {
  /// Creates the join game screen.
  const JoinGameScreen({super.key});

  @override
  State<JoinGameScreen> createState() => _JoinGameScreenState();
}

class _JoinGameScreenState extends State<JoinGameScreen> {
  final TextEditingController _nameController = TextEditingController(
    text: 'Player',
  );
  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _ipController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _scanQr() async {
    setState(() => _errorMessage = null);
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const _QrScannerView()),
    );
    if (scanned == null || !mounted) return;

    try {
      final decoded = jsonDecode(scanned);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Unrecognized QR code format.');
      }
      final ip = (decoded['ip'] as String? ?? '').trim();
      final code = (decoded['joinCode'] as String? ?? '').trim();
      if (ip.isEmpty || code.length != 4) {
        throw const FormatException('Incomplete room details in QR code.');
      }
      _ipController.text = ip;
      _codeController.text = code;
      _enterWaitingLobby(
        hostIp: ip,
        joinCode: code,
        sessionId: decoded['sessionId'] as String? ?? '',
      );
    } on Object {
      setState(() {
        _errorMessage = 'That QR code is not a valid CardClub session. Ask the host to show the room QR again or enter the code manually.';
      });
    }
  }

  void _joinManually() {
    final name = _nameController.text.trim();
    final ip = _ipController.text.trim();
    final code = _codeController.text.trim();

    if (name.isEmpty) {
      setState(() => _errorMessage = 'Please enter your player name.');
      return;
    }
    if (ip.isEmpty) {
      setState(
        () => _errorMessage = 'Enter the Host IP shown on the host phone.',
      );
      return;
    }
    if (code.length != 4 || int.tryParse(code) == null) {
      setState(() => _errorMessage = 'Enter the 4-digit Room Code.');
      return;
    }

    setState(() => _errorMessage = null);
    _enterWaitingLobby(hostIp: ip, joinCode: code, sessionId: '');
  }

  void _enterWaitingLobby({
    required String hostIp,
    required String joinCode,
    required String sessionId,
  }) {
    final name = _nameController.text.trim().isEmpty
        ? 'Player'
        : _nameController.text.trim();
    final info = LobbySessionInfo(
      sessionId: sessionId,
      joinCode: joinCode,
      hostIp: hostIp,
      port: 8765,
      participants: <LobbyParticipant>[
        const LobbyParticipant(
          playerId: 'host',
          name: 'Host',
          isHost: true,
          connected: true,
        ),
        LobbyParticipant(
          playerId: 'me',
          name: name,
          isHost: false,
          connected: true,
        ),
      ],
    );

    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) =>
              WaitingLobbyScreen(sessionInfo: info, localPlayerId: 'me'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Join Game'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          TextField(
            controller: _nameController,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Your Name',
              labelStyle: TextStyle(color: Colors.white60),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: Color(0xFF333333)),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: kCardClubGreen),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            onPressed: _scanQr,
            style: ElevatedButton.styleFrom(
              backgroundColor: kCardClubGreen,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text(
              'Scan Host QR Code',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
          const SizedBox(height: 20),
          const Row(
            children: <Widget>[
              Expanded(child: Divider(color: Color(0xFF262626))),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  'OR ENTER MANUALLY',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ),
              Expanded(child: Divider(color: Color(0xFF262626))),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _codeController,
            keyboardType: TextInputType.number,
            maxLength: 4,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: '4-Digit Room Code',
              labelStyle: TextStyle(color: Colors.white60),
              counterText: '',
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: Color(0xFF333333)),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: kCardClubGreen),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ipController,
            keyboardType: TextInputType.url,
            style: const TextStyle(color: Colors.white),
            decoration: const InputDecoration(
              labelText: 'Host IP (e.g. 192.168.43.1)',
              labelStyle: TextStyle(color: Colors.white60),
              enabledBorder: OutlineInputBorder(
                borderSide: BorderSide(color: Color(0xFF333333)),
              ),
              focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: kCardClubGreen),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (_errorMessage != null) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF3A0D0D),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent),
              ),
              child: Text(
                _errorMessage!,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            const SizedBox(height: 12),
          ],
          OutlinedButton(
            onPressed: _joinManually,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Color(0xFF444444)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text(
              'Join Room',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _QrScannerView extends StatefulWidget {
  const _QrScannerView();

  @override
  State<_QrScannerView> createState() => _QrScannerViewState();
}

class _QrScannerViewState extends State<_QrScannerView> {
  final MobileScannerController _controller = MobileScannerController();
  bool _handled = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan Room QR'),
      ),
      body: MobileScanner(
        controller: _controller,
        errorBuilder: (context, error) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const Icon(
                    Icons.no_photography_outlined,
                    color: Colors.white54,
                    size: 48,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Camera unavailable (${error.errorCode.name}).\nUse manual room code entry instead.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Back'),
                  ),
                ],
              ),
            ),
          );
        },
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
