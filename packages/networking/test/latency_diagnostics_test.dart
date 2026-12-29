import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

class _TestLatencySink implements LatencySink {
  _TestLatencySink({this.enabled = true});

  @override
  bool enabled;

  @override
  void onMatchContext({
    required String sessionId,
    required bool isHost,
    int? matchNumber,
  }) {}

  @override
  void recordActionTimeout() {}

  @override
  void recordPingTimeout() {}

  final List<int> hostValidationUs = <int>[];
  final List<({int us, bool isLoopback})> hostBroadcastUs =
      <({int us, bool isLoopback})>[];
  final List<int> pingRttUs = <int>[];
  final List<({int us, int? bytes})> guestDecodeUs = <({int us, int? bytes})>[];
  final List<({String actionType, int us, int? stateVersion})> confirmed =
      <({String actionType, int us, int? stateVersion})>[];
  final List<({String actionType, int bytes})> outgoingBytes =
      <({String actionType, int bytes})>[];

  @override
  void recordHostValidationUs(int microseconds) =>
      hostValidationUs.add(microseconds);

  @override
  void recordHostBroadcastUs(
    int microseconds, {
    required bool isLoopback,
    int? payloadBytes,
  }) =>
      hostBroadcastUs.add((us: microseconds, isLoopback: isLoopback));

  @override
  void recordAppPingRttUs(int microseconds) => pingRttUs.add(microseconds);

  @override
  void recordGuestDecodeUs(int microseconds, {int? payloadBytes}) =>
      guestDecodeUs.add((us: microseconds, bytes: payloadBytes));

  @override
  void recordActionConfirmedUs(
    String actionType,
    int microseconds, {
    int? stateVersion,
  }) =>
      confirmed.add((
        actionType: actionType,
        us: microseconds,
        stateVersion: stateVersion,
      ));

  @override
  void recordOutgoingActionBytes(String actionType, int bytes) =>
      outgoingBytes.add((actionType: actionType, bytes: bytes));
}

