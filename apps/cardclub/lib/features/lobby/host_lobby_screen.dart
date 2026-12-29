import 'dart:async';
import 'dart:convert';

import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/room_layout.dart';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/feedback/cardclub_feedback.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/game_catalog.dart';
import 'package:cardclub/features/lobby/game_library_screen.dart';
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
  const HostLobbyScreen({
    super.key,
    this.hostName = 'Host',
    this.preselectedGameId,
  });

  /// Display name for the host device.
  final String hostName;

  /// Optional preselected game ID when launched from a game's details page.
  final String? preselectedGameId;

  @override
  ConsumerState<HostLobbyScreen> createState() => _HostLobbyScreenState();
}

class _HostLobbyScreenState extends ConsumerState<HostLobbyScreen>
    with WidgetsBindingObserver {
  Timer? _ipRefreshTimer;
  bool _leaving = false;
  bool _openingConfig = false;
  bool _routeIsCurrent = true;
  bool _isForeground = true;
  bool _wasPaused = false;
  bool _refreshInFlight = false;

  bool get _isActive => _routeIsCurrent && _isForeground && !_leaving;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isForeground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    Future<void>.microtask(() {
      if (mounted && !_leaving) {
        unawaited(
          ref
              .read(sessionControllerProvider.notifier)
              .startHosting(hostName: widget.hostName),
        );
      }
    });
    _syncIpRefreshTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    if (isCurrent != _routeIsCurrent) {
      _routeIsCurrent = isCurrent;
      _syncIpRefreshTimer();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground != _isForeground) {
      _isForeground = foreground;
      _syncIpRefreshTimer();
    }
  }

  void _syncIpRefreshTimer() {
    if (!mounted || !_isActive) {
      if (_ipRefreshTimer != null) {
        _ipRefreshTimer?.cancel();
        _ipRefreshTimer = null;
        _wasPaused = true;
      }
      return;
    }
    if (_wasPaused) {
      _wasPaused = false;
      unawaited(_refreshIpsOnce());
    }
    _ipRefreshTimer ??= Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_isActive) return;
      unawaited(_refreshIpsOnce());
    });
  }

  Future<void> _refreshIpsOnce() async {
    if (!mounted || !_isActive || _refreshInFlight) return;
    _refreshInFlight = true;
    try {
      await ref.read(sessionControllerProvider.notifier).refreshHostIps();
    } finally {
      _refreshInFlight = false;
    }
  }

  @override
  void dispose() {
    _leaving = true;
    WidgetsBinding.instance.removeObserver(this);
    _ipRefreshTimer?.cancel();
    _ipRefreshTimer = null;
    super.dispose();
  }

  Future<void> _cancelHosting() async {
    if (_leaving) return;
    _leaving = true;
    _syncIpRefreshTimer();
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _openConfig() async {
    if (_leaving || _openingConfig) return;
    _openingConfig = true;
    try {
      final preselected = GameCatalog.byId(widget.preselectedGameId);
      final Route<void> route = preselected != null
          ? BluffRoute(
              builder: (_) => const CreateBluffGameScreen(isMultiplayer: true),
            )
          : MaterialPageRoute<void>(
              builder: (_) => const GameLibraryScreen(
                entryContext: GameLibraryContext.multiplayer,
              ),
            );
      await Navigator.of(context).push(route);
    } finally {
      _openingConfig = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider.select((s) => s.snapshot?.lobby), (
      prev,
      next,
    ) {
      ref
          .read(cardClubFeedbackProvider.notifier)
          .emitLobbyTransition(prev, next, foreground: _isForeground);
    });
    final session = ref.watch(
      sessionControllerProvider.select(
        (s) => (
          lobby: s.snapshot?.lobby,
          hostIps: s.hostIps,
          selectedHostIp: s.selectedHostIp,
          port: s.port,
          boundAddress: s.boundAddress,
          isBusy: s.isBusy,
          localError: s.localError,
        ),
      ),
    );
    final controller = ref.read(sessionControllerProvider.notifier);
    final lobby = session.lobby;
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
            tooltip: 'Cancel hosting',
            icon: const Icon(Icons.close),
            onPressed: _cancelHosting,
          ),
          actions: <Widget>[
            if (lobby != null) const NameButton(),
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
            : RoomBody(
                action: ElevatedButton(
                  onPressed: () => unawaited(_openConfig()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kCardClubGreen,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    GameCatalog.byId(widget.preselectedGameId) != null
                        ? 'Configure ${GameCatalog.byId(widget.preselectedGameId)!.title}'
                        : 'Choose Game',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ),
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 16, 14, 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF091A13),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF193C2C)),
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
                            fontSize: 36,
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
                        const SizedBox(height: 12),
                        const Text(
                          'Use the same Wi-Fi or hotspot',
                          style: TextStyle(color: Colors.white70),
                        ),
                        if (ip != null)
                          Material(
                            color: Colors.transparent,
                            child: ExpansionTile(
                              dense: true,
                              title: const Text(
                                'Advanced',
                                style: TextStyle(
                                  color: Colors.white60,
                                  fontSize: 13,
                                ),
                              ),
                              children: [
                                SelectableText(
                                  'Host IP  $ip    Port  ${session.port}',
                                ),
                                for (final candidate in session.hostIps)
                                  if (candidate.category != 'cellular' &&
                                      candidate.category != 'vpn')
                                    ChoiceChip(
                                      label: Text(candidate.ip),
                                      selected: candidate.ip == ip,
                                      onSelected: (_) =>
                                          controller.selectHostIp(candidate.ip),
                                    ),
                                TextButton(
                                  onPressed: controller.refreshHostIps,
                                  child: const Text('Refresh addresses'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  RoomRoster(players: lobby.players),
                ],
              ),
      ),
    );
  }
}
