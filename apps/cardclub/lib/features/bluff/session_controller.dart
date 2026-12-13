import 'dart:async';
import 'dart:io';

import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

/// Live multiplayer session UI state shared across Lobby, Config, and Game.
class SessionUiState {
  /// Creates a session UI state.
  const SessionUiState({
    this.isHost = false,
    this.isBusy = false,
    this.hostIps = const <LocalIpCandidate>[],
    this.selectedHostIp,
    this.boundAddress = 'unbound',
    this.port = 8765,
    this.snapshot,
    this.diagnostics = const <ConnectionDiagnosticEntry>[],
    this.localError,
  });

  /// Whether this device is running the authority.
  final bool isHost;

  /// Whether a network operation (starting/joining) is in progress.
  final bool isBusy;

  /// Candidate local IPv4 addresses on the host with interface names.
  final List<LocalIpCandidate> hostIps;

  /// Selected IPv4 address encoded in the host QR code.
  final String? selectedHostIp;

  /// Actual bound server address (`0.0.0.0` on host).
  final String boundAddress;

  /// Bound TCP port.
  final int port;

  /// Latest authoritative client snapshot (both Host loopback and remote joiners).
  final BluffClientSnapshot? snapshot;

  /// Connection-stage diagnostics from the latest attempt.
  final List<ConnectionDiagnosticEntry> diagnostics;

  /// Player-facing connection or validation error.
  final String? localError;

  /// Returns a copy with updated fields.
  SessionUiState copyWith({
    bool? isHost,
    bool? isBusy,
    List<LocalIpCandidate>? hostIps,
    String? selectedHostIp,
    String? boundAddress,
    int? port,
    BluffClientSnapshot? snapshot,
    List<ConnectionDiagnosticEntry>? diagnostics,
    String? localError,
    bool clearError = false,
  }) {
    return SessionUiState(
      isHost: isHost ?? this.isHost,
      isBusy: isBusy ?? this.isBusy,
      hostIps: hostIps ?? this.hostIps,
      selectedHostIp: selectedHostIp ?? this.selectedHostIp,
      boundAddress: boundAddress ?? this.boundAddress,
      port: port ?? this.port,
      snapshot: snapshot ?? this.snapshot,
      diagnostics: diagnostics ?? this.diagnostics,
      localError: clearError ? null : (localError ?? this.localError),
    );
  }
}

/// Riverpod provider for the live multiplayer [SessionController].
final sessionControllerProvider =
    NotifierProvider<SessionController, SessionUiState>(SessionController.new);

/// Coordinates [BluffSessionAuthority] (host) and [BluffSessionClient]
/// (both host via [LoopbackTransport] and joiners via [WebSocketTransport]).
class SessionController extends Notifier<SessionUiState> {
  BluffSessionAuthority? _authority;
  BluffSessionClient? _client;
  StreamSubscription<BluffClientSnapshot>? _clientSub;

  @override
  SessionUiState build() {
    ref.onDispose(() {
      unawaited(_cleanup());
    });
    return const SessionUiState();
  }

  /// Starts hosting a new session and connects the host's own loopback client.
  Future<void> startHosting({String hostName = 'Host'}) async {
    await _cleanup();
    state = const SessionUiState(isHost: true, isBusy: true);

    try {
      final ips = await discoverLocalIpCandidates();
      BluffSessionAuthority authority;
      try {
        authority = await BluffSessionAuthority.start(
          port: 8765,
          hostName: hostName,
        );
      } on Object {
        authority = await BluffSessionAuthority.start(
          port: 0,
          hostName: hostName,
        );
      }
      _authority = authority;

      final pair = LoopbackTransportPair.create();
      authority.attachHostLoopback(pair.serverSide);

      final client = BluffSessionClient(
        playerName: hostName,
        joinCode: authority.joinCode,
      );
      _client = client;
      _clientSub = client.snapshots.listen((snap) {
        state = state.copyWith(snapshot: snap);
      });

      await client.connect(
        transport: pair.clientSide,
        playerId: BluffSessionAuthority.hostPlayerId,
        reconnectToken: authority.hostReconnectToken,
      );

      state = SessionUiState(
        isHost: true,
        isBusy: false,
        hostIps: ips,
        selectedHostIp: ips.isNotEmpty ? ips.first.ip : null,
        boundAddress: authority.boundAddress,
        port: authority.port,
        snapshot: client.currentSnapshot,
        diagnostics: client.currentSnapshot.diagnostics,
      );
    } on Object catch (e) {
      await _cleanup();
      state = SessionUiState(
        isHost: true,
        isBusy: false,
        localError: 'Failed to start host session: $e',
      );
    }
  }

  /// Updates the host IP encoded in the QR code.
  void selectHostIp(String ip) {
    state = state.copyWith(selectedHostIp: ip);
  }

