import 'package:shared_models/src/bluff_views.dart';

/// Protocol v1 message envelope.
class ProtocolEnvelope {
  /// Creates a Protocol v1 envelope.
  const ProtocolEnvelope({
    this.v = 1,
    required this.type,
    required this.seq,
    required this.sessionId,
    required this.playerId,
    this.payload = const <String, dynamic>{},
  });

  /// Deserializes from a decoded JSON map.
  factory ProtocolEnvelope.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return ProtocolEnvelope(
      v: (json['v'] as num?)?.toInt() ?? 1,
      type: json['type'] as String? ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      sessionId: json['sessionId'] as String? ?? '',
      playerId: json['playerId'] as String? ?? '',
      payload:
          rawPayload is Map<String, dynamic> ? rawPayload : <String, dynamic>{},
    );
  }

  /// Protocol version (`1`).
  final int v;

  /// Message type.
  final String type;

  /// Monotonic sequence number.
  final int seq;

  /// Session ID.
  final String sessionId;

  /// Target or sender player ID.
  final String playerId;

  /// Message payload.
  final Map<String, dynamic> payload;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': v,
        'type': type,
        'seq': seq,
        'sessionId': sessionId,
        'playerId': playerId,
        'payload': payload,
      };
}

/// Authoritative lobby participant record.
class LobbyPlayer {
  /// Creates a lobby player.
  const LobbyPlayer({
    required this.playerId,
    required this.name,
    required this.isHost,
    required this.connected,
  });

  /// Deserializes from JSON.
  factory LobbyPlayer.fromJson(Map<String, dynamic> json) {
    return LobbyPlayer(
      playerId: json['playerId'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isHost: json['isHost'] as bool? ?? false,
      connected: json['connected'] as bool? ?? false,
    );
  }

  /// Authoritative player ID.
  final String playerId;

  /// Display name.
  final String name;

  /// Whether this participant is the session host.
  final bool isHost;

  /// Whether the participant is currently connected.
  final bool connected;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'playerId': playerId,
        'name': name,
        'isHost': isHost,
        'connected': connected,
      };
}

/// Authoritative lobby snapshot broadcast to all connected devices.
class LobbySnapshot {
  /// Creates a lobby snapshot.
  const LobbySnapshot({
    required this.version,
    required this.sessionId,
    required this.joinCode,
    required this.hostPlayerId,
    required this.gameStarted,
    required this.players,
  });

  /// Deserializes from JSON.
  factory LobbySnapshot.fromJson(
    Map<String, dynamic> json, {
    required String sessionId,
  }) {
    final rawPlayers = json['players'] as List<dynamic>? ?? const <dynamic>[];
    return LobbySnapshot(
      version: (json['version'] as num?)?.toInt() ?? 0,
      sessionId: sessionId,
      joinCode: json['joinCode'] as String? ?? '',
      hostPlayerId: json['hostPlayerId'] as String? ?? '',
      gameStarted: json['gameStarted'] as bool? ?? false,
      players: rawPlayers
          .whereType<Map<String, dynamic>>()
          .map(LobbyPlayer.fromJson)
          .toList(growable: false),
    );
  }

  /// Monotonic lobby version.
  final int version;

  /// Session ID.
  final String sessionId;

  /// 4-digit room/join code.
  final String joinCode;

  /// Host's player ID.
  final String hostPlayerId;

  /// Whether the game has started.
  final bool gameStarted;

  /// Ordered list of registered players.
  final List<LobbyPlayer> players;

  /// Returns connected, eligible players for Bluff given [hostPlays].
  ///
  /// - Arrangement A (`hostPlays == true`): includes the host once.
  /// - Arrangement B (`hostPlays == false`): excludes the host.
  /// - Disconnected players are excluded.
  List<LobbyPlayer> eligiblePlayers({required bool hostPlays}) {
    return players
        .where((p) => p.connected && (hostPlays || !p.isHost))
        .toList(growable: false);
  }

  /// Serializes payload to JSON.
  Map<String, dynamic> toPayloadJson() => <String, dynamic>{
        'version': version,
        'joinCode': joinCode,
        'hostPlayerId': hostPlayerId,
        'gameStarted': gameStarted,
        'players': players.map((p) => p.toJson()).toList(growable: false),
      };
}

/// Shared Bluff game configuration broadcast from host to all clients.
class BluffSessionConfig {
  /// Default stable card-back design identifier.
  static const String defaultCardBackId = 'back_07';

  /// Creates a session configuration.
  const BluffSessionConfig({
    this.version = 1,
    this.deckCount = 1,
    this.fixedDistribution = false,
    this.cardsPerPlayer = 8,
    this.direction = TurnDirection.clockwise,
    this.hostPlays = true,
    this.cardBackId = defaultCardBackId,
  });

  /// Deserializes from JSON.
  factory BluffSessionConfig.fromJson(Map<String, dynamic> json) {
    final rawBack = json['cardBackId'];
    return BluffSessionConfig(
      version: (json['version'] as num?)?.toInt() ?? 1,
      deckCount: (json['deckCount'] as num?)?.toInt() ?? 1,
      fixedDistribution: (json['distributionMode'] as String?) == 'fixedCount',
      cardsPerPlayer: (json['cardsPerPlayer'] as num?)?.toInt() ?? 8,
      direction: TurnDirection.values.byName(
        json['direction'] as String? ?? 'clockwise',
      ),
      hostPlays: json['hostPlays'] as bool? ?? true,
      cardBackId: (rawBack is String && rawBack.isNotEmpty)
          ? rawBack
          : defaultCardBackId,
    );
  }

  /// Monotonic config version.
  final int version;

  /// Number of 52-card decks.
  final int deckCount;

  /// `true` for fixed cards per player, `false` for equal-all.
  final bool fixedDistribution;

  /// Cards per player when [fixedDistribution] is `true`.
  final int cardsPerPlayer;

  /// Circular turn direction.
  final TurnDirection direction;

  /// `true` for Arrangement A (Host Plays / Mode 1), `false` for Arrangement B (Dedicated Master Table / Mode 2).
  final bool hostPlays;

  /// Stable identifier for the host-selected card-back design.
  final String cardBackId;

  /// Serializes to JSON.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'deckCount': deckCount,
        'distributionMode': fixedDistribution ? 'fixedCount' : 'equalAll',
        'cardsPerPlayer': cardsPerPlayer,
        'direction': direction.name,
        'hostPlays': hostPlays,
        'cardBackId': cardBackId,
      };
}
