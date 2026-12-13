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

  /// Connects to a remote host over WebSocket and waits for `joined` + `lobby_update`.
  Future<bool> joinRemote({
    required String playerName,
    required String hostIp,
    required String joinCode,
    int port = 8765,
  }) async {
    await _cleanup();
    state = SessionUiState(isHost: false, isBusy: true, port: port);

    try {
      final client = BluffSessionClient(
        playerName: playerName,
        joinCode: joinCode,
        host: hostIp,
        port: port,
      );
      _client = client;
      _clientSub = client.snapshots.listen((snap) {
        state = state.copyWith(snapshot: snap, diagnostics: snap.diagnostics);
      });

      await client.connect(timeout: const Duration(seconds: 8));
      state = state.copyWith(
        isBusy: false,
        snapshot: client.currentSnapshot,
        diagnostics: client.currentSnapshot.diagnostics,
        clearError: true,
      );
      return true;
    } on TimeoutException {
      final diag =
          _client?.currentSnapshot.diagnostics ??
          const <ConnectionDiagnosticEntry>[];
      await _cleanup();
      state = SessionUiState(
        isHost: false,
        isBusy: false,
        diagnostics: diag,
        localError:
            'Could not reach host at $hostIp:$port (timed out). Make sure both devices are on the same hotspot or Wi-Fi.',
      );
      return false;
    } on SocketException catch (e) {
      final diag =
          _client?.currentSnapshot.diagnostics ??
          const <ConnectionDiagnosticEntry>[];
      await _cleanup();
      state = SessionUiState(
        isHost: false,
        isBusy: false,
        diagnostics: diag,
        localError:
            'Host unreachable at $hostIp:$port (${e.message}). Check the Host IP and hotspot connection.',
      );
      return false;
    } on StateError catch (e) {
      final diag =
          _client?.currentSnapshot.diagnostics ??
          const <ConnectionDiagnosticEntry>[];
      await _cleanup();
      state = SessionUiState(
        isHost: false,
        isBusy: false,
        diagnostics: diag,
        localError: e.message,
      );
      return false;
    } on Object catch (e) {
      final diag =
          _client?.currentSnapshot.diagnostics ??
          const <ConnectionDiagnosticEntry>[];
      await _cleanup();
      state = SessionUiState(
        isHost: false,
        isBusy: false,
        diagnostics: diag,
        localError: 'Failed to join session: $e',
      );
      return false;
    }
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
