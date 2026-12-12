/// UI model for a participant in a waiting lobby.
class LobbyParticipant {
  /// Creates a lobby participant.
  const LobbyParticipant({
    required this.playerId,
    required this.name,
    required this.isHost,
    required this.connected,
  });

  /// Unique player ID.
  final String playerId;

  /// Display name.
  final String name;

  /// Whether this participant is the host.
  final bool isHost;

  /// Connection status.
  final bool connected;
}

/// UI model for a lobby session (backed by Step B live networking later).
class LobbySessionInfo {
  /// Creates lobby session metadata.
  const LobbySessionInfo({
    required this.sessionId,
    required this.joinCode,
    required this.hostIp,
    required this.port,
    required this.participants,
  });

  /// Session ID.
  final String sessionId;

  /// 4-digit join code.
  final String joinCode;

  /// Host IP address.
  final String hostIp;

  /// Host WebSocket port.
  final int port;

  /// Connected lobby participants.
  final List<LobbyParticipant> participants;
}
