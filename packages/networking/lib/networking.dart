/// Local-network transport, server, client, and reconnection for CardClub.
library;

export 'src/bluff_session_authority.dart';
export 'src/bluff_session_client.dart';
export 'src/game_transport.dart';
export 'src/latency_metrics.dart';
export 'src/room_discovery.dart';
export 'src/spike_client.dart';
export 'src/spike_protocol.dart';
export 'src/spike_server.dart';

/// Placeholder version constant for Phase 0 scaffold verification.
const String networkingVersion = '0.0.1';
