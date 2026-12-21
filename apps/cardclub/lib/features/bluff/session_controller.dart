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
  int _generation = 0;

  @override
  SessionUiState build() {
    ref.onDispose(() {
      _generation++;
      unawaited(_cleanup());
    });
    return const SessionUiState();
  }

  /// Starts hosting a new session and connects the host's own loopback client.
  Future<void> startHosting({String hostName = 'Host'}) async {
    final generation = ++_generation;
    await _cleanup();
    if (generation != _generation) return;
    state = const SessionUiState(isHost: true, isBusy: true);

    try {
      final ips = await discoverLocalIpCandidates();
      if (generation != _generation) return;
      BluffSessionAuthority authority;
      try {
        authority = await BluffSessionAuthority.start(
          port: 8765,
          hostName: hostName,
        );
      } on SocketException {
        if (generation != _generation) return;
        authority = await BluffSessionAuthority.start(
          port: 0,
          hostName: hostName,
        );
      }
      if (generation != _generation) {
        await authority.close();
        return;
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
        if (!identical(client, _client)) return;
        state = state.copyWith(snapshot: snap);
      });

      await client.connect(
        transport: pair.clientSide,
        playerId: BluffSessionAuthority.hostPlayerId,
        reconnectToken: authority.hostReconnectToken,
      );
      if (generation != _generation) return;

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
      if (generation != _generation) return;
      await _cleanup();
      if (generation != _generation) return;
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
    final generation = _generation;
    final ips = await discoverLocalIpCandidates();
    if (generation != _generation) return;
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
    final generation = ++_generation;
    await _cleanup();
    if (generation != _generation) return false;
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
          if (!identical(client, _client)) return;
          state = state.copyWith(snapshot: snap, diagnostics: snap.diagnostics);
        });

        await client.connect(
          timeout: orderedIps.length > 1
              ? const Duration(seconds: 4)
              : const Duration(seconds: 8),
        );
        if (generation != _generation) return false;
        state = state.copyWith(
          isBusy: false,
          snapshot: client.currentSnapshot,
          diagnostics: client.currentSnapshot.diagnostics,
          clearError: true,
        );
        return true;
      } on Object catch (e) {
        if (generation != _generation) return false;
        lastError = e;
        lastDiag = _client?.currentSnapshot.diagnostics ?? lastDiag;
        await _cleanup();
        if (generation != _generation) return false;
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
    if (client == null || state.isBusy) return;
    state = state.copyWith(isBusy: true, clearError: true);
    try {
      await client.connect(timeout: const Duration(seconds: 8));
      if (!identical(client, _client)) return;
      state = state.copyWith(
        isBusy: false,
        snapshot: client.currentSnapshot,
        clearError: true,
      );
    } on Object catch (e) {
      if (!identical(client, _client)) return;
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
  bool startGame(BluffSessionConfig config) {
    final authority = _authority;
    if (authority == null) return false;
    try {
      authority.startGame(config: config);
      state = state.copyWith(clearError: true);
      return true;
    } on Object catch (e) {
      state = state.copyWith(localError: '$e');
      return false;
    }
  }

  /// Sends a Bluff action from the local player (Host or Joiner).
  Future<void> sendAction(BluffAction action) async {
    final client = _client;
    if (client == null) return;
    try {
      await client.sendAction(action);
      if (!identical(client, _client)) return;
      state = state.copyWith(clearError: true);
    } on Object catch (e) {
      if (!identical(client, _client)) return;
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
    final generation = ++_generation;
    await _cleanup();
    if (generation != _generation) return;
    state = const SessionUiState();
  }

  Future<void> _cleanup() async {
    // Detach synchronously so a newer room cannot be closed by an older exit.
    final subscription = _clientSub;
    final client = _client;
    final authority = _authority;
    _clientSub = null;
    _client = null;
    _authority = null;
    await subscription?.cancel();
    try {
      await client?.leave();
    } finally {
      await client?.dispose();
      await authority?.close();
    }
  }
}
