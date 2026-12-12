import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:networking/src/spike_protocol.dart';
import 'package:networking/src/spike_server.dart';

/// Client-side view of a `state_update` message.
class SpikeStateUpdate {
  /// Creates a state update snapshot.
  const SpikeStateUpdate({
    required this.seq,
    required this.counter,
    required this.lastEvent,
    required this.players,
  });

  /// Server sequence number.
  final int seq;

  /// Shared spike counter.
  final int counter;

  /// Latest server event description.
  final String lastEvent;

  /// Connected/disconnected player list.
  final List<SpikePlayerInfo> players;
}

/// Client-side error received from the authority.
class SpikeProtocolError {
  /// Creates a protocol error.
  const SpikeProtocolError({required this.code, required this.message});

  /// Error code.
  final String code;

  /// Human-readable error message.
  final String message;
}

/// Minimal throwaway WebSocket client for Phase 1.
class SpikeClient {
  /// Creates a client targeting [host]:[port] for [sessionId].
  SpikeClient({
    required this.host,
    required this.port,
    required this.sessionId,
    required this.joinCode,
    required this.playerName,
  });

  /// Host IP address.
  final String host;

  /// Host WebSocket port.
  final int port;

  /// Session ID.
  final String sessionId;

  /// Join code.
  final String joinCode;

  /// Player display name.
  final String playerName;

  WebSocket? _socket;
  String? _playerId;
  String? _reconnectToken;
  int _clientSeq = 0;
  bool _rejoined = false;

  final StreamController<SpikeStateUpdate> _stateController =
      StreamController<SpikeStateUpdate>.broadcast();
  final StreamController<SpikeProtocolError> _errorController =
      StreamController<SpikeProtocolError>.broadcast();
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();

  /// Stream of state snapshots from the authority.
  Stream<SpikeStateUpdate> get states => _stateController.stream;

  /// Stream of protocol errors from the authority.
  Stream<SpikeProtocolError> get errors => _errorController.stream;

  /// Stream of connection status (`true` = connected, `false` = disconnected).
  Stream<bool> get connectionChanges => _connectionController.stream;

  /// Assigned player ID after `joined`.
  String? get playerId => _playerId;

  /// Issued reconnect token after `joined`.
  String? get reconnectToken => _reconnectToken;

  /// Whether the most recent `joined` was a rejoin.
  bool get wasRejoined => _rejoined;

  /// Whether the WebSocket is currently open.
  bool get isConnected =>
      _socket != null && _socket!.readyState == WebSocket.open;

  /// Connects (or reconnects if [playerId] & [reconnectToken] exist) and
  /// awaits the `joined` confirmation.
  Future<void> connect() async {
    final socket = await WebSocket.connect('ws://$host:$port');
    _socket = socket;
    if (!_connectionController.isClosed) {
      _connectionController.add(true);
    }

    final joinedCompleter = Completer<void>();

    socket.listen(
      (dynamic raw) {
        if (raw is! String) return;
        final decoded = jsonDecode(raw);
        if (decoded is! Map<String, dynamic>) return;
        final envelope = SpikeEnvelope.fromJson(decoded);

        switch (envelope.type) {
          case 'joined':
            _playerId = envelope.playerId;
            _reconnectToken = envelope.payload['reconnectToken'] as String?;
            _rejoined = envelope.payload['rejoined'] as bool? ?? false;
            if (!joinedCompleter.isCompleted) {
              joinedCompleter.complete();
            }
          case 'state_update':
            final publicView =
                envelope.payload['publicView'] as Map<String, dynamic>? ??
                    <String, dynamic>{};
            final rawPlayers =
                publicView['players'] as List<dynamic>? ?? const <dynamic>[];
            final players = rawPlayers
                .whereType<Map<String, dynamic>>()
                .map(
                  (p) => SpikePlayerInfo(
                    playerId: p['playerId'] as String? ?? '',
                    playerName: p['playerName'] as String? ?? '',
                    connected: p['connected'] as bool? ?? false,
                  ),
                )
                .toList(growable: false);
            if (!_stateController.isClosed) {
              _stateController.add(
                SpikeStateUpdate(
                  seq: envelope.seq,
                  counter: (publicView['counter'] as num?)?.toInt() ?? 0,
                  lastEvent: publicView['lastEvent'] as String? ?? '',
                  players: players,
                ),
              );
            }
          case 'error':
            final err = SpikeProtocolError(
              code: envelope.payload['code'] as String? ?? 'ERROR',
              message:
                  envelope.payload['message'] as String? ?? 'Unknown error',
            );
            if (!_errorController.isClosed) {
              _errorController.add(err);
            }
            if (!joinedCompleter.isCompleted) {
              joinedCompleter.completeError(
                StateError('${err.code}: ${err.message}'),
              );
            }
        }
      },
      onDone: () {
        if (identical(_socket, socket)) {
          _socket = null;
          if (!_connectionController.isClosed) {
            _connectionController.add(false);
          }
        }
        if (!joinedCompleter.isCompleted) {
          joinedCompleter.completeError(
            StateError('Connection closed before joined.'),
          );
        }
      },
      onError: (Object error) {
        if (identical(_socket, socket)) {
          _socket = null;
          if (!_connectionController.isClosed) {
            _connectionController.add(false);
          }
        }
        if (!joinedCompleter.isCompleted) {
          joinedCompleter.completeError(error);
        }
      },
    );

    _clientSeq++;
    final joinEnvelope = SpikeEnvelope(
      type: 'join',
      seq: _clientSeq,
      sessionId: sessionId,
      playerId: _playerId ?? '',
      payload: <String, dynamic>{
        'playerName': playerName,
        'joinCode': joinCode,
        if (_reconnectToken != null) 'reconnectToken': _reconnectToken,
      },
    );
    socket.add(jsonEncode(joinEnvelope.toJson()));

    await joinedCompleter.future.timeout(const Duration(seconds: 5));
  }

  /// Sends an `action` envelope to the authority.
  void sendAction(String actionType, {Map<String, dynamic>? data}) {
    final socket = _socket;
    final playerId = _playerId;
    if (socket == null ||
        socket.readyState != WebSocket.open ||
        playerId == null) {
      throw StateError('Client is not connected/joined.');
    }
    _clientSeq++;
    final envelope = SpikeEnvelope(
      type: 'action',
      seq: _clientSeq,
      sessionId: sessionId,
      playerId: playerId,
      payload: <String, dynamic>{
        'actionType': actionType,
        'data': data ?? const <String, dynamic>{},
      },
    );
    socket.add(jsonEncode(envelope.toJson()));
  }

  /// Simulates a connection drop (closes the socket while keeping rejoin state).
  Future<void> disconnect() async {
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      await socket.close();
    }
    if (!_connectionController.isClosed) {
      _connectionController.add(false);
    }
  }

  /// Disposes stream controllers and closes any open socket.
  Future<void> dispose() async {
    await disconnect();
    await _stateController.close();
    await _errorController.close();
    await _connectionController.close();
  }
}
