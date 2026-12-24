import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:networking/networking.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/room_layout.dart';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/waiting_lobby_screen.dart';
import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Join Game screen offering Option A (QR Scan) and Option B (Manual Code + IP),
/// connecting to the host authority via [SessionController].
class JoinGameScreen extends ConsumerStatefulWidget {
  /// Creates the join game screen.
  const JoinGameScreen({super.key});

  @override
  ConsumerState<JoinGameScreen> createState() => _JoinGameScreenState();
}

class _JoinGameScreenState extends ConsumerState<JoinGameScreen> {
  String? _qrSession;
  bool _advanced = false;

  final TextEditingController _ipController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: defaultRoomPort.toString(),
  );
  final TextEditingController _codeController = TextEditingController();

  String? _validationError;
  bool _leaving = false;
  bool _joining = false;

  Future<void> _joinOnce(Future<void> Function() start) async {
    if (_joining || _leaving) return;
    _joining = true;
    try {
      await start();
    } finally {
      _joining = false;
    }
  }

  @override
  void dispose() {
    _ipController.dispose();
    _portController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _scanQr() async {
    setState(() => _validationError = null);
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(builder: (_) => const _QrScannerView()),
    );
    if (scanned == null || !mounted || _leaving) return;

    try {
      final decoded = jsonDecode(scanned);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Unrecognized QR code format.');
      }
      final ip = (decoded['ip'] as String? ?? '').trim();
      final rawIps = decoded['ips'] as List<dynamic>? ?? const <dynamic>[];
      final qrIps = rawIps.whereType<String>().toList(growable: false);
      final code = (decoded['joinCode'] as String? ?? '').trim();
      final port = decoded['port'] as int?;
      final room = (decoded['sessionId'] as String? ?? '').trim();
      if (decoded['v'] != 1 ||
          room.isEmpty ||
          port == null ||
          port < 1 ||
          port > 65535 ||
          !isLanAddress(ip) ||
          !RegExp(r'^\d{4}$').hasMatch(code)) {
        throw const FormatException('Incomplete room details in QR code.');
      }
      _qrSession = room;
      _advanced = false;
      _ipController.text = ip;
      _portController.text = '$port';
      _codeController.text = code;
      await _connectAndEnter(
        hostIp: ip,
        joinCode: code,
        port: port,
        expectedSessionId: room,
        fallbackIps: qrIps.where(isLanAddress).toList(),
      );
    } on Object {
      if (!mounted || _leaving) return;
      setState(() {
        _validationError =
            'Invalid QR. Scan the current host QR or enter the room code.';
      });
    }
  }

  Future<void> _joinManually() async {
    FocusScope.of(context).unfocus();
    final code = _codeController.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(code)) {
      setState(() => _validationError = 'Enter the 4-digit Room Code.');
      return;
    }
    final ip = _advanced ? _ipController.text.trim() : '';
    final port = _advanced
        ? int.tryParse(_portController.text.trim())
        : defaultRoomPort;
    if (_advanced && !isLanAddress(ip)) {
      setState(
        () => _validationError =
            'Enter the local IP from the host’s Advanced section.',
      );
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() => _validationError = 'Check the port in Advanced.');
      return;
    }
    setState(() => _validationError = null);
    await _connectAndEnter(
      hostIp: ip,
      joinCode: code,
      port: port,
      expectedSessionId: _qrSession,
    );
  }

  Future<void> _detectGatewayIp() async {
    final gw = await discoverHotspotGatewayIp();
    if (!mounted) return;
    if (gw != null) {
      setState(() {
        _ipController.text = gw;
        _validationError = null;
      });
    } else {
      setState(() {
        _validationError = 'Could not detect hotspot gateway IP. Connect to the host Wi-Fi/hotspot first.';
      });
    }
  }

  Future<void> _connectAndEnter({
    String? expectedSessionId,
    required String hostIp,
    required String joinCode,
    required int port,
    List<String> fallbackIps = const <String>[],
  }) async {
    final name = displayName.value;
    if (name.isEmpty) {
      await editName(context, first: true);
      if (!mounted || _leaving) return;
    }
    final ok = await ref
        .read(sessionControllerProvider.notifier)
        .joinRemote(
          expectedSessionId: expectedSessionId,

          playerName: displayName.value,
          hostIp: hostIp,
          joinCode: joinCode,
          port: port,
          fallbackIps: fallbackIps,
        );
    if (!ok || !mounted || _leaving) return;

    unawaited(
      Navigator.of(
        context,
      ).pushReplacement(BluffRoute(builder: (_) => const WaitingLobbyScreen())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (!popped) return;
        _leaving = true;
        if (_joining || ref.read(sessionControllerProvider).isBusy) {
          unawaited(
            ref.read(sessionControllerProvider.notifier).leaveOrCancel(),
          );
        }
      },
      child: _buildForm(context),
    );
  }

  Widget _buildForm(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final displayError = _validationError ?? session.localError;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Join Game'),
        actions: <Widget>[
          if (kDebugMode && session.diagnostics.isNotEmpty)
            IconButton(
              tooltip: 'Connection Diagnostics',
              icon: const Icon(Icons.bug_report_outlined, size: 20),
              onPressed: () {
                unawaited(
                  showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: const Color(0xFF121212),
                      title: const Text('Connection Diagnostics'),
                      content: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: session.diagnostics
                              .map(
                                (d) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Text(
                                    '${d.ok ? "PASS" : "FAIL"} [${d.stage.name}]: ${d.detail}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: d.ok
                                          ? kCardClubGreen
                                          : Colors.redAccent,
                                    ),
                                  ),
                                ),
                              )
                              .toList(growable: false),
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
        ],
      ),
      body: RoomBody(
        action: ElevatedButton(
          onPressed: session.isBusy ? null : () => _joinOnce(_joinManually),
          style: ElevatedButton.styleFrom(
            backgroundColor: kCardClubGreen,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          child: session.isBusy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: kCardClubGreen,
                  ),
                )
              : const Text(
                  'Join Room',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
        ),
        children: [
          ValueListenableBuilder<String>(
            valueListenable: displayName,
            builder: (_, name, _) => ListTile(
              contentPadding: EdgeInsets.zero,
              subtitle: const Text(
                'Display name',
                style: TextStyle(color: Colors.white60),
              ),
              title: Text(
                name.isEmpty ? 'Set your name' : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const NameButton(inRoom: false),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _codeController,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) {
              _qrSession = null;
              if (_validationError != null) {
                setState(() => _validationError = null);
              }
            },
            onSubmitted: (_) => _joinOnce(_joinManually),
            enabled: !session.isBusy,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            textInputAction: TextInputAction.done,
            scrollPadding: const EdgeInsets.only(bottom: 64),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 30,
              letterSpacing: 10,
              fontWeight: FontWeight.w700,
            ),
            decoration: const InputDecoration(
              labelText: '4-Digit Room Code',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              filled: true,
              fillColor: Color(0xff091a13),
              labelStyle: TextStyle(
                color: Colors.white70,
                fontSize: 16,
                letterSpacing: 0,
              ),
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
          if (displayError != null) ...<Widget>[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF3A0D0D),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.redAccent),
              ),
              child: Text(
                displayError,
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            const SizedBox(height: 12),
          ],
          const Text(
            'Use the same Wi-Fi or hotspot as the host.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60, fontSize: 13),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: session.isBusy ? null : () => _joinOnce(_scanQr),
            style: OutlinedButton.styleFrom(
              foregroundColor: kCardClubGreen,
              side: const BorderSide(color: Color(0xff26543b)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan Host QR Code'),
          ),
          ExpansionTile(
            title: const Text(
              'Advanced',
              style: TextStyle(fontSize: 13, color: Colors.white60),
            ),
            onExpansionChanged: (open) => setState(() => _advanced = open),
            children: [
              TextField(
                controller: _ipController,
                enabled: !session.isBusy,
                keyboardType: TextInputType.url,
                style: const TextStyle(color: Colors.white),
                decoration: InputDecoration(
                  labelText: 'Host IP (e.g. 192.168.43.1)',
                  labelStyle: const TextStyle(color: Colors.white60),
                  suffixIcon: IconButton(
                    tooltip: 'Auto-detect Hotspot Host IP',
                    icon: const Icon(Icons.my_location, color: kCardClubGreen),
                    onPressed: session.isBusy ? null : _detectGatewayIp,
                  ),
                  enabledBorder: const OutlineInputBorder(
                    borderSide: BorderSide(color: Color(0xFF333333)),
                  ),
                  focusedBorder: const OutlineInputBorder(
                    borderSide: BorderSide(color: kCardClubGreen),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _portController,
                enabled: !session.isBusy,
                keyboardType: TextInputType.number,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Port',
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
            ],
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
