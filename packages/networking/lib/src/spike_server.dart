import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:networking/src/spike_protocol.dart';

/// Public player status tracked by [SpikeAuthorityServer].
class SpikePlayerInfo {
  /// Creates a player summary.
  const SpikePlayerInfo({
    required this.playerId,
    required this.playerName,
    required this.connected,
  });

  /// Assigned player ID.
  final String playerId;

  /// Display name provided on join.
  final String playerName;

  /// Whether the player's WebSocket is currently open.
  final bool connected;

  /// Serializes this player summary to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerId': playerId,
        'playerName': playerName,
        'connected': connected,
      };
}

/// Snapshot emitted locally by [SpikeAuthorityServer] for host UI updates.
class SpikeServerSnapshot {
  /// Creates a server snapshot.
  const SpikeServerSnapshot({
    required this.sessionId,
    required this.joinCode,
    required this.port,
    required this.counter,
    required this.serverSeq,
    required this.players,
    required this.lastEvent,
  });

  /// Active session ID.
  final String sessionId;

  /// 4-digit join code.
  final String joinCode;

  /// Bound TCP port.
  final int port;

  /// Shared spike counter incremented by actions.
  final int counter;

  /// Latest server sequence number.
  final int serverSeq;

  /// Current player list.
  final List<SpikePlayerInfo> players;

  /// Human-readable description of the latest event.
  final String lastEvent;
}

class _PlayerRecord {
  _PlayerRecord({
    required this.playerId,
    required this.playerName,
    required this.reconnectToken,
  });

  final String playerId;
  final String playerName;
  final String reconnectToken;
  int lastClientSeq = 0;
  WebSocket? socket;
}

/// Minimal throwaway WebSocket authority server for Phase 1.
class SpikeAuthorityServer {
  SpikeAuthorityServer._({
    required HttpServer server,
    required this.sessionId,
    required this.joinCode,
  }) : _server = server {
    _server.listen(_handleHttpRequest);
  }

  /// Starts the authority server on [port] (`0` picks an ephemeral port).
  static Future<SpikeAuthorityServer> start({
    int port = 0,
    String? sessionId,
    String? joinCode,
  }) async {
    final rng = Random.secure();
    final resolvedSessionId =
        sessionId ?? 'sess_${rng.nextInt(900000) + 100000}';
    final resolvedJoinCode = joinCode ?? '${rng.nextInt(9000) + 1000}';
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    return SpikeAuthorityServer._(
      server: server,
      sessionId: resolvedSessionId,
      joinCode: resolvedJoinCode,
    );
  }

  final HttpServer _server;

  /// Active session identifier.
  final String sessionId;

  /// 4-digit join code required for new joins.
  final String joinCode;

  /// Bound port on the local host.
  int get port => _server.port;

  final Map<String, _PlayerRecord> _players = <String, _PlayerRecord>{};
  final StreamController<SpikeServerSnapshot> _snapshotsController =
      StreamController<SpikeServerSnapshot>.broadcast();

  int _nextPlayerNumber = 1;
  int _counter = 0;
  int _serverSeq = 0;
  String _lastEvent = 'Server started';

  /// Broadcast stream of server state snapshots.
  Stream<SpikeServerSnapshot> get snapshots => _snapshotsController.stream;

  /// Current server snapshot.
  SpikeServerSnapshot get currentSnapshot => SpikeServerSnapshot(
        sessionId: sessionId,
        joinCode: joinCode,
        port: port,
        counter: _counter,
        serverSeq: _serverSeq,
        players: _players.values
            .map(
              (p) => SpikePlayerInfo(
                playerId: p.playerId,
                playerName: p.playerName,
                connected: p.socket != null,
              ),
            )
            .toList(growable: false),
        lastEvent: _lastEvent,
      );

  /// Broadcasts a server-initiated ping/increment to all connected clients.
  void broadcastHostPing() {
    _counter++;
    _serverSeq++;
    _lastEvent = 'Host ping (#$_counter)';
    _broadcastState();
  }