void main() {
  test('RollingLatencySeries bounds capacity and computes p50, p95, max', () {
    final series = RollingLatencySeries(capacity: 5);
    for (var i = 1; i <= 10; i++) {
      series.add(i.toDouble());
    }
    // Retained window: [6, 7, 8, 9, 10], totalCount: 10
    final summary = series.summarize();
    expect(summary.count, 10);
    expect(summary.p50, 8.0);
    expect(summary.p95, 10.0);
    expect(summary.max, 10.0);
  });

  test(
    'correlates exact ackSeq per player, separates action types, and measures ping RTT',
    () async {
      final hostSink = _TestLatencySink();
      final guestSink = _TestLatencySink();

      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        latencySink: hostSink,
      );
      addTearDown(authority.close);

      final hostPair = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostPair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: authority.joinCode,
        latencySink: hostSink,
      );
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        transport: hostPair.clientSide,
        playerId: BluffSessionAuthority.hostPlayerId,
        reconnectToken: authority.hostReconnectToken,
      );

      final guestClient = BluffSessionClient(
        playerName: 'Guest',
        joinCode: authority.joinCode,
        host: '127.0.0.1',
        port: authority.port,
        latencySink: guestSink,
      );
      addTearDown(guestClient.dispose);
      await guestClient.connect();

      authority.startGame(config: const BluffSessionConfig(hostPlays: true));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Guest runs ping probe without affecting gameplay state.
      final rttUs = await guestClient.sendPing();
      expect(rttUs, isNotNull);
      expect(rttUs!, greaterThanOrEqualTo(0));
      expect(guestSink.pingRttUs.length, 1);

      // Host plays first card (Play).
      final hostCard = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: hostClient.currentSnapshot.playerId,
          cardIds: <String>[hostCard.cardId],
          declaredRank: hostCard.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Guest passes (Pass).
      await guestClient.sendAction(
        PassAction(playerId: guestClient.currentSnapshot.playerId),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(
          hostSink.confirmed.map((e) => e.actionType), <String>['play_cards']);
      expect(guestSink.confirmed.map((e) => e.actionType), <String>['pass']);
      expect(hostSink.hostValidationUs.length, 2);
      expect(guestSink.guestDecodeUs.length, greaterThanOrEqualTo(3));
      expect(guestSink.guestDecodeUs.every((e) => (e.bytes ?? 0) > 0), isTrue);
      expect(guestSink.outgoingBytes.single.actionType, 'pass');
    },
  );

  test('disabled LatencySink records zero samples', () async {
    final disabledSink = _TestLatencySink(enabled: false);
    final authority = await BluffSessionAuthority.start(
      port: 0,
      hostName: 'Host',
      latencySink: disabledSink,
    );
    addTearDown(authority.close);

    final pair = LoopbackTransportPair.create();
    authority.attachHostLoopback(pair.serverSide);
    final hostClient = BluffSessionClient(
      playerName: 'Host',
      joinCode: authority.joinCode,
      latencySink: disabledSink,
    );
    addTearDown(hostClient.dispose);
    await hostClient.connect(
      transport: pair.clientSide,
      playerId: BluffSessionAuthority.hostPlayerId,
      reconnectToken: authority.hostReconnectToken,
    );

    final guest = BluffSessionClient(
      playerName: 'Guest',
      joinCode: authority.joinCode,
      host: '127.0.0.1',
      port: authority.port,
      latencySink: disabledSink,
    );
    addTearDown(guest.dispose);
    await guest.connect();

    authority.startGame(config: const BluffSessionConfig(hostPlays: true));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    final card = hostClient.currentSnapshot.privateView!.hand.first;
    await hostClient.sendAction(
      PlayCardsAction(
        playerId: hostClient.currentSnapshot.playerId,
        cardIds: <String>[card.cardId],
        declaredRank: card.rank,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(disabledSink.hostValidationUs, isEmpty);
    expect(disabledSink.hostBroadcastUs, isEmpty);
    expect(disabledSink.confirmed, isEmpty);
    expect(disabledSink.guestDecodeUs, isEmpty);
    expect(disabledSink.outgoingBytes, isEmpty);
  });

  test(
      'compatible with older host (no ack fields, ping unsupported) and cleans up on disconnect',
      () async {
    final sink = _TestLatencySink();
    final pair = LoopbackTransportPair.create();
    final serverSub = pair.serverSide.incoming.listen((env) async {
      switch (env.type) {
        case 'join':
          await pair.serverSide.send(
            const ProtocolEnvelope(
              type: 'joined',
              seq: 1,
              sessionId: 'sess_old',
              playerId: 'p_1',
              payload: <String, dynamic>{'reconnectToken': 'tok_1'},
            ),
          );
          await pair.serverSide.send(
            const ProtocolEnvelope(
              type: 'lobby_update',
              seq: 2,
              sessionId: 'sess_old',
              playerId: 'p_1',
              payload: <String, dynamic>{
                'version': 1,
                'joinCode': '1234',
                'hostPlayerId': 'host',
                'gameStarted': false,
                'players': <Map<String, dynamic>>[],
              },
            ),
          );
        case 'ping':
          await pair.serverSide.send(
            ProtocolEnvelope(
              type: 'error',
              seq: env.seq,
              sessionId: 'sess_old',
              playerId: 'p_1',
              payload: const <String, dynamic>{
                'code': 'UNKNOWN_TYPE',
                'message': 'Unsupported message type: ping',
              },
            ),
          );
      }
    });
    addTearDown(serverSub.cancel);

    final client = BluffSessionClient(
      playerName: 'Guest',
      joinCode: '1234',
      latencySink: sink,
    );
    addTearDown(client.dispose);
    await client.connect(
        transport: pair.clientSide, expectedSessionId: 'sess_old');

    final rtt =
        await client.sendPing(timeout: const Duration(milliseconds: 60));
    expect(rtt, isNull);
    expect(sink.pingRttUs, isEmpty);

    // Disconnect while a ping is in flight -> completes cleanly with null.
    final inFlightPing = client.sendPing(timeout: const Duration(seconds: 5));
    await client.disconnect();
    expect(await inFlightPing, isNull);
  });
}
