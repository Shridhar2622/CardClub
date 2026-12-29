import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:game_engine/game_engine.dart';
import 'package:networking/src/game_transport.dart';
import 'package:networking/src/latency_metrics.dart';
import 'package:shared_models/shared_models.dart';

/// An address answered for a different room than the scanned QR.
class RoomMismatchException implements Exception {
  const RoomMismatchException();
  @override
  String toString() => 'Room changed. Scan the current QR code.';
}

/// Authoritative rejection that must not be retried automatically.
class PermanentJoinException implements Exception {
  /// Creates a definitive join/rejoin rejection.
  const PermanentJoinException(this.code, this.message);

  /// Protocol error code (e.g. `INVALID_RECONNECT`, `SESSION_MISMATCH`).
  final String code;

  /// Human-readable rejection reason.
  final String message;

  @override
  String toString() => message;
}

/// Diagnostic stages for connection & join lifecycle.
enum ConnectionStage {
  hostDiscovery,
  tcpConnect,
  webSocketHandshake,
  joinSend,
  joinAck,
  sessionRegistration,
  lobbyUpdateReceived,
}

/// Single diagnostic log entry recorded during [BluffSessionClient.connect].
class ConnectionDiagnosticEntry {
  /// Creates a diagnostic entry.
  const ConnectionDiagnosticEntry({
    required this.stage,
    required this.ok,
    required this.detail,
  });

  /// Stage name.
  final ConnectionStage stage;

  /// Whether this stage succeeded.
  final bool ok;

  /// Human/debug detail or underlying exception.
  final String detail;
}

/// Snapshot emitted by [BluffSessionClient] to update UI layers.
class BluffClientSnapshot {
  /// Creates a client snapshot.
  const BluffClientSnapshot({
    required this.connected,
    required this.sessionId,
    required this.playerId,
    required this.reconnectToken,
    required this.lobby,
    required this.config,
    required this.gameStarted,
    required this.publicView,
    required this.privateView,
    required this.gameLog,
    this.matchNumber,
    this.lastAckPlayerId,
    this.lastAckSeq,
    this.lastErrorSeq,
    this.roomClosed = false,
    this.diagnostics = const <ConnectionDiagnosticEntry>[],
    this.errorMessage,
  });

  /// Whether the transport is currently connected.
  final bool connected;

  /// Authoritative session ID.
  final String sessionId;

  /// Assigned player ID.
  final String playerId;

  /// Issued reconnect token.
  final String? reconnectToken;

  /// Latest authoritative lobby snapshot.
  final LobbySnapshot? lobby;

  /// Latest authoritative game configuration.
  final BluffSessionConfig? config;

  /// Whether the game has started.
  final bool gameStarted;

  /// Latest public table view.
  final BluffPublicView? publicView;

  /// Latest private player view (`null` for dedicated Mode 2 host).
  final BluffPlayerView? privateView;

  /// Human-readable game log.
  final List<String> gameLog;

  /// Authoritative match number (`null` before first game or on legacy hosts).
  final int? matchNumber;

  /// Player ID of the action acknowledged by the latest `state_update`.
  final String? lastAckPlayerId;

  /// Client sequence number acknowledged by the latest `state_update`.
  final int? lastAckSeq;

  /// Client sequence number echoed by the latest `error` envelope.
  final int? lastErrorSeq;

  /// Whether the host has intentionally ended the room.
  final bool roomClosed;

  /// Connection-stage diagnostic entries.
  final List<ConnectionDiagnosticEntry> diagnostics;

  /// Latest error message from authority or transport.
  final String? errorMessage;