  /// Re-scans local network interfaces (useful if hotspot/client connected
  /// after the Host Lobby was opened).
  Future<void> refreshHostIps() async {
    if (!state.isHost) return;
    final ips = await discoverLocalIpCandidates();
    final current = state.selectedHostIp;
    final stillValid = current != null && ips.any((c) => c.ip == current);
    state = state.copyWith(
      hostIps: ips,
      selectedHostIp: stillValid
          ? current
          : (ips.isNotEmpty ? ips.first.ip : null),
    );
  }

  /// Connects to a remote host over WebSocket, optionally trying multiple
  /// [fallbackIps] (e.g. QR candidate list + hotspot gateway IP) if the primary
  /// [hostIp] is unreachable.
  Future<bool> joinRemote({
    required String playerName,
    required String hostIp,
    required String joinCode,
    int port = 8765,
    List<String> fallbackIps = const <String>[],
  }) async {
    await _cleanup();
    state = SessionUiState(isHost: false, isBusy: true, port: port);

    final orderedIps = <String>{
      if (hostIp.trim().isNotEmpty) hostIp.trim(),
      ...fallbackIps.map((e) => e.trim()).where((e) => e.isNotEmpty),
    }.toList(growable: false);

    Object? lastError;
    List<ConnectionDiagnosticEntry> lastDiag =
        const <ConnectionDiagnosticEntry>[];

    for (final candidateIp in orderedIps) {
      try {
        final client = BluffSessionClient(
          playerName: playerName,
          joinCode: joinCode,
          host: candidateIp,
          port: port,
        );
        _client = client;
        _clientSub = client.snapshots.listen((snap) {
          state = state.copyWith(snapshot: snap, diagnostics: snap.diagnostics);
        });

        await client.connect(
          timeout: orderedIps.length > 1
              ? const Duration(seconds: 4)
              : const Duration(seconds: 8),
        );
        state = state.copyWith(
          isBusy: false,
          snapshot: client.currentSnapshot,
          diagnostics: client.currentSnapshot.diagnostics,
          clearError: true,
        );
        return true;
      } on Object catch (e) {
        lastError = e;
        lastDiag = _client?.currentSnapshot.diagnostics ?? lastDiag;
        await _cleanup();
        if (e is StateError) break;
      }
    }

    final String message;
    if (lastError is TimeoutException) {
      message =
          'Could not reach host at ${orderedIps.join(", ")}:$port (timed out). '
          'Make sure both devices are on the same hotspot, VPN is OFF, and the Host IP matches the hotspot interface.';
    } else if (lastError is SocketException) {
      message =
          'Host unreachable at ${orderedIps.join(", ")}:$port (${lastError.message}). '
          'Check the Host IP, turn off any VPN, and verify hotspot connection.';
    } else if (lastError is StateError) {
      message = lastError.message;
    } else {
      message = 'Failed to join session: $lastError';
    }

    state = SessionUiState(
      isHost: false,
      isBusy: false,
      diagnostics: lastDiag,
      localError: message,
    );
    return false;
  }

  /// Attempts to reconnect using the stored `playerId` & `reconnectToken`.
  Future<void> reconnect() async {
    final client = _client;
    if (client == null) return;
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await client.connect(timeout: const Duration(seconds: 8));
      state = state.copyWith(
        isBusy: false,
        snapshot: client.currentSnapshot,
        clearError: true,
      );
    } on Object catch (e) {
      state = state.copyWith(isBusy: false, localError: 'Reconnect failed: $e');
    }
  }

  /// Broadcasts updated game configuration (Host only).
  void updateConfig(BluffSessionConfig config) {
    _authority?.updateConfig(config);
  }

  /// Validates start eligibility from the single authoritative registry.
  StartValidationResult validateStart(BluffSessionConfig config) {
    final authority = _authority;
    if (authority == null) {
      return const StartValidationResult(
        canStart: false,
        reason: 'Only the host can start the game.',
      );
    }
    return authority.canStartGame(config: config);
  }

  /// Starts the authoritative Bluff game (Host only).
  void startGame(BluffSessionConfig config) {
    final authority = _authority;
    if (authority == null) return;
    try {
      authority.startGame(config: config);
      state = state.copyWith(clearError: true);
    } on Object catch (e) {
      state = state.copyWith(localError: '$e');
    }
  }

  /// Sends a Bluff action from the local player (Host or Joiner).
  Future<void> sendAction(BluffAction action) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.sendAction(action);
      state = state.copyWith(clearError: true);
    } on Object catch (e) {
      state = state.copyWith(localError: '$e');
    }
  }

  /// Clears any displayed error.
  void clearError() {
    _client?.clearError();
    state = state.copyWith(clearError: true);
  }

  /// Leaves the lobby or cancels hosting.
  Future<void> leaveOrCancel() async {
    await _cleanup();
    state = const SessionUiState();
  }

  Future<void> _cleanup() async {
    await _clientSub?.cancel();
    _clientSub = null;
    await _client?.leave();
    await _client?.dispose();
    _client = null;
    await _authority?.close();
    _authority = null;
  }
}
