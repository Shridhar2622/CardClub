import 'dart:async';
import 'dart:io';

import 'package:game_engine/game_engine.dart';
import 'package:networking/src/game_transport.dart';
import 'package:shared_models/shared_models.dart';

/// An address answered for a different room than the scanned QR.
class RoomMismatchException implements Exception {
  const RoomMismatchException();
  @override
  String toString() => 'Room changed. Scan the current QR code.';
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
    List<ConnectionDiagnosticEntry>? diagnostics,
    String? errorMessage,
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
      publicView: publicView ?? this.publicView,
      privateView: clearPrivateView ? null : privateView ?? this.privateView,
      gameLog: gameLog ?? this.gameLog,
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
  });

  /// Player display name.
  final String playerName;

  /// 4-digit join code.
  final String joinCode;

  /// Host IP (for remote WebSocket connections).
  final String? host;

  /// Host port.
  final int port;

  GameTransport? _transport;
  int _attempt = 0;
  Completer<String?>? _joining;
  StreamSubscription<ProtocolEnvelope>? _incomingSub;
  StreamSubscription<bool>? _connSub;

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

    final ready = _joining = Completer<String?>();
    var joined = false;
    var receivedLobby = false;
    var wrongRoom = false;

    _incomingSub = resolvedTransport.incoming.listen((envelope) {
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
              connected: true,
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
          if (receivedLobby && !ready.isCompleted) ready.complete();
        case 'lobby_update':
          final lobby = LobbySnapshot.fromJson(
            envelope.payload,
            sessionId: envelope.sessionId,
          );
          if (lobby.version > _lastLobbyVersion) {
            _lastLobbyVersion = lobby.version;
            _emit(
              _snapshot.copyWith(
                lobby: lobby,
                gameStarted: lobby.gameStarted,
              ),
            );
            recordDiag(
              ConnectionStage.lobbyUpdateReceived,
              true,
              'Lobby v${lobby.version}: ${lobby.players.length} player(s)',
            );
            receivedLobby = true;
            if (joined && !ready.isCompleted) ready.complete();
          }
        case 'config_update':
          final config = BluffSessionConfig.fromJson(envelope.payload);
          if (config.version > _lastConfigVersion) {
            _lastConfigVersion = config.version;
            _emit(_snapshot.copyWith(config: config));
          }
        case 'start_game':
          _emit(_snapshot.copyWith(gameStarted: true));
        case 'state_update':
          final version = (envelope.payload['version'] as num?)?.toInt() ?? 0;
          if (version > _lastStateVersion) {
            _lastStateVersion = version;
            final rawPublic =
                envelope.payload['publicView'] as Map<String, dynamic>?;
            final rawPrivate =
                envelope.payload['privateView'] as Map<String, dynamic>?;
            final rawLog = envelope.payload['gameLog'] as List<dynamic>? ??
                const <dynamic>[];
            final table =
                rawPublic == null ? null : BluffPublicView.fromJson(rawPublic);
            _emit(
              _snapshot.copyWith(
                gameStarted: true,
                publicView: table,
                clearPrivateView: rawPrivate == null,
                privateView: rawPrivate != null
                    ? BluffPlayerView.fromJson(rawPrivate, table: table)
                    : null,
                gameLog: rawLog.cast<String>(),
                clearError: true,
              ),
            );
          }
        case 'error':
          final message =
              envelope.payload['message'] as String? ?? 'Action rejected.';
          _emit(_snapshot.copyWith(errorMessage: message));
          if (!ready.isCompleted) {
            recordDiag(ConnectionStage.joinAck, false, 'Rejected: $message');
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

    final failure = await ready.future.timeout(timeout - clock.elapsed);
    if (wrongRoom) {
      await disconnect();
      throw const RoomMismatchException();
    }
    if (failure != null) throw StateError(failure);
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
  Future<void> sendAction(BluffAction action) async {
    final t = _transport;
    if (t == null || !t.isConnected) {
      throw StateError('Not connected to host.');
    }

    _clientSeq++;
    final payload = switch (action) {
      PlayCardsAction(:final cardIds, :final declaredRank) => <String, dynamic>{
          'actionType': 'play_cards',
          'cardIds': cardIds,
          if (declaredRank != null) 'declaredRank': declaredRank.name,
        },
      PassAction() => <String, dynamic>{'actionType': 'pass'},
      ChallengeAction() => <String, dynamic>{'actionType': 'challenge'},
    };

    await t.send(
      ProtocolEnvelope(
        type: 'action',
        seq: _clientSeq,
        sessionId: _snapshot.sessionId,
        playerId: _snapshot.playerId,
        payload: payload,
      ),
    );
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