  /// Returns a copy with updated fields.
  BluffClientSnapshot copyWith({
    bool? connected,
    String? sessionId,
    String? playerId,
    String? reconnectToken,
    LobbySnapshot? lobby,
    BluffSessionConfig? config,
    bool? gameStarted,
    BluffPublicView? publicView,
    BluffPlayerView? privateView,
    List<String>? gameLog,
    int? matchNumber,
    String? lastAckPlayerId,
    int? lastAckSeq,
    int? lastErrorSeq,
    bool clearAck = false,
    bool? roomClosed,
    List<ConnectionDiagnosticEntry>? diagnostics,
    String? errorMessage,
    bool clearPublicView = false,
    bool clearPrivateView = false,
    bool clearError = false,
  }) {
    return BluffClientSnapshot(
      connected: connected ?? this.connected,
      sessionId: sessionId ?? this.sessionId,
      playerId: playerId ?? this.playerId,
      reconnectToken: reconnectToken ?? this.reconnectToken,
      lobby: lobby ?? this.lobby,
      config: config ?? this.config,
      gameStarted: gameStarted ?? this.gameStarted,
      publicView: clearPublicView ? null : publicView ?? this.publicView,
      privateView: clearPrivateView ? null : privateView ?? this.privateView,
      gameLog: gameLog ?? this.gameLog,
      matchNumber: matchNumber ?? this.matchNumber,
      lastAckPlayerId:
          clearAck ? null : (lastAckPlayerId ?? this.lastAckPlayerId),
      lastAckSeq: clearAck ? null : (lastAckSeq ?? this.lastAckSeq),
      lastErrorSeq: clearError ? null : (lastErrorSeq ?? this.lastErrorSeq),
      roomClosed: roomClosed ?? this.roomClosed,
      diagnostics: diagnostics ?? this.diagnostics,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Transport-agnostic client for joining a session, syncing lobby/config,
/// and dispatching Bluff actions.
class BluffSessionClient {
  /// Creates a session client.
  BluffSessionClient({
    required this.playerName,
    required this.joinCode,
    this.host,
    this.port = 8765,
    this.isHost = false,
    LatencySink? latencySink,
  }) : _latencySink = latencySink;

  /// Player display name.
  final String playerName;

  /// 4-digit join code.
  final String joinCode;

  /// Host IP (for remote WebSocket connections).
  final String? host;

  /// Host port.
  final int port;

  /// Whether this client represents the session host.
  final bool isHost;

  final LatencySink? _latencySink;
  GameTransport? _transport;
  int _attempt = 0;
  Completer<String?>? _joining;
  StreamSubscription<ProtocolEnvelope>? _incomingSub;
  StreamSubscription<bool>? _connSub;
  final Map<int, ({String actionType, Stopwatch clock, int? matchNumber})>
      _pendingActions =
      <int, ({String actionType, Stopwatch clock, int? matchNumber})>{};
  final Map<String,
          ({Completer<int?> completer, Stopwatch clock, int? matchNumber})>
      _pendingPings = <String,
          ({Completer<int?> completer, Stopwatch clock, int? matchNumber})>{};
  final ListQueue<int?> _incomingByteQueue = ListQueue<int?>();
  int _pingCounter = 0;

  int _clientSeq = 0;
  int _lastLobbyVersion = 0;
  int _lastConfigVersion = 0;
  int _lastStateVersion = 0;

  BluffClientSnapshot _snapshot = const BluffClientSnapshot(
    connected: false,
    sessionId: '',
    playerId: '',
    reconnectToken: null,
    lobby: null,
    config: null,
    gameStarted: false,
    publicView: null,
    privateView: null,
    gameLog: <String>[],
  );

  final StreamController<BluffClientSnapshot> _snapshotController =
      StreamController<BluffClientSnapshot>.broadcast();

  /// Stream of updated client snapshots.
  Stream<BluffClientSnapshot> get snapshots => _snapshotController.stream;

  /// Latest client snapshot.
  BluffClientSnapshot get currentSnapshot => _snapshot;

  void _emit(BluffClientSnapshot next) {
    _snapshot = next;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(next);
    }
  }

  /// Connects over [transport] (or opens a [WebSocketTransport] to [host]:[port])
  /// and completes once `joined` is confirmed.
  Future<void> connect({
    GameTransport? transport,
    String? expectedSessionId,
    String? playerId,
    String? reconnectToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final attempt = ++_attempt;
    final clock = Stopwatch()..start();
    final expected = expectedSessionId ?? _snapshot.sessionId;
    await _detachTransport();
    if (attempt != _attempt || _snapshotController.isClosed) {
      await transport?.close();
      throw StateError('Join cancelled.');
    }

    if (playerId != null || reconnectToken != null) {
      _snapshot = _snapshot.copyWith(
        playerId: playerId ?? _snapshot.playerId,
        reconnectToken: reconnectToken ?? _snapshot.reconnectToken,
      );
    }

    final diag = <ConnectionDiagnosticEntry>[];
    void recordDiag(ConnectionStage stage, bool ok, String detail) {
      diag.add(ConnectionDiagnosticEntry(stage: stage, ok: ok, detail: detail));
      _emit(_snapshot.copyWith(diagnostics: List.unmodifiable(diag)));
    }

    final GameTransport resolvedTransport;
    if (transport != null) {
      recordDiag(
        ConnectionStage.hostDiscovery,
        true,
        'Using LoopbackTransport (in-memory)',
      );
      resolvedTransport = transport;
    } else {
      final targetHost = host ?? '';
      recordDiag(
        ConnectionStage.hostDiscovery,
        targetHost.isNotEmpty,
        'Target ws://$targetHost:$port',
      );

      try {
        resolvedTransport = await WebSocketTransport.connect(
          host: targetHost,
          port: port,
          timeout: timeout,
        );
        // A successful upgrade confirms TCP without a second connection.
        recordDiag(
          ConnectionStage.tcpConnect,
          true,
          'TCP reachable at $targetHost:$port',
        );
        recordDiag(
          ConnectionStage.webSocketHandshake,
          true,
          'WebSocket upgraded at ws://$targetHost:$port',
        );
      } on SocketException catch (e) {
        recordDiag(ConnectionStage.tcpConnect, false, 'TCP connect failed: $e');
        rethrow;
      } on Object catch (e) {
        recordDiag(
          ConnectionStage.webSocketHandshake,
          false,
          'WebSocket handshake failed: $e',
        );
        rethrow;
      }
    }
    if (attempt != _attempt) {
      await resolvedTransport.close();
      throw StateError('Join cancelled.');
    }
    _transport = resolvedTransport;
    if (resolvedTransport is WebSocketTransport) {
      resolvedTransport.onIncomingBytes = (bytes) {
        _incomingByteQueue.addLast(
          (_latencySink?.enabled ?? false) ? bytes : null,
        );
      };
    }

    final ready = _joining = Completer<String?>();
    var joined = false;
    var isRejoin = false;
    var receivedLobby = false;
    var receivedState = false;
    var wrongRoom = false;
    PermanentJoinException? definitiveError;

    _incomingSub = resolvedTransport.incoming.listen((envelope) {
      final int? frameBytes = (resolvedTransport is WebSocketTransport &&
              _incomingByteQueue.isNotEmpty)
          ? _incomingByteQueue.removeFirst()
          : null;
      if (wrongRoom || attempt != _attempt) return;
      if (expected.isNotEmpty && envelope.sessionId != expected) {
        wrongRoom = true;
        if (!ready.isCompleted) ready.complete('Room changed.');
        return;
      }
      switch (envelope.type) {
        case 'joined':
          recordDiag(
            ConnectionStage.joinAck,
            true,
            'Received joined (playerId=${envelope.playerId})',
          );
          _emit(
            _snapshot.copyWith(
              sessionId: envelope.sessionId,
              playerId: envelope.playerId,
              reconnectToken: envelope.payload['reconnectToken'] as String?,
              clearError: true,
            ),
          );
          recordDiag(
            ConnectionStage.sessionRegistration,
            true,
            'Registered sessionId=${envelope.sessionId}, playerId=${envelope.playerId}',
          );
          joined = true;
          isRejoin = envelope.payload['rejoined'] == true;
          if (receivedLobby &&
              (!(isRejoin && (_snapshot.lobby?.gameStarted ?? false)) ||
                  receivedState) &&
              !ready.isCompleted) {
            _emit(_snapshot.copyWith(connected: true));
            ready.complete();
          }
        case 'lobby_update':
          final lobby = LobbySnapshot.fromJson(
            envelope.payload,
            sessionId: envelope.sessionId,
          );
          if (lobby.version > _lastLobbyVersion) {
            _lastLobbyVersion = lobby.version;
            final returnedToLobby = !lobby.gameStarted &&
                (_snapshot.gameStarted ||
                    _snapshot.publicView != null ||
                    _snapshot.privateView != null);
            if (returnedToLobby) {
              _pendingActions.clear();
            }
            _emit(
              _snapshot.copyWith(
                lobby: lobby,
                gameStarted: lobby.gameStarted,
                clearPublicView: returnedToLobby,
                clearPrivateView: returnedToLobby,
                gameLog: returnedToLobby ? const <String>[] : null,
                clearAck: returnedToLobby,
                clearError: returnedToLobby,
              ),
            );
            recordDiag(
              ConnectionStage.lobbyUpdateReceived,
              true,
              'Lobby v${lobby.version}: ${lobby.players.length} player(s)',
            );
            receivedLobby = true;
            if (joined &&
                (!(isRejoin && lobby.gameStarted) || receivedState) &&
                !ready.isCompleted) {
              _emit(_snapshot.copyWith(connected: true));
              ready.complete();
            }
          }
        case 'return_to_lobby':
          _pendingActions.clear();
          _emit(
            _snapshot.copyWith(
              gameStarted: false,
              clearPublicView: true,
              clearPrivateView: true,
              gameLog: const <String>[],
              clearAck: true,
              clearError: true,
            ),
          );
        case 'room_closed':
          _pendingActions.clear();
          final msg =
              envelope.payload['message'] as String? ?? 'Host ended the room.';
          _emit(
            _snapshot.copyWith(
              connected: false,
              roomClosed: true,
              errorMessage: msg,
            ),
          );
          if (!ready.isCompleted) {
            definitiveError = PermanentJoinException('ROOM_CLOSED', msg);
            ready.complete(msg);
          }
          unawaited(disconnect());
        case 'config_update':
          final config = BluffSessionConfig.fromJson(envelope.payload);
          if (config.version > _lastConfigVersion) {
            _lastConfigVersion = config.version;
            _emit(_snapshot.copyWith(config: config));
          }
        case 'start_game':
          _emit(_snapshot.copyWith(gameStarted: true));
        case 'state_update':
          final incomingMatch =
              (envelope.payload['matchNumber'] as num?)?.toInt();
          final currentMatch = _snapshot.matchNumber;
          if (incomingMatch != null &&
              currentMatch != null &&
              incomingMatch < currentMatch) {
            break;
          }
          // Ignore stale state_update when the room is in lobby phase.
          if (!_snapshot.gameStarted &&
              !(currentMatch == null &&
                  envelope.payload['gameStarted'] == true) &&
              !(incomingMatch != null &&
                  currentMatch != null &&
                  incomingMatch > currentMatch)) {
            break;
          }
          final sink = (_latencySink?.enabled ?? false) ? _latencySink : null;
          if (incomingMatch != null && incomingMatch != currentMatch) {
            if (currentMatch != null) {
              _pendingActions.clear();
              for (final entry in _pendingPings.values) {
                if (!entry.completer.isCompleted) {
                  entry.completer.complete(null);
                }
              }
              _pendingPings.clear();
            }
            sink?.onMatchContext(
              sessionId: _snapshot.sessionId,
              isHost: isHost,
              matchNumber: incomingMatch,
            );
          } else {
            sink?.onMatchContext(
              sessionId: _snapshot.sessionId,
              isHost: isHost,
              matchNumber: incomingMatch ?? currentMatch,
            );
          }
          final ackPlayerId = envelope.payload['ackPlayerId'] as String?;
          final ackSeq = (envelope.payload['ackSeq'] as num?)?.toInt();
          if (sink != null &&
              ackSeq != null &&
              ackPlayerId == _snapshot.playerId) {
            final pending = _pendingActions.remove(ackSeq);
            if (pending != null &&
                pending.matchNumber == (incomingMatch ?? currentMatch)) {
              pending.clock.stop();
              sink.recordActionConfirmedUs(
                pending.actionType,
                pending.clock.elapsedMicroseconds,
                stateVersion: (envelope.payload['version'] as num?)?.toInt(),
              );
            }
          }
          final version = (envelope.payload['version'] as num?)?.toInt() ?? 0;
          if (version > _lastStateVersion ||
              (incomingMatch != null &&
                  currentMatch != null &&
                  incomingMatch > currentMatch)) {
            _lastStateVersion = version;
            final Stopwatch? decodeWatch =
                sink != null ? (Stopwatch()..start()) : null;
            final rawPublic =
                envelope.payload['publicView'] as Map<String, dynamic>?;
            final rawPrivate =
                envelope.payload['privateView'] as Map<String, dynamic>?;
            final rawLog = envelope.payload['gameLog'] as List<dynamic>? ??
                const <dynamic>[];
            final table =
                rawPublic == null ? null : BluffPublicView.fromJson(rawPublic);
            final privateView = rawPrivate != null
                ? BluffPlayerView.fromJson(rawPrivate, table: table)
                : null;
            if (decodeWatch != null &&
                resolvedTransport is WebSocketTransport) {
              decodeWatch.stop();
              sink!.recordGuestDecodeUs(
                decodeWatch.elapsedMicroseconds,
                payloadBytes: frameBytes,
              );
            }
            _emit(
              _snapshot.copyWith(
                gameStarted: true,
                matchNumber: incomingMatch ?? currentMatch,
                lastAckPlayerId: ackPlayerId,
                lastAckSeq: ackSeq,
                clearAck: ackPlayerId == null && ackSeq == null,
                publicView: table,
                clearPrivateView: rawPrivate == null,
                privateView: privateView,
                gameLog: rawLog.cast<String>(),
                clearError: true,
              ),
            );
          }
          receivedState = true;
          if (joined && receivedLobby && !ready.isCompleted) {
            _emit(_snapshot.copyWith(connected: true));
            ready.complete();
          }
        case 'pong':
          final pingId = envelope.payload['pingId'] as String?;
          if (pingId != null) {
            final pending = _pendingPings.remove(pingId);
            if (pending != null) {
              pending.clock.stop();
              final rttUs = pending.clock.elapsedMicroseconds;
              if ((_latencySink?.enabled ?? false) &&
                  pending.matchNumber == _snapshot.matchNumber) {
                _latencySink!.recordAppPingRttUs(rttUs);
              }
              if (!pending.completer.isCompleted) {
                pending.completer.complete(rttUs);
              }
            }
          }
        case 'error':
          _pendingActions.remove(envelope.seq);
          final code = envelope.payload['code'] as String?;
          final message =
              envelope.payload['message'] as String? ?? 'Action rejected.';
          _emit(
            _snapshot.copyWith(
              errorMessage: message,
              lastErrorSeq: envelope.seq,
            ),
          );
          if (!ready.isCompleted) {
            recordDiag(ConnectionStage.joinAck, false, 'Rejected: $message');
            if (code == 'INVALID_RECONNECT' ||
                code == 'SESSION_MISMATCH' ||
                code == 'INVALID_JOIN_CODE' ||
                code == 'GAME_ALREADY_STARTED') {
              definitiveError = PermanentJoinException(code!, message);
            }
            ready.complete(message);
          }
      }
    });

    _connSub = resolvedTransport.connectionChanges.listen((isConn) {
      _emit(_snapshot.copyWith(connected: isConn));
      if (!isConn && !ready.isCompleted) {
        ready.complete('Disconnected before joining session.');
      }
    });

    _clientSeq++;
    try {
      await resolvedTransport.send(
        ProtocolEnvelope(
          type: 'join',
          seq: _clientSeq,
          sessionId: expected,
          playerId: _snapshot.playerId,
          payload: <String, dynamic>{
            'playerName': playerName,
            'joinCode': joinCode,
            'singlePublicView': true,
            if (_snapshot.reconnectToken != null)
              'reconnectToken': _snapshot.reconnectToken,
          },
        ),
      );
      recordDiag(
        ConnectionStage.joinSend,
        true,
        'Sent join envelope (seq=$_clientSeq)',
      );
    } on Object catch (e) {
      recordDiag(ConnectionStage.joinSend, false, 'Send join failed: $e');
      rethrow;
    }

    final String? failure;
    try {
      failure = await ready.future.timeout(timeout - clock.elapsed);
    } on TimeoutException {
      await _detachTransport();
      rethrow;
    }
    if (wrongRoom) {
      await disconnect();
      throw const RoomMismatchException();
    }
    if (definitiveError != null) {
      await disconnect();
      throw definitiveError!;
    }
    if (failure != null) {
      await _detachTransport();
      throw StateError(failure);
    }
    if (attempt != _attempt) throw StateError('Join cancelled.');
  }

  /// Change only the seat bound to this transport.
  Future<void> rename(String name) async {
    final t = _transport;
    if (t == null || !t.isConnected) throw StateError('Not connected to host.');
    await t.send(ProtocolEnvelope(
        type: 'rename',
        seq: ++_clientSeq,
        sessionId: _snapshot.sessionId,
        playerId: _snapshot.playerId,
        payload: {'name': name}));
  }

  /// Sends a Bluff [action] to the authority.
  ///
  /// [onAssignedSeq] is invoked synchronously with the assigned client action
  /// sequence number before transport dispatch so callers (including fast
  /// loopback hosts) can register pending identity without races.
  Future<void> sendAction(
    BluffAction action, {
    void Function(int seq)? onAssignedSeq,
  }) async {
    final t = _transport;
    if (t == null || !t.isConnected || !_snapshot.connected) {
      throw StateError('Not connected to host.');
    }

    _clientSeq++;
    final seq = _clientSeq;
    onAssignedSeq?.call(seq);
    final actionType = switch (action) {
      PlayCardsAction() => 'play_cards',
      PassAction() => 'pass',
      ChallengeAction() => 'challenge',
    };
    final payload = switch (action) {
      PlayCardsAction(:final cardIds, :final declaredRank) => <String, dynamic>{
          if (_snapshot.matchNumber != null)
            'matchNumber': _snapshot.matchNumber,
          'actionType': actionType,
          'cardIds': cardIds,
          if (declaredRank != null) 'declaredRank': declaredRank.name,
        },
      PassAction() => <String, dynamic>{
          if (_snapshot.matchNumber != null)
            'matchNumber': _snapshot.matchNumber,
          'actionType': actionType,
        },
      ChallengeAction() => <String, dynamic>{
          if (_snapshot.matchNumber != null)
            'matchNumber': _snapshot.matchNumber,
          'actionType': actionType,
        },
    };

    final envelope = ProtocolEnvelope(
      type: 'action',
      seq: _clientSeq,
      sessionId: _snapshot.sessionId,
      playerId: _snapshot.playerId,
      payload: payload,
    );

    final sink = (_latencySink?.enabled ?? false) ? _latencySink : null;
    if (sink != null) {
      _pendingActions.removeWhere(
        (_, entry) => entry.clock.elapsed.inSeconds >= 10,
      );
      _pendingActions[_clientSeq] = (
        actionType: actionType,
        clock: Stopwatch()..start(),
        matchNumber: _snapshot.matchNumber,
      );
      if (t is WebSocketTransport) {
        t.onOutgoingBytes = (bytes) {
          sink.recordOutgoingActionBytes(actionType, bytes);
          t.onOutgoingBytes = null;
        };
      }
    }

    await t.send(envelope);
  }

  /// Sends a lightweight application-level `ping` and returns RTT in
  /// microseconds, or `null` if disconnected or timed out.
  Future<int?> sendPing({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final t = _transport;
    if (t == null || !t.isConnected) return null;
    final pingId = 'p_${++_pingCounter}';
    final completer = Completer<int?>();
    final sentMatch = _snapshot.matchNumber;
    _pendingPings[pingId] = (
      completer: completer,
      clock: Stopwatch()..start(),
      matchNumber: sentMatch,
    );
    try {
      await t.send(
        ProtocolEnvelope(
          type: 'ping',
          seq: _clientSeq,
          sessionId: _snapshot.sessionId,
          playerId: _snapshot.playerId,
          payload: <String, dynamic>{'pingId': pingId},
        ),
      );
      return await completer.future.timeout(timeout, onTimeout: () {
        _pendingPings.remove(pingId);
        if ((_latencySink?.enabled ?? false) &&
            sentMatch == _snapshot.matchNumber) {
          _latencySink!.recordPingTimeout();
        }
        return null;
      });
    } on Object {
      _pendingPings.remove(pingId);
      return null;
    }
  }

  /// Sends a voluntary `leave` notification and closes the transport.
  Future<void> leave() async {
    final t = _transport;
    if (t != null && t.isConnected) {
      _clientSeq++;
      try {
        await t.send(
          ProtocolEnvelope(
            type: 'leave',
            seq: _clientSeq,
            sessionId: _snapshot.sessionId,
            playerId: _snapshot.playerId,
          ),
        );
      } on Object {
        // Ignore send errors while leaving.
      }
    }
    await disconnect();
  }

  /// Disconnects transport while preserving [playerId] and [reconnectToken].
  Future<void> disconnect() async {
    _attempt++;
    await _detachTransport();
    _emit(_snapshot.copyWith(connected: false));
  }

  /// Clears any displayed error message.
  void clearError() {
    _emit(_snapshot.copyWith(clearError: true));
  }

  Future<void> _detachTransport() async {
    _pendingActions.clear();
    _incomingByteQueue.clear();
    for (final entry in _pendingPings.values) {
      if (!entry.completer.isCompleted) entry.completer.complete(null);
    }
    _pendingPings.clear();
    final joining = _joining;
    _joining = null;
    if (joining != null && !joining.isCompleted) {
      joining.complete('Join cancelled.');
    }
    final incoming = _incomingSub?.cancel();
    final connection = _connSub?.cancel();
    final transport = _transport;
    _incomingSub = null;
    _connSub = null;
    _transport = null;
    await incoming;
    await connection;
    await transport?.close();
  }

  /// Disposes all resources.
  Future<void> dispose() async {
    _attempt++;
    await _detachTransport();
    await _snapshotController.close();
  }
}
