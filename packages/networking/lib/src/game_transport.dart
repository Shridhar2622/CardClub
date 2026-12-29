import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_models/shared_models.dart';

/// Transport abstraction decoupling UI/session logic from in-memory loopback
/// vs. local-network WebSockets.
abstract interface class GameTransport {
  /// Stream of incoming decoded Protocol v1 envelopes.
  Stream<ProtocolEnvelope> get incoming;

  /// Stream of connection status changes (`true` = open, `false` = closed).
  Stream<bool> get connectionChanges;

  /// Whether the transport is currently open.
  bool get isConnected;

  /// Sends [envelope] to the remote endpoint.
  Future<void> send(ProtocolEnvelope envelope);

  /// Closes the transport and releases resources.
  Future<void> close();
}

/// Paired in-memory [GameTransport] endpoints for the host's local UI.
class LoopbackTransportPair {
  LoopbackTransportPair._(this.clientSide, this.serverSide);

  /// Creates a connected pair of in-memory [LoopbackTransport]s.
  factory LoopbackTransportPair.create() {
    // Closed by LoopbackTransport.close() on each endpoint.
    // ignore: close_sinks
    final toServer = StreamController<ProtocolEnvelope>.broadcast();
    // ignore: close_sinks
    final toClient = StreamController<ProtocolEnvelope>.broadcast();
    // ignore: close_sinks
    final clientConn = StreamController<bool>.broadcast();
    // ignore: close_sinks
    final serverConn = StreamController<bool>.broadcast();

    late final LoopbackTransport client;
    late final LoopbackTransport server;

    client = LoopbackTransport._(
      incomingController: toClient,
      outgoingController: toServer,
      connectionController: clientConn,
      peerConnectionController: serverConn,
    );
    server = LoopbackTransport._(
      incomingController: toServer,
      outgoingController: toClient,
      connectionController: serverConn,
      peerConnectionController: clientConn,
    );

    return LoopbackTransportPair._(client, server);
  }

  /// Endpoint used by the host's local client/UI.
  final LoopbackTransport clientSide;

  /// Endpoint registered on the authority server.
  final LoopbackTransport serverSide;
}

/// In-memory [GameTransport] implementation.
class LoopbackTransport implements GameTransport {
  LoopbackTransport._({
    required StreamController<ProtocolEnvelope> incomingController,
    required StreamController<ProtocolEnvelope> outgoingController,
    required StreamController<bool> connectionController,
    required StreamController<bool> peerConnectionController,
  })  : _incomingController = incomingController,
        _outgoingController = outgoingController,
        _connectionController = connectionController,
        _peerConnectionController = peerConnectionController;

  final StreamController<ProtocolEnvelope> _incomingController;
  final StreamController<ProtocolEnvelope> _outgoingController;
  final StreamController<bool> _connectionController;
  final StreamController<bool> _peerConnectionController;
  bool _open = true;

  @override
  Stream<ProtocolEnvelope> get incoming => _incomingController.stream;

  @override
  Stream<bool> get connectionChanges => _connectionController.stream;

  @override
  bool get isConnected => _open;

  @override
  Future<void> send(ProtocolEnvelope envelope) async {
    if (!_open || _outgoingController.isClosed) {
      throw StateError('LoopbackTransport is closed.');
    }
    _outgoingController.add(envelope);
  }

  @override
  Future<void> close() async {
    if (!_open) return;
    _open = false;
    if (!_connectionController.isClosed) {
      _connectionController.add(false);
    }
    if (!_peerConnectionController.isClosed) {
      _peerConnectionController.add(false);
    }
  }
}

/// WebSocket-backed [GameTransport] for networked Android clients and server.
class WebSocketTransport implements GameTransport {
  /// Default native WebSocket ping interval for detecting silent drops.
  static const Duration defaultPingInterval = Duration(seconds: 5);

  /// Wraps an already-connected [WebSocket].
  ///
  /// Configures [WebSocket.pingInterval] (defaulting to [defaultPingInterval])
  /// using native WebSocket control frames so dead peers are detected without
  /// application-level heartbeat messages. Pass `null` to disable.
  WebSocketTransport.fromSocket(
    WebSocket socket, {
    Duration? pingInterval = defaultPingInterval,
    this.onIncomingBytes,
    this.onOutgoingBytes,
  }) : _socket = socket {
    _socket.pingInterval = pingInterval;
    _sub = _socket.listen(
      (dynamic raw) {
        if (raw is! String) return;
        onIncomingBytes?.call(utf8.encode(raw).length);
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic> &&
              !_incomingController.isClosed) {
            _incomingController.add(ProtocolEnvelope.fromJson(decoded));
          }
        } on FormatException {
          // Ignore malformed JSON frames.
        }
      },
      onDone: _handleClosed,
      onError: (_) => _handleClosed(),
    );
  }

  /// Connects to `ws://[host]:[port]` with an explicit [timeout] so
  /// unreachable hosts fail fast instead of hanging on OS TCP SYN timeout.
  static Future<WebSocketTransport> connect({
    required String host,
    required int port,
    Duration timeout = const Duration(seconds: 8),
    Duration? pingInterval = defaultPingInterval,
  }) async {
    // Closed by WebSocketTransport.close().
    // ignore: close_sinks
    final pending = WebSocket.connect('ws://$host:$port');
    try {
      return WebSocketTransport.fromSocket(
        await pending.timeout(timeout),
        pingInterval: pingInterval,
      );
    } on TimeoutException {
      // Future.timeout does not cancel an in-progress WebSocket upgrade.
      unawaited(pending.then<void>((lateSocket) async {
        await lateSocket.close();
      }).catchError((Object _) {}));
      rethrow;
    }
  }

  final WebSocket _socket;

  /// Active native WebSocket ping interval (`null` if disabled).
  Duration? get pingInterval => _socket.pingInterval;

  /// Optional callback invoked with UTF-8 byte length of each incoming text frame.
  void Function(int bytes)? onIncomingBytes;

  /// Optional callback invoked with UTF-8 byte length of each outgoing text frame.
  void Function(int bytes)? onOutgoingBytes;

  late final StreamSubscription<dynamic> _sub;
  // Closed in _handleClosed() when socket closes.
  // ignore: close_sinks
  final StreamController<ProtocolEnvelope> _incomingController =
      StreamController<ProtocolEnvelope>.broadcast();
  // ignore: close_sinks
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  bool _closed = false;

  void _handleClosed() {
    if (_closed) return;
    _closed = true;
    if (!_connectionController.isClosed) {
      _connectionController.add(false);
    }
    unawaited(_incomingController.close());
    unawaited(_connectionController.close());
  }

  @override
  Stream<ProtocolEnvelope> get incoming => _incomingController.stream;

  @override
  Stream<bool> get connectionChanges => _connectionController.stream;

  @override
  bool get isConnected =>
      !_closed &&
      _socket.readyState == WebSocket.open &&
      _socket.closeCode == null;

  @override
  Future<void> send(ProtocolEnvelope envelope) async {
    if (!isConnected) {
      throw StateError('WebSocketTransport is not connected.');
    }
    try {
      final encoded = jsonEncode(envelope.toJson());
      onOutgoingBytes?.call(utf8.encode(encoded).length);
      _socket.add(encoded);
    } on StateError {
      _handleClosed();
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    await _sub.cancel();
    await _socket.close();
    _handleClosed();
  }
}
