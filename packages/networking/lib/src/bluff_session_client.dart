import 'dart:async';

import 'package:game_engine/game_engine.dart';
import 'package:networking/src/game_transport.dart';
import 'package:shared_models/shared_models.dart';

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
    String? errorMessage,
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
      privateView: privateView ?? this.privateView,
      gameLog: gameLog ?? this.gameLog,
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
    String? playerId,
    String? reconnectToken,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    await _detachTransport();

    if (playerId != null || reconnectToken != null) {
      _snapshot = _snapshot.copyWith(
        playerId: playerId ?? _snapshot.playerId,
        reconnectToken: reconnectToken ?? _snapshot.reconnectToken,
      );
    }

    final resolvedTransport = transport ??
        await WebSocketTransport.connect(
          host: host!,
          port: port,
          timeout: timeout,
        );
    _transport = resolvedTransport;

    final joinedCompleter = Completer<void>();

    _incomingSub = resolvedTransport.incoming.listen((envelope) {
      switch (envelope.type) {
        case 'joined':
          _emit(
            _snapshot.copyWith(
              connected: true,
              sessionId: envelope.sessionId,
              playerId: envelope.playerId,
              reconnectToken: envelope.payload['reconnectToken'] as String?,
              clearError: true,
            ),
          );
          if (!joinedCompleter.isCompleted) {
            joinedCompleter.complete();
          }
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
            _emit(
              _snapshot.copyWith(
                gameStarted: true,
                publicView: rawPublic != null
                    ? BluffPublicView.fromJson(rawPublic)
                    : _snapshot.publicView,
                privateView: rawPrivate != null
                    ? BluffPlayerView.fromJson(rawPrivate)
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
          if (!joinedCompleter.isCompleted) {
            joinedCompleter.completeError(StateError(message));
          }
      }
    });

    _connSub = resolvedTransport.connectionChanges.listen((isConn) {
      _emit(_snapshot.copyWith(connected: isConn));
      if (!isConn && !joinedCompleter.isCompleted) {
        joinedCompleter.completeError(
          StateError('Disconnected before joining session.'),
        );
      }
    });

    _clientSeq++;
    await resolvedTransport.send(
      ProtocolEnvelope(
        type: 'join',
        seq: _clientSeq,
        sessionId: _snapshot.sessionId,
        playerId: _snapshot.playerId,
        payload: <String, dynamic>{
          'playerName': playerName,
          'joinCode': joinCode,
          if (_snapshot.reconnectToken != null)
            'reconnectToken': _snapshot.reconnectToken,
        },
      ),
    );

    await joinedCompleter.future.timeout(timeout);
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
    await _detachTransport();
    _emit(_snapshot.copyWith(connected: false));
  }

  /// Clears any displayed error message.
  void clearError() {
    _emit(_snapshot.copyWith(clearError: true));
  }

  Future<void> _detachTransport() async {
    await _incomingSub?.cancel();
    await _connSub?.cancel();
    _incomingSub = null;
    _connSub = null;
    await _transport?.close();
    _transport = null;
  }

  /// Disposes all resources.
  Future<void> dispose() async {
    await _detachTransport();
    await _snapshotController.close();
  }
}
