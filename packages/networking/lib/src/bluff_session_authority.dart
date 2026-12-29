import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:networking/src/game_transport.dart';
import 'package:networking/src/latency_metrics.dart';
import 'package:shared_models/shared_models.dart';

/// Result of validating whether a Bluff game can start.
class StartValidationResult {
  /// Creates a validation result.
  const StartValidationResult({required this.canStart, this.reason});

  /// Whether the game is eligible to start.
  final bool canStart;

  /// Human-readable reason when [canStart] is `false`.
  final String? reason;
}

class _SessionPlayerRecord {
  _SessionPlayerRecord({
    required this.playerId,
    required this.name,
    required this.isHost,
    required this.reconnectToken,
  });

  final String playerId;
  String name;
  final bool isHost;
  final String reconnectToken;
  bool connected = false;
  int lastClientSeq = 0;
  GameTransport? transport;
}

/// Authoritative server owning the canonical lobby and [BluffState].
class BluffSessionAuthority {
  BluffSessionAuthority._({
    required HttpServer? httpServer,
    required this.sessionId,
    required this.joinCode,
    required String hostName,
    required String hostToken,
    Duration? pingInterval = WebSocketTransport.defaultPingInterval,
    Duration unjoinedTimeout = defaultUnjoinedTimeout,
    LatencySink? latencySink,
  })  : _httpServer = httpServer,
        _pingInterval = pingInterval,
        _unjoinedTimeout = unjoinedTimeout,
        _latencySink = latencySink {
    _players[hostPlayerId] = _SessionPlayerRecord(
      playerId: hostPlayerId,
      name: hostName.trim().isEmpty ? 'Host' : hostName.trim(),
      isHost: true,
      reconnectToken: hostToken,
    )..connected = true;

    _httpServer?.listen((request) {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response
          ..statusCode = HttpStatus.ok
          ..write('CardClub Authority ($sessionId)');
        unawaited(request.response.close());
        return;
      }
      unawaited(
        WebSocketTransformer.upgrade(request).then(
          (socket) => attachTransport(
            WebSocketTransport.fromSocket(socket, pingInterval: _pingInterval),
          ),
        ),
      );
    });
  }

  /// Default timeout before an unjoined incoming transport is closed.
  static const Duration defaultUnjoinedTimeout = Duration(seconds: 10);

  /// Starts an authoritative session bound to [port] (`0` for ephemeral).
  static Future<BluffSessionAuthority> start({
    int port = 8765,
    String hostName = 'Host',
    String? sessionId,
    String? joinCode,
    bool bindNetwork = true,
    Duration? pingInterval = WebSocketTransport.defaultPingInterval,
    Duration unjoinedTimeout = defaultUnjoinedTimeout,
    LatencySink? latencySink,
  }) async {
    final rng = Random.secure();
    final resolvedSessionId =
        sessionId ?? 'sess_${rng.nextInt(900000) + 100000}';
    final resolvedJoinCode = joinCode ?? '${rng.nextInt(9000) + 1000}';
    final hostToken = 'tok_${rng.nextInt(900000) + 100000}_host';

    HttpServer? server;
    if (bindNetwork) {
      server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
    }

    return BluffSessionAuthority._(
      httpServer: server,
      sessionId: resolvedSessionId,
      joinCode: resolvedJoinCode,
      hostName: hostName,
      hostToken: hostToken,
      pingInterval: pingInterval,
      unjoinedTimeout: unjoinedTimeout,
      latencySink: latencySink,
    );
  }

  /// Fixed player ID reserved for the host device.
  static const String hostPlayerId = 'host';

  final HttpServer? _httpServer;
  final Duration? _pingInterval;
  final Duration _unjoinedTimeout;
  final LatencySink? _latencySink;

  /// Active session ID.
  final String sessionId;

  /// 4-digit join code.
  final String joinCode;

  /// Bound TCP port (`0` if started without network binding).
  int get port => _httpServer?.port ?? 0;

  /// Bound IP address (`0.0.0.0` when bound to all IPv4 interfaces).
  String get boundAddress => _httpServer?.address.address ?? 'unbound';

  final Map<String, _SessionPlayerRecord> _players =
      <String, _SessionPlayerRecord>{};
  final _subscriptions =
      Map<GameTransport, List<StreamSubscription<dynamic>>>.identity();
  final _unjoinedTimers = Map<GameTransport, Timer>.identity();
  // The same seat can reconnect from a different app version.
  final _singleTable = Set<GameTransport>.identity();
  bool _closed = false;
  final StreamController<LobbySnapshot> _lobbyController =
      StreamController<LobbySnapshot>.broadcast();

  int _nextPlayerNumber = 1;
  int _serverSeq = 0;
  int _lobbyVersion = 1;
  int _configVersion = 1;
  int _stateVersion = 0;
  int _matchNumber = 0;
  bool _gameStarted = false;

  BluffSessionConfig _config = const BluffSessionConfig();
  BluffState? _gameState;
  final _matchClock = Stopwatch();
  final List<String> _gameLog = <String>[];

  /// Current authoritative match number (`0` before first game starts).
  int get matchNumber => _matchNumber;

  /// Stream of authoritative lobby snapshots emitted locally.
  Stream<LobbySnapshot> get lobbySnapshots => _lobbyController.stream;

  /// Current authoritative lobby snapshot.
  LobbySnapshot get currentLobby => LobbySnapshot(
        version: _lobbyVersion,
        sessionId: sessionId,
        joinCode: joinCode,
        hostPlayerId: hostPlayerId,
        gameStarted: _gameStarted,
        players: _players.values
            .map(
              (p) => LobbyPlayer(
                playerId: p.playerId,
                name: p.name,
                isHost: p.isHost,
                connected: p.connected,
              ),
            )
            .toList(growable: false),
      );

  /// Current authoritative game configuration.
  BluffSessionConfig get currentConfig => _config;

  /// Host's reconnect token (for local loopback client).
  String get hostReconnectToken => _players[hostPlayerId]!.reconnectToken;

  /// Attaches a [LoopbackTransport] for the host's local UI client.
  void attachHostLoopback(GameTransport serverSideTransport) {
    final host = _players[hostPlayerId]!;
    if (identical(host.transport, serverSideTransport)) return;
    if (host.transport case final previous?) unawaited(_release(previous));
    host.transport = serverSideTransport;
    host.connected = true;
    _bindTransportListeners(serverSideTransport, initialPlayerId: hostPlayerId);
  }

  /// Attaches an incoming [GameTransport] (e.g. WebSocket) before `join`.
  void attachTransport(GameTransport transport) {
    _bindTransportListeners(transport);
  }

  void _bindTransportListeners(
    GameTransport transport, {
    String? initialPlayerId,
  }) {
    if (_closed) {
      unawaited(transport.close());
      return;
    }
    if (_subscriptions.containsKey(transport)) return;
    String? boundPlayerId = initialPlayerId;
    final listeners = _subscriptions[transport] = [];
    if (boundPlayerId == null) {
      _unjoinedTimers[transport] = Timer(_unjoinedTimeout, () {
        _unjoinedTimers.remove(transport);
        if (_closed || boundPlayerId != null) return;
        unawaited(_release(transport));
      });
    }
    listeners.add(transport.incoming.listen((envelope) {
      if (!_subscriptions.containsKey(transport)) return;
      final record = _players[boundPlayerId];
      final ownsSeat = record != null &&
          record.connected &&
          identical(record.transport, transport);
      if (envelope.type == 'join') {
        if (envelope.payload['singlePublicView'] == true) {
          _singleTable.add(transport);
        } else {
          _singleTable.remove(transport);
        }
        if (ownsSeat) {
          // Re-send this connection's snapshot without changing membership.
          _sendJoined(record, rejoined: true);
          _sendLobbyTo(record, currentLobby.toPayloadJson());
          _sendMatchTo(record);
        } else if (boundPlayerId == null) {
          boundPlayerId = _handleJoin(transport, envelope);
          if (boundPlayerId != null) {
            _unjoinedTimers.remove(transport)?.cancel();
          }
        }
        return;
      }
      if (!ownsSeat ||
          envelope.sessionId != sessionId ||
          envelope.playerId != record.playerId) {
        _sendError(transport,
            seq: envelope.seq,
            playerId: envelope.playerId,
            code: 'UNAUTHORIZED',
            message: 'Must join session before sending actions.');
        return;
      }
      switch (envelope.type) {
        case 'rename':
          final raw = envelope.payload['name'];
          final name = raw is String ? raw.trim() : '';
          if (name.isEmpty ||
              name.length > 24 ||
              RegExp(r'[\x00-\x1f\x7f]').hasMatch(name)) {
            _sendError(transport,
                seq: envelope.seq,
                playerId: record.playerId,
                code: 'INVALID_NAME',
                message: 'Enter a name of up to 24 characters.');
            return;
          }
          if (envelope.seq <= record.lastClientSeq) return;
          record.lastClientSeq = envelope.seq;
          if (name != record.name) {
            record.name = name;
            _lobbyVersion++;
            _broadcastLobby();
          }
        case 'leave':
          _handleLeave(record.playerId);
          if (!record.isHost) unawaited(_release(transport));
        case 'action':
          _handleAction(transport, record, envelope);
        case 'ping':
          _sendTo(
            transport,
            ProtocolEnvelope(
              type: 'pong',
              seq: envelope.seq,
              sessionId: sessionId,
              playerId: record.playerId,
              payload: <String, dynamic>{
                if (envelope.payload['pingId'] != null)
                  'pingId': envelope.payload['pingId'],
              },
            ),
          );
        default:
          _sendError(transport,
              seq: envelope.seq,
              playerId: record.playerId,
              code: 'UNKNOWN_TYPE',
              message: 'Unsupported message type: ${envelope.type}');
      }
    }));
    listeners.add(transport.connectionChanges.listen((connected) {
      if (connected) return;
      final record = _players[boundPlayerId];
      if (record != null && identical(record.transport, transport)) {
        record.connected = false;
        record.transport = null;
        _lobbyVersion++;
        _broadcastLobby();
      }
      unawaited(_release(transport));
    }));
  }

  Future<void> _release(GameTransport transport) async {
    _unjoinedTimers.remove(transport)?.cancel();
    _singleTable.remove(transport);
    final listeners = _subscriptions.remove(transport);
    if (listeners == null) return;
    await Future.wait(listeners.map((sub) => sub.cancel()));
    await transport.close();
  }

  void _sendJoined(_SessionPlayerRecord record, {required bool rejoined}) {
    _sendTo(
        record.transport!,
        ProtocolEnvelope(
          type: 'joined',
          seq: ++_serverSeq,
          sessionId: sessionId,
          playerId: record.playerId,
          payload: {
            'reconnectToken': record.reconnectToken,
            'rejoined': rejoined
          },
        ));
  }

  void _sendMatchTo(_SessionPlayerRecord record) {
    _sendConfigTo(record.transport!);
    if (_gameStarted && _gameState != null) {
      _sendStartTo(record.transport!);
      _sendStateToRecord(record);
    }
  }

  String? _handleJoin(GameTransport transport, ProtocolEnvelope envelope) {
    if (envelope.sessionId.isNotEmpty && envelope.sessionId != sessionId) {
      _sendError(transport,
          seq: envelope.seq,
          playerId: envelope.playerId,
          code: 'SESSION_MISMATCH',
          message: 'Room changed. Scan the current QR code.');
      return null;
    }
    final payload = envelope.payload;
    final reconnectToken = payload['reconnectToken'] as String?;
    final requestedPlayerId = envelope.playerId;

    // 1. Rejoin path (host or remote player)
    if (reconnectToken != null &&
        reconnectToken.isNotEmpty &&
        requestedPlayerId.isNotEmpty) {
      final existing = _players[requestedPlayerId];
      if (existing == null ||
          existing.isHost ||
          existing.reconnectToken != reconnectToken) {
        _sendError(
          transport,
          seq: envelope.seq,
          playerId: requestedPlayerId,
          code: 'INVALID_RECONNECT',
          message: 'Session expired or invalid reconnect token.',
        );
        return null;
      }

      if (existing.transport != null &&
          !identical(existing.transport, transport)) {
        unawaited(_release(existing.transport!));
      }
      existing.transport = transport;
      existing.connected = true;
      _lobbyVersion++;

      _sendJoined(existing, rejoined: true);
      _broadcastLobby();
      _sendMatchTo(existing);
      return existing.playerId;
    }

    // 2. Fresh join path
    final providedCode = (payload['joinCode'] as String? ?? '').trim();
    if (providedCode != joinCode) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: '',
        code: 'INVALID_JOIN_CODE',
        message: 'Room code "$providedCode" does not match.',
      );
      return null;
    }

    if (_gameStarted) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: '',
        code: 'GAME_ALREADY_STARTED',
        message: 'Game has already started.',
      );
      return null;
    }

    final rawName = (payload['playerName'] as String? ?? '').trim();
    final playerName = rawName.isEmpty ? 'Player $_nextPlayerNumber' : rawName;
    final playerId = 'p_${_nextPlayerNumber++}';
    final token = 'tok_${Random.secure().nextInt(900000) + 100000}_$playerId';

    final record = _SessionPlayerRecord(
      playerId: playerId,
      name: playerName,
      isHost: false,
      reconnectToken: token,
    )
      ..connected = true
      ..transport = transport;

    _players[playerId] = record;
    _lobbyVersion++;

    _sendJoined(record, rejoined: false);
    _broadcastLobby();
    _sendMatchTo(record);
    return playerId;
  }

  void _handleLeave(String? playerId) {
    if (playerId == null || playerId == hostPlayerId) return;
    final record = _players[playerId];
    if (record == null) return;

    if (!_gameStarted) {
      _players.remove(playerId);
    } else {
      record.connected = false;
      record.transport = null;
    }
    _lobbyVersion++;
    _broadcastLobby();
  }

  /// Updates the authoritative configuration and broadcasts it to all clients.
  void updateConfig(BluffSessionConfig config) {
    _configVersion++;
    _config = BluffSessionConfig(
      version: _configVersion,
      deckCount: config.deckCount,
      fixedDistribution: config.fixedDistribution,
      cardsPerPlayer: config.cardsPerPlayer,
      direction: config.direction,
      hostPlays: config.hostPlays,
      cardBackId: _gameStarted ? _config.cardBackId : config.cardBackId,
    );
    for (final record in _players.values) {
      final t = record.transport;
      if (record.connected && t != null) {
        _sendConfigTo(t);
      }
    }
  }

  /// Validates whether the game can start using the authoritative lobby.
  StartValidationResult canStartGame({BluffSessionConfig? config}) {
    final cfg = config ?? _config;
    final eligible = currentLobby.eligiblePlayers(hostPlays: cfg.hostPlays);
    if (eligible.length < 2) {
      return const StartValidationResult(
        canStart: false,
        reason: 'Waiting for at least 2 players.',
      );
    }
    if (cfg.deckCount < 1) {
      return const StartValidationResult(
        canStart: false,
        reason: 'Deck count must be at least 1.',
      );
    }
    final totalCards = cfg.deckCount * 52;
    if (cfg.fixedDistribution) {
      if (cfg.cardsPerPlayer < 1 ||
          cfg.cardsPerPlayer * eligible.length > totalCards) {
        return const StartValidationResult(
          canStart: false,
          reason: 'Not enough cards in deck(s) for that many cards per player.',
        );
      }
    } else if (totalCards < eligible.length) {
      return const StartValidationResult(
        canStart: false,
        reason: 'Increase deck count for this many players.',
      );
    }
    return const StartValidationResult(canStart: true);
  }

  /// Starts the Bluff game using [BluffEngine.newGame] and broadcasts views.
  void startGame({BluffSessionConfig? config, Random? random}) {
    if (_gameStarted &&
        _gameState != null &&
        _gameState!.winnerPlayerId == null) {
      throw StateError(
        'Cannot start a new match while a match is still in progress.',
      );
    }
    if (config != null) {
      updateConfig(config);
    }
    final validation = canStartGame(config: _config);
    if (!validation.canStart) {
      throw StateError(validation.reason ?? 'Cannot start game.');
    }

    final eligible = currentLobby.eligiblePlayers(hostPlays: _config.hostPlays);
    final playerIds = eligible.map((p) => p.playerId).toList(growable: false);
    final bluffConfig = BluffConfig(
      playerIds: playerIds,
      deckCount: _config.deckCount,
      distribution: _config.fixedDistribution
          ? FixedCountDistribution(cardsPerPlayer: _config.cardsPerPlayer)
          : const EqualAllDistribution(),
      direction: _config.direction,
    );

    _gameState = BluffEngine.newGame(bluffConfig, random: random ?? Random());
    _matchNumber++;
    _matchClock
      ..reset()
      ..start();
    _gameStarted = true;
    _lobbyVersion++;
    _stateVersion++;
    _gameLog
      ..clear()
      ..add('Game started — any player may lead');

    final sink = (_latencySink?.enabled ?? false) ? _latencySink : null;
    sink?.onMatchContext(
      sessionId: sessionId,
      isHost: true,
      matchNumber: _matchNumber,
    );

    _broadcastLobby();
    _broadcastState(starting: true);
  }

  /// Returns the active room to the lobby between matches (idempotent).
  ///
  /// Throws [StateError] if a match is currently in progress (`winnerPlayerId == null`).
  /// Preserves room identity, connected players, reconnect tokens, sequence
  /// numbers, and configuration while clearing match-specific state.
  void returnToLobby() {
    if (_closed || (!_gameStarted && _gameState == null)) return;
    if (_gameStarted &&
        _gameState != null &&
        _gameState!.winnerPlayerId == null) {
      throw StateError(
        'Cannot return to lobby while a match is still in progress.',
      );
    }
    _gameStarted = false;
    _gameState = null;
    _matchClock
      ..stop()
      ..reset();
    _gameLog.clear();
    _lobbyVersion++;
    _broadcastLobby();
    for (final record in _players.values) {
      final t = record.transport;
      if (record.connected && t != null) {
        _sendTo(
          t,
          ProtocolEnvelope(
            type: 'return_to_lobby',
            seq: ++_serverSeq,
            sessionId: sessionId,
            playerId: record.playerId,
            payload: <String, dynamic>{
              'version': _lobbyVersion,
              'matchNumber': _matchNumber,
            },
          ),
        );
      }
    }
  }

  /// Gracefully notifies connected clients and closes the room.
  Future<void> endRoom({String message = 'Host ended the room.'}) async {
    if (_closed) return;
    for (final record in _players.values) {
      final t = record.transport;
      if (record.connected && t != null) {
        _sendTo(
          t,
          ProtocolEnvelope(
            type: 'room_closed',
            seq: ++_serverSeq,
            sessionId: sessionId,
            playerId: record.playerId,
            payload: <String, dynamic>{'message': message},
          ),
        );
      }
    }
    // Bounded flush window so connected sockets receive `room_closed` before close.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await close();
  }

  void _handleAction(
    GameTransport transport,
    _SessionPlayerRecord record,
    ProtocolEnvelope envelope,
  ) {
    final playerId = record.playerId;
    final state = _gameState;
    if (!_gameStarted || state == null) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: playerId,
        code: 'GAME_NOT_STARTED',
        message: 'Game has not started yet.',
      );
      return;
    }

    if (playerId == hostPlayerId && !_config.hostPlays) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: playerId,
        code: 'DEDICATED_HOST',
        message: 'Dedicated Master Table cannot perform player actions.',
      );
      return;
    }

    if (envelope.payload.containsKey('matchNumber')) {
      final rawMatch = envelope.payload['matchNumber'];
      if (rawMatch is! int || rawMatch < 1) {
        _sendError(
          transport,
          seq: envelope.seq,
          playerId: playerId,
          code: 'MALFORMED_ACTION',
          message: 'Invalid matchNumber.',
        );
        return;
      }
      if (rawMatch != _matchNumber) {
        _sendError(
          transport,
          seq: envelope.seq,
          playerId: playerId,
          code: 'STALE_MATCH',
          message: 'Action belongs to an earlier or different match.',
        );
        return;
      }
    } else if (_matchNumber > 1) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: playerId,
        code: 'STALE_MATCH',
        message: 'Client must include matchNumber for rematch actions.',
      );
      return;
    }

    if (envelope.seq <= record.lastClientSeq) {
      // Idempotent duplicate action: re-sync this client only.
      _sendStateToRecord(record);
      return;
    }

    final sink = (_latencySink?.enabled ?? false) ? _latencySink : null;
    final BluffAction action;
    final actionType = envelope.payload['actionType'] as String? ?? '';
    try {
      action = _parseAction(playerId, envelope.payload);
    } on FormatException catch (e) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: playerId,
        code: 'MALFORMED_ACTION',
        message: e.message,
      );
      return;
    }

    try {
      final Stopwatch? applyWatch =
          sink != null ? (Stopwatch()..start()) : null;
      final result = BluffEngine.apply(state, action);
      if (applyWatch != null) {
        applyWatch.stop();
        sink!.recordHostValidationUs(applyWatch.elapsedMicroseconds);
      }
      record.lastClientSeq = envelope.seq;
      _gameState = result.state;
      if (result.state.winnerPlayerId != null) _matchClock.stop();
      _stateVersion++;
      final entries = result.events.map(_formatEvent).toList();
      _gameLog.insertAll(0, entries.reversed);
      if (_gameLog.length > 30) {
        _gameLog.removeRange(30, _gameLog.length);
      }
      _broadcastState(
        ackPlayerId: playerId,
        ackSeq: envelope.seq,
        ackActionType: actionType,
      );
    } on BluffInvalidActionException catch (e) {
      _sendError(
        transport,
        seq: envelope.seq,
        playerId: playerId,
        code: 'INVALID_ACTION',
        message: e.message,
      );
    }
  }

  BluffAction _parseAction(String playerId, Map<String, dynamic> payload) {
    final actionType = payload['actionType'] as String? ?? '';
    switch (actionType) {
      case 'play_cards':
        final rawIds = payload['cardIds'];
        if (rawIds is! List) {
          throw const FormatException('Missing cardIds list.');
        }
        final cardIds = rawIds.cast<String>();
        final rawRank = payload['declaredRank'] as String?;
        final declaredRank =
            rawRank != null ? Rank.values.byName(rawRank) : null;
        return PlayCardsAction(
          playerId: playerId,
          cardIds: cardIds,
          declaredRank: declaredRank,
        );
      case 'pass':
        return PassAction(playerId: playerId);
      case 'challenge':
        return ChallengeAction(playerId: playerId);
      default:
        throw FormatException('Unknown actionType: $actionType');
    }
  }

  void _broadcastLobby() {
    final snapshot = currentLobby;
    if (!_lobbyController.isClosed) {
      _lobbyController.add(snapshot);
    }
    final payload = snapshot.toPayloadJson();
    for (final record in _players.values) {
      final t = record.transport;
      if (record.connected && t != null) {
        _sendLobbyTo(record, payload);
      }
    }
  }

  void _sendLobbyTo(_SessionPlayerRecord record, Map<String, dynamic> payload) {
    _sendTo(
        record.transport!,
        ProtocolEnvelope(
          type: 'lobby_update',
          seq: ++_serverSeq,
          sessionId: sessionId,
          playerId: record.playerId,
          payload: payload,
        ));
  }

  void _sendConfigTo(GameTransport transport) {
    _sendTo(
      transport,
      ProtocolEnvelope(
        type: 'config_update',
        seq: ++_serverSeq,
        sessionId: sessionId,
        playerId: '',
        payload: _config.toJson(),
      ),
    );
  }

  void _sendStartTo(GameTransport transport) {
    _sendTo(
      transport,
      ProtocolEnvelope(
        type: 'start_game',
        seq: ++_serverSeq,
        sessionId: sessionId,
        playerId: '',
        payload: <String, dynamic>{'hostPlays': _config.hostPlays},
      ),
    );
  }

  void _broadcastState({
    bool starting = false,
    String? ackPlayerId,
    int? ackSeq,
    String? ackActionType,
  }) =>
      _sendState(
        _players.values,
        starting: starting,
        ackPlayerId: ackPlayerId,
        ackSeq: ackSeq,
        ackActionType: ackActionType,
      );

  void _sendStateToRecord(_SessionPlayerRecord record) => _sendState([record]);

  void _sendState(
    Iterable<_SessionPlayerRecord> recipients, {
    bool starting = false,
    String? ackPlayerId,
    int? ackSeq,
    String? ackActionType,
  }) {
    final state = _gameState;
    if (state == null) return;
    final sink = (_latencySink?.enabled ?? false) ? _latencySink : null;
    final Stopwatch? projectWatch =
        sink != null ? (Stopwatch()..start()) : null;
    final batch =
        state.projectViews(durationMs: _matchClock.elapsedMilliseconds);
    final publicJson = batch.table.toJson();
    final log = List<String>.unmodifiable(_gameLog);
    final projectUs = projectWatch?.elapsedMicroseconds ?? 0;
    for (final record in recipients) {
      final transport = record.transport;
      if (!record.connected || transport == null) continue;
      if (starting) _sendStartTo(transport);
      final Stopwatch? sendWatch = sink != null ? (Stopwatch()..start()) : null;
      final id = record.playerId;
      final playing = state.hands.containsKey(id) &&
          (id != hostPlayerId || _config.hostPlays);
      final privateJson =
          playing ? batch.viewFor(id).toJson(publicJson: publicJson) : null;
      if (_singleTable.contains(transport)) privateJson?.remove('publicView');
      _sendTo(
        transport,
        ProtocolEnvelope(
          type: 'state_update',
          seq: ++_serverSeq,
          sessionId: sessionId,
          playerId: id,
          payload: <String, dynamic>{
            'version': _stateVersion,
            if (_matchNumber > 0) 'matchNumber': _matchNumber,
            'publicView': publicJson,
            'privateView': privateJson,
            'gameLog': log,
            if (ackPlayerId != null) 'ackPlayerId': ackPlayerId,
            if (ackSeq != null) 'ackSeq': ackSeq,
            if (ackActionType != null) 'ackActionType': ackActionType,
          },
        ),
      );
      if (sendWatch != null) {
        sink!.recordHostBroadcastUs(
          projectUs + sendWatch.elapsedMicroseconds,
          isLoopback: transport is LoopbackTransport,
        );
      }
    }
  }

  void _sendError(
    GameTransport transport, {
    required int seq,
    required String playerId,
    required String code,
    required String message,
  }) {
    _sendTo(
      transport,
      ProtocolEnvelope(
        type: 'error',
        seq: seq,
        sessionId: sessionId,
        playerId: playerId,
        payload: <String, dynamic>{'code': code, 'message': message},
      ),
    );
  }

  void _sendTo(GameTransport transport, ProtocolEnvelope envelope) {
    if (transport.isConnected) {
      unawaited(transport.send(envelope));
    }
  }

  String _formatEvent(BluffEvent event) {
    final nameOf = (String id) => _players[id]?.name ?? id;
    return switch (event) {
      CardsPlayedEvent(:final playerId, :final count, :final declaredRank) =>
        '${nameOf(playerId)} played $count card(s) — Declared: ${_rankLabel(declaredRank)}',
      PlayerPassedEvent(:final playerId) => '${nameOf(playerId)} passed',
      PileDiscardedEvent(:final discardedCount, :final nextStarterPlayerId) =>
        'Pile ($discardedCount) discarded — ${nameOf(nextStarterPlayerId)} starts next round',
      ChallengeResolvedEvent(
        :final challengerId,
        :final challengedPlayerId,
        :final wasBluff,
        :final pileSizeCollected,
      ) =>
        wasBluff
            ? '${nameOf(challengerId)} caught ${nameOf(challengedPlayerId)} bluffing! (${nameOf(challengedPlayerId)} took $pileSizeCollected)'
            : '${nameOf(challengerId)} challenged ${nameOf(challengedPlayerId)} — truthful! (${nameOf(challengerId)} took $pileSizeCollected)',
      GameWonEvent(:final winnerPlayerId) =>
        '${nameOf(winnerPlayerId)} wins the game!',
    };
  }

  String _rankLabel(Rank rank) {
    return switch (rank) {
      Rank.ace => 'A',
      Rank.two => '2',
      Rank.three => '3',
      Rank.four => '4',
      Rank.five => '5',
      Rank.six => '6',
      Rank.seven => '7',
      Rank.eight => '8',
      Rank.nine => '9',
      Rank.ten => '10',
      Rank.jack => 'J',
      Rank.queen => 'Q',
      Rank.king => 'K',
    };
  }

  /// Closes all transports and shuts down the HTTP/WebSocket server.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await Future.wait(_subscriptions.keys.toList().map(_release));
    _players.clear();
    await _httpServer?.close(force: true);
    await _lobbyController.close();
  }
}
