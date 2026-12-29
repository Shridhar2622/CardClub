import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LatencyDiagnosticsStore resets on new match/rematch/role/session, preserves on reconnect, and distinguishes host vs guest ping', () {
    final store = LatencyDiagnosticsStore();
    store.setEnabled(true);
    addTearDown(() => store.setEnabled(false));

    // Match 1 as Guest
    store.onMatchContext(sessionId: 'room_1', isHost: false, matchNumber: 1);
    store.recordGuestDecodeUs(1500, payloadBytes: 900);
    store.recordAppPingRttUs(12000);
    store.recordActionConfirmedUs('play_cards', 8000);
    store.recordActionTimeout();
    store.recordPingTimeout();
    store.updateMatchDurationMs(45000);
    expect(store.totalSamples, 4);
    expect(store.actionTimeouts, 1);
    expect(store.pingTimeouts, 1);

    // Temporary disconnect/reconnect (null snapshot, then same matchNumber: 1) preserves samples
    store.onMatchContext(sessionId: 'room_1', isHost: false, matchNumber: null);
    store.onMatchContext(sessionId: 'room_1', isHost: false, matchNumber: 1);
    expect(store.totalSamples, 4);
    expect(store.matchDurationMs, 45000);

    // Stale matchNumber: 0 ignored
    store.onMatchContext(sessionId: 'room_1', isHost: false, matchNumber: 0);
    expect(store.totalSamples, 4);

    // Guest report distinguishes WebSocket RTT & omits sensitive identifiers
    final guestReport = store.buildSanitizedReport(
      role: 'Guest',
      playerCount: 3,
    );
    expect(guestReport, contains('Match Duration: 45.0 s'));
    expect(guestReport, contains('Measurement Duration:'));
    expect(guestReport, contains('Total Samples: 4'));
    expect(guestReport, contains('Timeouts: action=1, ping=1'));
    expect(guestReport, contains('App Ping RTT (Guest WebSocket)'));
    expect(guestReport, isNot(contains('room_1')));

    // Rematch (matchNumber: 2) automatically resets while preserving enabled=true
    store.onMatchContext(sessionId: 'room_1', isHost: false, matchNumber: 2);
    expect(store.enabled, isTrue);
    expect(store.totalSamples, 0);
    expect(store.actionTimeouts, 0);
    expect(store.pingTimeouts, 0);
    expect(store.activeMatchNumber, 2);

    // Manual reset clears samples without changing activeMatchNumber
    store.recordActionConfirmedUs('pass', 3000);
    expect(store.totalSamples, 1);
    store.reset();
    expect(store.totalSamples, 0);
    expect(store.activeMatchNumber, 2);

    // Role change (Guest -> Host) resets
    store.recordActionConfirmedUs('pass', 3000);
    store.onMatchContext(sessionId: 'room_1', isHost: true, matchNumber: 2);
    expect(store.totalSamples, 0);

    store.recordAppPingRttUs(200);
    final hostReport = store.buildSanitizedReport(role: 'Host', playerCount: 3);
    expect(hostReport, contains('App Ping RTT (Host Loopback — not network)'));
    expect(hostReport, contains('Est. One-Way: N/A (Host Loopback)'));

    // New session resets
    store.onMatchContext(sessionId: 'room_2', isHost: true, matchNumber: 1);
    expect(store.totalSamples, 0);
  });
}
