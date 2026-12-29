import 'dart:async';
import 'dart:io';

import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/spike/local_ip_helper.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

/// Automatic guest reconnection state.
enum ReconnectPhase {
  /// Connected, host, or not yet disconnected.
  idle,

  /// Actively attempting bounded exponential-backoff recovery.
  reconnecting,

  /// Automatic retries exhausted or definitively rejected; manual Retry/Leave offered.
  exhausted,
}

/// Live multiplayer session UI state shared across Lobby, Config, and Game.
class SessionUiState {
  /// Creates a session UI state.
  const SessionUiState({
    this.isHost = false,
    this.isBusy = false,
    this.reconnectPhase = ReconnectPhase.idle,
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

  /// Current automatic guest reconnection phase.
  final ReconnectPhase reconnectPhase;

  /// Whether automatic or manual reconnection is currently in progress.
  bool get isReconnecting => reconnectPhase == ReconnectPhase.reconnecting;

  /// Whether automatic retries were exhausted or definitively rejected.
  bool get reconnectExhausted => reconnectPhase == ReconnectPhase.exhausted;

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
    ReconnectPhase? reconnectPhase,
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
      reconnectPhase: reconnectPhase ?? this.reconnectPhase,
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
  static const List<Duration> _defaultBackoffDelays = <Duration>[
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
  ];
  static const Duration _defaultRecoveryBudget = Duration(seconds: 30);

  List<Duration> _backoffDelays = _defaultBackoffDelays;
  Duration _recoveryBudget = _defaultRecoveryBudget;

  /// Overrides backoff delays and total recovery budget in tests.
  @visibleForTesting
  void setReconnectTimingForTesting({
    List<Duration>? backoffDelays,
    Duration? recoveryBudget,
  }) {
    _backoffDelays = backoffDelays ?? _defaultBackoffDelays;
    _recoveryBudget = recoveryBudget ?? _defaultRecoveryBudget;
  }

  // Only the action row listens. A successful socket write is not acceptance.
  final _pending = ValueNotifier<BluffAction?>(null);
  ValueListenable<BluffAction?> get pendingMove => _pending;
  Timer? _moveTimeout;
  int? _pendingSeq;
  String? _pendingSessionId;
  String? _pendingPlayerId;
  int? _pendingMatchNumber;

  Timer? _reconnectTimer;
  Stopwatch? _recoveryClock;
  int _reconnectAttempt = 0;
  bool _reconnectInFlight = false;
  bool _isBackgrounded = false;
  bool _intentionalLeave = false;
  Future<GameTransport> Function()? _reconnectTransportFactory;

  void _finishMove() {
    _moveTimeout?.cancel();
    _moveTimeout = null;
    _pendingSeq = null;
    _pendingSessionId = null;
    _pendingPlayerId = null;
    _pendingMatchNumber = null;
    _pending.value = null;
  }

  void _receive(BluffSessionClient client, BluffClientSnapshot snap) {
    if (!identical(client, _client)) return;
    if (snap.sessionId.isNotEmpty) {
      latencyDiagnostics.onMatchContext(
        sessionId: snap.sessionId,
        isHost: client.isHost,
        matchNumber: snap.matchNumber,
      );
      latencyDiagnostics.updateMatchDurationMs(snap.publicView?.durationMs);
    }
    final changed = !identical(state.snapshot?.publicView, snap.publicView);
    if (changed && latencyDiagnostics.enabled) {
      latencyDiagnostics.markStateEmittedToUi();
    }
    if (_pending.value != null) {
      final sessionChanged =
          snap.sessionId != _pendingSessionId ||
          snap.playerId != _pendingPlayerId;
      final matchChanged =
          snap.matchNumber != null &&
          _pendingMatchNumber != null &&
          snap.matchNumber != _pendingMatchNumber;
      final matchEnded = snap.publicView?.winnerPlayerId != null;
      final matchingAck =
          snap.lastAckPlayerId == _pendingPlayerId &&
          snap.lastAckSeq != null &&
          snap.lastAckSeq == _pendingSeq;
      // Safe fallback for legacy hosts that omit matchNumber/ackPlayerId/ackSeq.
      final legacyStateChange =
          changed &&
          snap.matchNumber == null &&
          snap.lastAckPlayerId == null &&
          snap.lastAckSeq == null;
      final matchingError =
          snap.errorMessage != null &&
          (snap.lastErrorSeq == null || snap.lastErrorSeq == _pendingSeq);

      if (!snap.connected ||
          !snap.gameStarted ||
          snap.roomClosed ||
          sessionChanged ||
          matchChanged ||
          matchEnded ||
          matchingAck ||
          legacyStateChange ||
          matchingError) {
        _finishMove();
      }
    }
    if (snap.roomClosed) {
      _cancelReconnectLoop();
      state = state.copyWith(
        snapshot: snap,
        diagnostics: snap.diagnostics,
        reconnectPhase: ReconnectPhase.idle,
        localError: snap.errorMessage ?? 'Host ended the room.',
      );
      return;
    }
    if (snap.connected && state.reconnectPhase != ReconnectPhase.idle) {
      _cancelReconnectLoop();
      state = state.copyWith(
        snapshot: snap,
        diagnostics: snap.diagnostics,
        reconnectPhase: ReconnectPhase.idle,
        clearError: true,
      );
      return;
    }

    final shouldAutoRecover =
        !snap.connected &&
        !snap.roomClosed &&
        !state.isHost &&
        !_intentionalLeave &&
        !_reconnectInFlight &&
        state.reconnectPhase == ReconnectPhase.idle &&
        snap.sessionId.isNotEmpty &&
        snap.playerId.isNotEmpty &&
        (snap.reconnectToken?.isNotEmpty ?? false);

    state = state.copyWith(
      snapshot: snap,
      diagnostics: snap.diagnostics,
      reconnectPhase: shouldAutoRecover
          ? ReconnectPhase.reconnecting
          : state.reconnectPhase,
      clearError: changed || shouldAutoRecover,
    );

    if (shouldAutoRecover) {
      _startAutoReconnect();
    }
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
    final lifecycle = AppLifecycleListener(
      onStateChange: (appState) =>
          setAppBackgrounded(appState != AppLifecycleState.resumed),
    );
    ref.onDispose(() {
      lifecycle.dispose();
      _generation++;
      _cancelReconnectLoop();
      unawaited(_cleanup());
      _pending.dispose();
    });
    return const SessionUiState();
  }

  /// Suspends automatic reconnect retries while backgrounded and triggers an
  /// immediate recovery attempt on resume if unexpectedly disconnected.
  void setAppBackgrounded(bool backgrounded) {
    if (_isBackgrounded == backgrounded) return;
    _isBackgrounded = backgrounded;
    if (backgrounded) {
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      _recoveryClock?.stop();
      return;
    }
    final client = _client;
    if (client == null ||
        state.isHost ||
        _intentionalLeave ||
        _reconnectInFlight ||
        client.currentSnapshot.connected) {
      return;
    }
    if (state.reconnectPhase == ReconnectPhase.reconnecting) {
      (_recoveryClock ??= Stopwatch()).start();
      _reconnectTimer?.cancel();
      _reconnectTimer = null;
      unawaited(_runReconnectAttempt());
    }
  }

  void _cancelReconnectLoop() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _recoveryClock?.stop();
    _recoveryClock = null;
    _reconnectAttempt = 0;
  }

  void _startAutoReconnect() {
    if (_isBackgrounded) {
      _reconnectAttempt = 0;
      return;
    }
    _reconnectTimer?.cancel();
    _recoveryClock = Stopwatch()..start();
    _reconnectAttempt = 0;
    _reconnectTimer = Timer(
      _backoffDelays.first,
      () => unawaited(_runReconnectAttempt()),
    );
  }

  Future<void> _runReconnectAttempt() async {
    _reconnectTimer = null;
    final client = _client;
    final generation = _generation;
    if (client == null ||
        state.isHost ||
        _intentionalLeave ||
        _isBackgrounded ||
        _reconnectInFlight ||
        client.currentSnapshot.connected) {
      return;
    }
    final snap = client.currentSnapshot;
    if (snap.sessionId.isEmpty ||
        snap.playerId.isEmpty ||
        (snap.reconnectToken?.isEmpty ?? true)) {
      _cancelReconnectLoop();
      state = state.copyWith(reconnectPhase: ReconnectPhase.exhausted);
      return;
    }

    final clock = _recoveryClock ??= Stopwatch()..start();
    final remaining = _recoveryBudget - clock.elapsed;
    if (remaining <= Duration.zero) {
      _cancelReconnectLoop();
      state = state.copyWith(
        reconnectPhase: ReconnectPhase.exhausted,
        localError: 'Could not reconnect to host.',
      );
      return;
    }

    _reconnectInFlight = true;
    try {
      final attemptTimeout = remaining < const Duration(seconds: 5)
          ? remaining
          : const Duration(seconds: 5);
      final factory = _reconnectTransportFactory;
      final overrideTransport = factory != null ? await factory() : null;
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        await overrideTransport?.close();
        return;
      }
      await client.connect(
        transport: overrideTransport,
        timeout: attemptTimeout,
      );
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        return;
      }
      _cancelReconnectLoop();
      state = state.copyWith(
        isBusy: false,
        snapshot: client.currentSnapshot,
        reconnectPhase: ReconnectPhase.idle,
        clearError: true,
      );
    } on PermanentJoinException catch (e) {
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        return;
      }
      _cancelReconnectLoop();
      state = state.copyWith(
        isBusy: false,
        reconnectPhase: ReconnectPhase.exhausted,
        localError: e.message,
      );
    } on RoomMismatchException catch (e) {
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        return;
      }
      _cancelReconnectLoop();
      state = state.copyWith(
        isBusy: false,
        reconnectPhase: ReconnectPhase.exhausted,
        localError: e.toString(),
      );
    } on Object {
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        return;
      }
      _reconnectAttempt++;
      final left = _recoveryBudget - clock.elapsed;
      if (_reconnectAttempt >= _backoffDelays.length || left <= Duration.zero) {
        _cancelReconnectLoop();
        state = state.copyWith(
          isBusy: false,
          reconnectPhase: ReconnectPhase.exhausted,
          localError: 'Could not reconnect to host.',
        );
        return;
      }
      final delay = _backoffDelays[_reconnectAttempt];
      if (delay >= left) {
        _cancelReconnectLoop();
        state = state.copyWith(
          isBusy: false,
          reconnectPhase: ReconnectPhase.exhausted,
          localError: 'Could not reconnect to host.',
        );
        return;
      }
      if (!_isBackgrounded) {
        _reconnectTimer = Timer(delay, () => unawaited(_runReconnectAttempt()));
      }
    } finally {
      _reconnectInFlight = false;
    }
  }

  /// Starts hosting a new session and connects the host's own loopback client.
  Future<void> startHosting({String hostName = 'Host'}) async {
    final generation = ++_generation;
    _intentionalLeave = false;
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
          latencySink: latencyDiagnostics,
        );
      } on SocketException {
        if (generation != _generation) return;
        authority = await BluffSessionAuthority.start(
          port: 0,
          hostName: hostName,
          latencySink: latencyDiagnostics,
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
        isHost: true,
        latencySink: latencyDiagnostics,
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
    @visibleForTesting GameTransport? transport,
    @visibleForTesting
    Future<GameTransport> Function()? reconnectTransportFactory,
  }) async {
    final generation = ++_generation;
    _intentionalLeave = false;
    await _cleanup();
    if (generation != _generation) return false;
    _reconnectTransportFactory = reconnectTransportFactory;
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
          latencySink: latencyDiagnostics,
        );
        _client = client;
        _clientSub = client.snapshots.listen((snap) => _receive(client, snap));

        await client.connect(
          transport: transport,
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
        if (e is StateError || e is PermanentJoinException) break;
        if (e is RoomMismatchException) wrongRoom = true;
        if (i == 0 && gateway != null) {
          final ip = await gateway;
          if (generation != _generation) return false;
          if (ip != null && !orderedIps.contains(ip)) orderedIps.add(ip);
        }
      }
    }

    final String message;
    if (wrongRoom &&
        lastError is! StateError &&
        lastError is! PermanentJoinException) {
      message = const RoomMismatchException().toString();
    } else if (lastError is StateError) {
      message = lastError.message;
    } else if (lastError is PermanentJoinException) {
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
    final generation = _generation;
    if (client == null ||
        state.isBusy ||
        _reconnectInFlight ||
        _intentionalLeave ||
        client.currentSnapshot.connected) {
      return;
    }
    _cancelReconnectLoop();
    _reconnectInFlight = true;
    state = state.copyWith(
      isBusy: true,
      reconnectPhase: ReconnectPhase.reconnecting,
      clearError: true,
    );
    try {
      final factory = _reconnectTransportFactory;
      final overrideTransport = factory != null ? await factory() : null;
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        await overrideTransport?.close();
        return;
      }
      await client.connect(
        transport: overrideTransport,
        timeout: const Duration(seconds: 8),
      );
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        return;
      }
      state = state.copyWith(
        isBusy: false,
        snapshot: client.currentSnapshot,
        reconnectPhase: ReconnectPhase.idle,
        clearError: true,
      );
    } on Object catch (e) {
      if (generation != _generation ||
          !identical(client, _client) ||
          _intentionalLeave) {
        return;
      }
      state = state.copyWith(
        isBusy: false,
        reconnectPhase: ReconnectPhase.exhausted,
        localError: 'Reconnect failed: $e',
      );
    } finally {
      _reconnectInFlight = false;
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
    int? assignedSeq;
    try {
      await client.sendAction(
        action,
        onAssignedSeq: (seq) {
          assignedSeq = seq;
          final snap = client.currentSnapshot;
          _pendingSeq = seq;
          _pendingSessionId = snap.sessionId;
          _pendingPlayerId = snap.playerId;
          _pendingMatchNumber = snap.matchNumber;
          _pending.value = action;
          _moveTimeout = Timer(const Duration(seconds: 8), () {
            if (!identical(client, _client) || _pendingSeq != seq) return;
            _finishMove();
            latencyDiagnostics.recordActionTimeout();
            state = state.copyWith(
              localError:
                  'No confirmation yet. Check the table before trying again.',
            );
          });
        },
      );
    } on Object catch (e) {
      if (!identical(client, _client) ||
          assignedSeq == null ||
          _pendingSeq != assignedSeq) {
        return;
      }
      _finishMove();
      state = state.copyWith(localError: '$e');
    }
  }

  /// Runs [count] sequential application-level ping probes when diagnostics
  /// are enabled.
  Future<void> runPingProbe({int count = 20}) async {
    final client = _client;
    if (client == null || !latencyDiagnostics.enabled) return;
    for (var i = 0; i < count; i++) {
      if (!identical(client, _client) || !latencyDiagnostics.enabled) break;
      await client.sendPing();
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
    _intentionalLeave = true;
    await _cleanup();
    if (generation != _generation) return;
    state = const SessionUiState();
  }

  /// Returns the authoritative room to the lobby between matches (Host only).
  void returnToLobby() {
    _finishMove();
    _authority?.returnToLobby();
  }

  /// Gracefully notifies guests and closes the hosted room (Host only).
  Future<void> endRoom() async {
    final generation = ++_generation;
    _intentionalLeave = true;
    _finishMove();
    _cancelReconnectLoop();
    final authority = _authority;
    _authority = null;
    await authority?.endRoom();
    await _cleanup();
    if (generation != _generation) return;
    state = const SessionUiState();
  }

  Future<void> _cleanup() async {
    _finishMove();
    _cancelReconnectLoop();
    _reconnectInFlight = false;
    _reconnectTransportFactory = null;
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
