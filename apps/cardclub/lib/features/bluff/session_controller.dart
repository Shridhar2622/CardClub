import 'dart:async';
import 'dart:io';

import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
    this.port = defaultRoomPort,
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

  /// Keep a manual choice only while the interface still exists.
  SessionUiState withHostIps(List<LocalIpCandidate> ips) {
    ips = ips
        .where(
          (c) =>
              isLanAddress(c.ip) &&
              !c.isLoopback &&
              !c.isLinkLocal &&
              c.category != 'cellular' &&
              c.category != 'vpn',
        )
        .toList();
    if (ips.length == hostIps.length &&
        ips.indexed.every((entry) {
          final (i, candidate) = entry;
          final old = hostIps[i];
          return old.ip == candidate.ip &&
              old.interfaceName == candidate.interfaceName &&
              old.category == candidate.category;
        })) {
      return this;
    }
    final selected =
        ips.where((c) => c.ip == selectedHostIp).firstOrNull ??
        ips.where((c) => c.category == 'hotspot_wifi').firstOrNull ??
        ips.firstOrNull;
    return copyWith(
      hostIps: ips,
      selectedHostIp: selected?.ip,
      clearHostIp: selected == null,
    );
  }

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
    bool clearHostIp = false,
  }) {
    return SessionUiState(
      isHost: isHost ?? this.isHost,
      isBusy: isBusy ?? this.isBusy,
      hostIps: hostIps ?? this.hostIps,
      selectedHostIp: clearHostIp
          ? null
          : selectedHostIp ?? this.selectedHostIp,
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
  // Only the action row listens. A successful socket write is not acceptance.
  final _pending = ValueNotifier<BluffAction?>(null);
  ValueListenable<BluffAction?> get pendingMove => _pending;
  Timer? _moveTimeout;

  void _finishMove() {
    _moveTimeout?.cancel();
    _moveTimeout = null;
    _pending.value = null;
  }

  void _receive(BluffSessionClient client, BluffClientSnapshot snap) {
    if (!identical(client, _client)) return;
    final changed = !identical(state.snapshot?.publicView, snap.publicView);
    if (changed || !snap.connected || snap.errorMessage != null) {
      _finishMove();
    }
    state = state.copyWith(
      snapshot: snap,
      diagnostics: snap.diagnostics,
      clearError: changed,
    );
  }

  BluffSessionAuthority? _authority;
  BluffSessionClient? _client;
  StreamSubscription<BluffClientSnapshot>? _clientSub;
  int _generation = 0;
  int _ipScan = 0;
  RawDatagramSocket? _advert;
  RoomSearch? _search;

  Future<bool> rename(String name) async {
    final client = _client;
    if (client == null || !client.currentSnapshot.connected) return false;
    bool confirmed(BluffClientSnapshot s) =>
        s.lobby?.players.any(
          (p) => p.playerId == s.playerId && p.name == name,
        ) ==
        true;
    if (confirmed(client.currentSnapshot)) return true;
    try {
      await client.rename(name);
      if (!confirmed(client.currentSnapshot)) {
        await client.snapshots
            .firstWhere(confirmed)
            .timeout(const Duration(seconds: 3));
      }
      return identical(client, _client);
    } on Object {
      return false;
    }
  }

  Future<List<String>> _destinations() async {
    final gateway = await discoverHotspotGatewayIp();
    final targets = <String>[
      if (gateway != null && isLanAddress(gateway)) gateway,
    ];
    try {
      final broadcasts = await const MethodChannel('cardclub/profile')
          .invokeListMethod<String>('broadcasts');
      targets.addAll((broadcasts ?? <String>[]).where(isLanAddress));
    } on Object {
      // The limited broadcast still works when interface details are unavailable.
    }
    return targets;
  }

  @override
  SessionUiState build() {
    ref.onDispose(() {
      _generation++;
      unawaited(_cleanup());
      _pending.dispose();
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
          port: defaultRoomPort,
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
      final advert = await advertiseRoom(
        sessionId: authority.sessionId,
        code: authority.joinCode,
        port: authority.port,
      );
      if (generation != _generation) {
        advert?.close();
        return;
      }
      _advert = advert;

      final pair = LoopbackTransportPair.create();
      authority.attachHostLoopback(pair.serverSide);

      final client = BluffSessionClient(
        playerName: hostName,
        joinCode: authority.joinCode,
      );
      _client = client;
      _clientSub = client.snapshots.listen((snap) => _receive(client, snap));

      await client.connect(
        transport: pair.clientSide,
        playerId: BluffSessionAuthority.hostPlayerId,
        reconnectToken: authority.hostReconnectToken,
      );
      if (generation != _generation) return;

      state = SessionUiState(
        isHost: true,
        isBusy: false,
        boundAddress: authority.boundAddress,
        port: authority.port,
        snapshot: client.currentSnapshot,
        diagnostics: client.currentSnapshot.diagnostics,
      ).withHostIps(ips);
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
    if (!state.isHost || state.isBusy || state.snapshot?.gameStarted == true) {
      return;
    }
    final generation = _generation;
    final scan = ++_ipScan;
    final ips = await discoverLocalIpCandidates();
    if (scan != _ipScan ||
        generation != _generation ||
        state.snapshot?.gameStarted == true) {
      return;
    }
    final next = state.withHostIps(ips);
    if (!identical(next, state)) state = next;
  }

  /// Connects to a remote host over WebSocket, optionally trying multiple
  /// [fallbackIps] (e.g. QR candidate list + hotspot gateway IP) if the primary
  /// [hostIp] is unreachable.
  Future<bool> joinRemote({
    String? expectedSessionId,
    bool useGateway = false,
    required String playerName,
    required String hostIp,
    required String joinCode,
    int port = defaultRoomPort,
    List<String> fallbackIps = const <String>[],
  }) async {
    final generation = ++_generation;
    await _cleanup();
    if (generation != _generation) return false;
    state = SessionUiState(isHost: false, isBusy: true, port: port);

    if (hostIp.isEmpty) {
      final search = _search = RoomSearch();
      final destinations = await _destinations().timeout(
        const Duration(milliseconds: 600),
        onTimeout: () => <String>[],
      );
      if (generation != _generation) return false;
      final rooms = await search.find(
        joinCode,
        destinations: destinations,
        expectedSessionId: expectedSessionId,
      );
      if (generation != _generation) return false;
      _search = null;
      final distinct = rooms.map((room) => room.sessionId).toSet();
      if (distinct.length != 1) {
        state = state.copyWith(
          isBusy: false,
          localError: distinct.length > 1
              ? 'Two rooms share this code. Scan the host’s QR to choose.'
              : search.wrongCode
              ? 'Room code does not match. Check the four digits or scan the QR.'
              : 'Room not found. Connect to the same Wi-Fi or hotspot and scan the host’s QR.',
        );
        return false;
      }
      final room = rooms.first;
      expectedSessionId = room.sessionId;
      port = room.port;
      hostIp = room.ip;
      fallbackIps = rooms
          .skip(1)
          .where((other) => other.port == port)
          .map((other) => other.ip)
          .toList();
    }
    final orderedIps = <String>{
      for (final raw in [hostIp, ...fallbackIps])
        if (InternetAddress.tryParse(raw.trim())?.type ==
            InternetAddressType.IPv4)
          raw.trim(),
    }.toList();
    if (orderedIps.isEmpty) {
      state = state.copyWith(
        isBusy: false,
        localError: 'Enter a valid host IPv4 address.',
      );
      return false;
    }
    const budget = Duration(seconds: 8);
    final clock = Stopwatch()..start();
    final gateway = useGateway
        ? discoverHotspotGatewayIp().timeout(
            const Duration(milliseconds: 500),
            onTimeout: () => null,
          )
        : null;
    var wrongRoom = false;

    Object? lastError;
    List<ConnectionDiagnosticEntry> lastDiag =
        const <ConnectionDiagnosticEntry>[];

    for (var i = 0; i < orderedIps.length; i++) {
      final remaining = budget - clock.elapsed;
      if (remaining <= Duration.zero) {
        lastError = TimeoutException('Join deadline reached');
        break;
      }
      final candidateIp = orderedIps[i];
      final hasFallback =
          i + 1 < orderedIps.length || (i == 0 && gateway != null);
      const probeLimit = Duration(seconds: 2);
      try {
        final client = BluffSessionClient(
          playerName: playerName,
          joinCode: joinCode,
          host: candidateIp,
          port: port,
        );
        _client = client;
        _clientSub = client.snapshots.listen((snap) => _receive(client, snap));

        await client.connect(
          expectedSessionId: expectedSessionId,
          timeout: hasFallback && remaining > probeLimit
              ? probeLimit
              : remaining,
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
        if (e is RoomMismatchException) wrongRoom = true;
        if (i == 0 && gateway != null) {
          final ip = await gateway;
          if (generation != _generation) return false;
          if (ip != null && !orderedIps.contains(ip)) orderedIps.add(ip);
        }
      }
    }

    final String message;
    if (wrongRoom && lastError is! StateError) {
      message = const RoomMismatchException().toString();
    } else if (lastError is StateError) {
      message = lastError.message;
    } else {
      message = 'Could not reach the host. Check that both phones are on the same Wi-Fi or hotspot. Try scanning a fresh QR or switch to the host’s hotspot.';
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
      _advert?.close();
      _advert = null;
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
    if (client == null ||
        _pending.value != null ||
        !client.currentSnapshot.connected) {
      return;
    }
    if (state.localError != null) state = state.copyWith(clearError: true);
    _pending.value = action;
    _moveTimeout = Timer(const Duration(seconds: 8), () {
      _finishMove();
      state = state.copyWith(
        localError: 'No confirmation yet. Check the table before trying again.',
      );
    });
    try {
      await client.sendAction(action);
    } on Object catch (e) {
      if (!identical(client, _client) || !identical(_pending.value, action)) {
        return;
      }
      _finishMove();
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
    _finishMove();
    // Detach synchronously so a newer room cannot be closed by an older exit.
    _search?.cancel();
    _search = null;
    _advert?.close();
    _advert = null;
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
