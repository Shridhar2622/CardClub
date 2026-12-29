import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

class _RecordingSink implements LatencySink {
  @override
  bool enabled = true;

  final List<String> events = <String>[];
  int pingTimeouts = 0;

  @override
  void onMatchContext({
    required String sessionId,
    required bool isHost,
    int? matchNumber,
  }) {
    events.add('ctx:$sessionId:${isHost ? "H" : "G"}:$matchNumber');
  }

  @override
  void recordActionConfirmedUs(
    String actionType,
    int microseconds, {
    int? stateVersion,
  }) {
    events.add('confirm:$actionType');
  }

  @override
  void recordAppPingRttUs(int microseconds) {
    events.add('ping');
  }

  @override
  void recordGuestDecodeUs(int microseconds, {int? payloadBytes}) {
    events.add('decode');
  }

  @override
  void recordHostBroadcastUs(
    int microseconds, {
    required bool isLoopback,
    int? payloadBytes,
  }) {
    events.add('broadcast');
  }

  @override
  void recordHostValidationUs(int microseconds) {
    events.add('validate');
  }

  @override
  void recordOutgoingActionBytes(String actionType, int bytes) {}

  @override
  void recordActionTimeout() {}

  @override
  void recordPingTimeout() {
    pingTimeouts++;
  }
}

void main() {
  test(
    'matchNumber ignores failed startGame, stays stable on reconnect, and detects rematch even after missed opening turns',
    () async {
      final hostSink = _RecordingSink();
      final guestSink = _RecordingSink();

      final authority = await BluffSessionAuthority.start(
        bindNetwork: false,
        joinCode: '1234',
        sessionId: 'sess_m1',
        latencySink: hostSink,
      );
      addTearDown(authority.close);

      // Failed start (only 1 player) must NOT increment matchNumber.
      expect(authority.matchNumber, 0);
      expect(() => authority.startGame(), throwsStateError);
      expect(authority.matchNumber, 0);

      final hostLoop = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostLoop.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: '1234',
        isHost: true,
        latencySink: hostSink,
      );
      await hostClient.connect(
        transport: hostLoop.clientSide,
        playerId: BluffSessionAuthority.hostPlayerId,
        reconnectToken: authority.hostReconnectToken,
      );

      final guestPair1 = LoopbackTransportPair.create();
      authority.attachTransport(guestPair1.serverSide);
      final guestClient = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '1234',
        isHost: false,
        latencySink: guestSink,
      );
      await guestClient.connect(transport: guestPair1.clientSide);

      final guest3Pair = LoopbackTransportPair.create();
      authority.attachTransport(guest3Pair.serverSide);
      final guest3Client = BluffSessionClient(
        playerName: 'Guest3',
        joinCode: '1234',
        isHost: false,
      );
      await guest3Client.connect(transport: guest3Pair.clientSide);

      // First match starts -> matchNumber == 1
      authority.startGame(
        config: const BluffSessionConfig(
          fixedDistribution: true,
          cardsPerPlayer: 1,
          hostPlays: true,
        ),
        random: Random(1),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(authority.matchNumber, 1);
      expect(hostClient.currentSnapshot.matchNumber, 1);
      expect(guestClient.currentSnapshot.matchNumber, 1);
      expect(
        hostSink.events.firstWhere((e) => e.startsWith('ctx:sess_m1:H:1')),
        'ctx:sess_m1:H:1',
      );
      final ctxIndex = hostSink.events.indexOf('ctx:sess_m1:H:1');
      final bcastIndex = hostSink.events.indexOf('broadcast');
      expect(ctxIndex, lessThan(bcastIndex));

      // Finish Match 1 before returning to lobby
      final c1 = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [c1.cardId],
          declaredRank: c1.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await guestClient.sendAction(
        PassAction(playerId: guestClient.currentSnapshot.playerId),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await guest3Client.sendAction(
        PassAction(playerId: guest3Client.currentSnapshot.playerId),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Guest disconnects temporarily before rematch, misses Match 2 deal AND Turn 1
      await guestPair1.clientSide.close();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Host starts rematch -> matchNumber == 2, then plays Turn 1
      authority.returnToLobby();
      authority.startGame(random: Random(2));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(authority.matchNumber, 2);
      final card = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [card.cardId],
          declaredRank: card.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Guest reconnects to Match 2 after missing opening play
      final guestPair2 = LoopbackTransportPair.create();
      authority.attachTransport(guestPair2.serverSide);
      await guestClient.connect(
        transport: guestPair2.clientSide,
        playerId: guestClient.currentSnapshot.playerId,
        reconnectToken: guestClient.currentSnapshot.reconnectToken,
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(guestClient.currentSnapshot.matchNumber, 2);
      expect(guestClient.currentSnapshot.publicView!.isOpeningPlay, isFalse);
      expect(guestSink.events, contains('ctx:sess_m1:G:2'));

      // Stale state_update with matchNumber: 1 is ignored by guest
      final versionBeforeStale =
          guestClient.currentSnapshot.publicView!.stats.turns;
      await guestPair2.serverSide.send(
        ProtocolEnvelope(
          type: 'state_update',
          seq: 999,
          sessionId: authority.sessionId,
          playerId: guestClient.currentSnapshot.playerId,
          payload: <String, dynamic>{
            'version': 999,
            'matchNumber': 1,
            'publicView': guestClient.currentSnapshot.publicView!.toJson(),
            'gameLog': const <String>[],
          },
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(guestClient.currentSnapshot.matchNumber, 2);
      expect(
        guestClient.currentSnapshot.publicView!.stats.turns,
        versionBeforeStale,
      );
    },
  );

  test('legacy host omitting matchNumber does not crash client', () async {
    final pair = LoopbackTransportPair.create();
    final client = BluffSessionClient(playerName: 'Guest', joinCode: '1111');
    final connectFuture = client.connect(transport: pair.clientSide);

    await pair.serverSide.incoming.firstWhere((e) => e.type == 'join');
    await pair.serverSide.send(
      const ProtocolEnvelope(
        type: 'joined',
        seq: 1,
        sessionId: 'legacy_sess',
        playerId: 'p_2',
        payload: {'reconnectToken': 'tok', 'rejoined': false},
      ),
    );
    await pair.serverSide.send(
      const ProtocolEnvelope(
        type: 'lobby_update',
        seq: 2,
        sessionId: 'legacy_sess',
        playerId: 'p_2',
        payload: {
          'version': 1,
          'sessionId': 'legacy_sess',
          'joinCode': '1111',
          'hostPlayerId': 'p_1',
          'gameStarted': true,
          'players': [
            {
              'playerId': 'p_1',
              'name': 'Host',
              'isHost': true,
              'connected': true
            },
            {
              'playerId': 'p_2',
              'name': 'Guest',
              'isHost': false,
              'connected': true
            },
          ],
        },
      ),
    );
    await connectFuture;
    await pair.serverSide.send(
      ProtocolEnvelope(
        type: 'state_update',
        seq: 3,
        sessionId: 'legacy_sess',
        playerId: 'p_2',
        payload: <String, dynamic>{
          'version': 1,
          'publicView': BluffEngine.newGame(
            const BluffConfig(playerIds: <String>['p_1', 'p_2']),
            random: Random(1),
          ).publicView().toJson(),
          'gameLog': <String>[],
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(client.currentSnapshot.matchNumber, isNull);
    expect(client.currentSnapshot.publicView?.isOpeningPlay, isTrue);
  });
}
