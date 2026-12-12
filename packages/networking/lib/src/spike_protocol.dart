/// Protocol v1 envelope helper for the Phase 1 network spike.
class SpikeEnvelope {
  /// Creates a Protocol v1 message envelope.
  const SpikeEnvelope({
    this.v = 1,
    required this.type,
    required this.seq,
    required this.sessionId,
    required this.playerId,
    this.payload = const <String, dynamic>{},
  });

  /// Parses a [SpikeEnvelope] from a decoded JSON map.
  factory SpikeEnvelope.fromJson(Map<String, dynamic> json) {
    final rawPayload = json['payload'];
    return SpikeEnvelope(
      v: (json['v'] as num?)?.toInt() ?? 1,
      type: json['type'] as String? ?? '',
      seq: (json['seq'] as num?)?.toInt() ?? 0,
      sessionId: json['sessionId'] as String? ?? '',
      playerId: json['playerId'] as String? ?? '',
      payload:
          rawPayload is Map<String, dynamic> ? rawPayload : <String, dynamic>{},
    );
  }

  /// Protocol version (always `1`).
  final int v;

  /// Message type (`join`, `joined`, `state_update`, `action`, `error`).
  final String type;

  /// Monotonic sequence number.
  final int seq;

  /// Active session identifier.
  final String sessionId;

  /// Player identifier (empty on initial `join`).
  final String playerId;

  /// Type-specific JSON payload.
  final Map<String, dynamic> payload;

  /// Serializes this envelope to a JSON-encodable map.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'v': v,
        'type': type,
        'seq': seq,
        'sessionId': sessionId,
        'playerId': playerId,
        'payload': payload,
      };
}