  Future<void> _handleHttpRequest(HttpRequest request) async {
    if (!WebSocketTransformer.isUpgradeRequest(request)) {
      request.response
        ..statusCode = HttpStatus.ok
        ..write('CardClub Phase 1 Spike Authority ($sessionId)');
      unawaited(request.response.close());
      return;
    }

    final socket = await WebSocketTransformer.upgrade(request);
    String? boundPlayerId;

    socket.listen(
      (dynamic raw) {
        if (raw is! String) {
          _sendError(
            socket,
            seq: 0,
            playerId: boundPlayerId ?? '',
            code: 'INVALID_FRAME',
            message: 'Expected text JSON frame.',
          );
          return;
        }

        SpikeEnvelope envelope;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('Root JSON must be an object.');
          }
          envelope = SpikeEnvelope.fromJson(decoded);
        } on FormatException catch (e) {
          _sendError(
            socket,
            seq: 0,
            playerId: boundPlayerId ?? '',
            code: 'MALFORMED_JSON',
            message: e.message,
          );
          return;
        }

        if (envelope.type == 'join') {
          boundPlayerId = _handleJoin(socket, envelope);
        } else if (envelope.type == 'action') {
          _handleAction(socket, boundPlayerId, envelope);
        } else {
          _sendError(
            socket,
            seq: envelope.seq,
            playerId: boundPlayerId ?? envelope.playerId,
            code: 'UNKNOWN_TYPE',
            message: 'Unsupported message type: ${envelope.type}',
          );
        }
      },
      onDone: () {
        if (boundPlayerId != null) {
          final record = _players[boundPlayerId];
          if (record != null && identical(record.socket, socket)) {
            record.socket = null;
            _serverSeq++;
            _lastEvent = '${record.playerName} disconnected';
            _broadcastState();
          }
        }
      },
      onError: (_) {
        if (boundPlayerId != null) {
          final record = _players[boundPlayerId];
          if (record != null && identical(record.socket, socket)) {
            record.socket = null;
            _serverSeq++;
            _lastEvent = '${record.playerName} connection error';
            _broadcastState();
          }
        }
      },
    );
  }

  String? _handleJoin(WebSocket socket, SpikeEnvelope envelope) {
    final payload = envelope.payload;
    final reconnectToken = payload['reconnectToken'] as String?;
    final requestedPlayerId = envelope.playerId;

    // Rejoin path
    if (reconnectToken != null &&
        reconnectToken.isNotEmpty &&
        requestedPlayerId.isNotEmpty) {
      final existing = _players[requestedPlayerId];
      if (existing == null || existing.reconnectToken != reconnectToken) {
        _sendError(
          socket,
          seq: envelope.seq,
          playerId: requestedPlayerId,
          code: 'INVALID_RECONNECT',
          message: 'Invalid playerId or reconnectToken.',
        );
        return null;
      }

      unawaited(existing.socket?.close());
      existing.socket = socket;
      _serverSeq++;
      _lastEvent = '${existing.playerName} rejoined';

      _sendEnvelope(
        socket,
        SpikeEnvelope(
          type: 'joined',
          seq: _serverSeq,
          sessionId: sessionId,
          playerId: existing.playerId,
          payload: <String, dynamic>{
            'reconnectToken': existing.reconnectToken,
            'rejoined': true,
          },
        ),
      );
      _broadcastState();
      return existing.playerId;
    }

    // Fresh join path
    final providedCode = payload['joinCode'] as String? ?? '';
    if (providedCode != joinCode) {
      _sendError(
        socket,
        seq: envelope.seq,
        playerId: '',
        code: 'INVALID_JOIN_CODE',
        message: 'Join code does not match.',
      );
      return null;
    }

    final rawName = (payload['playerName'] as String? ?? '').trim();
    final playerName = rawName.isEmpty ? 'Player $_nextPlayerNumber' : rawName;
    final playerId = 'p_${_nextPlayerNumber++}';
    final token = 'tok_${Random.secure().nextInt(900000) + 100000}_${playerId}';

    final record = _PlayerRecord(
      playerId: playerId,
      playerName: playerName,
      reconnectToken: token,
    )..socket = socket;

    _players[playerId] = record;
    _serverSeq++;
    _lastEvent = '$playerName joined';

    _sendEnvelope(
      socket,
      SpikeEnvelope(
        type: 'joined',
        seq: _serverSeq,
        sessionId: sessionId,
        playerId: playerId,
        payload: <String, dynamic>{
          'reconnectToken': token,
          'rejoined': false,
        },
      ),
    );
    _broadcastState();
    return playerId;
  }

  void _handleAction(
    WebSocket socket,
    String? boundPlayerId,
    SpikeEnvelope envelope,
  ) {
    final playerId = boundPlayerId ?? envelope.playerId;
    final record = _players[playerId];
    if (record == null || envelope.sessionId != sessionId) {
      _sendError(
        socket,
        seq: envelope.seq,
        playerId: playerId,
        code: 'UNAUTHORIZED',
        message: 'Must join session before sending actions.',
      );
      return;
    }

    if (envelope.seq <= record.lastClientSeq) {
      // Idempotent duplicate: re-send current snapshot to this client only.
      _sendStateTo(record);
      return;
    }

    record.lastClientSeq = envelope.seq;
    final actionType = envelope.payload['actionType'] as String? ?? 'ping';
    _counter++;
    _serverSeq++;
    _lastEvent = '${record.playerName} sent "$actionType" (#$_counter)';
    _broadcastState();
  }

  void _broadcastState() {
    for (final record in _players.values) {
      if (record.socket != null) {
        _sendStateTo(record);
      }
    }
    if (!_snapshotsController.isClosed) {
      _snapshotsController.add(currentSnapshot);
    }
  }

  void _sendStateTo(_PlayerRecord record) {
    final socket = record.socket;
    if (socket == null) return;
    _sendEnvelope(
      socket,
      SpikeEnvelope(
        type: 'state_update',
        seq: _serverSeq,
        sessionId: sessionId,
        playerId: record.playerId,
        payload: <String, dynamic>{
          'publicView': <String, dynamic>{
            'counter': _counter,
            'lastEvent': _lastEvent,
            'players': _players.values
                .map(
                  (p) => <String, dynamic>{
                    'playerId': p.playerId,
                    'playerName': p.playerName,
                    'connected': p.socket != null,
                  },
                )
                .toList(growable: false),
          },
          'privateView': <String, dynamic>{
            'playerId': record.playerId,
            'playerName': record.playerName,
          },
        },
      ),
    );
  }

  void _sendError(
    WebSocket socket, {
    required int seq,
    required String playerId,
    required String code,
    required String message,
  }) {
    _sendEnvelope(
      socket,
      SpikeEnvelope(
        type: 'error',
        seq: seq,
        sessionId: sessionId,
        playerId: playerId,
        payload: <String, dynamic>{'code': code, 'message': message},
      ),
    );
  }

  void _sendEnvelope(WebSocket socket, SpikeEnvelope envelope) {
    if (socket.readyState == WebSocket.open && socket.closeCode == null) {
      try {
        socket.add(jsonEncode(envelope.toJson()));
      } on StateError {
        // Ignore race when client socket is closing concurrently.
      }
    }
  }

  /// Closes all client sockets and shuts down the HTTP/WebSocket server.
  Future<void> close() async {
    for (final record in _players.values) {
      await record.socket?.close();
      record.socket = null;
    }
    await _server.close(force: true);
    await _snapshotsController.close();
  }
}
