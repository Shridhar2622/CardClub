import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  test('lobby sync: Player B joins Host A, both see identical lobby membership',
      () async {
    final authority = await BluffSessionAuthority.start(
      port: 0,
      hostName: 'Host A',
      joinCode: '4829',
    );
    addTearDown(authority.close);

    final hostPair = LoopbackTransportPair.create();
    authority.attachHostLoopback(hostPair.serverSide);
    // Host joins via loopback using its reserved token
    await hostPair.clientSide.send(
      ProtocolEnvelope(
        type: 'join',
        seq: 1,
        sessionId: authority.sessionId,
        playerId: BluffSessionAuthority.hostPlayerId,
        payload: <String, dynamic>{
          'playerName': 'Host A',
          'joinCode': authority.joinCode,
          'reconnectToken': authority.hostReconnectToken,
        },
      ),
    );

    final hostLobbyEvents = <LobbySnapshot>[];
    final sub = hostPair.clientSide.incoming
        .where((e) => e.type == 'lobby_update')
        .listen(
          (e) => hostLobbyEvents.add(
            LobbySnapshot.fromJson(e.payload, sessionId: e.sessionId),
          ),
        );
    addTearDown(sub.cancel);

    final playerB = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'Player B',
      joinCode: '4829',
    );
    addTearDown(playerB.dispose);
    await playerB.connect();
    await Future<void>.delayed(const Duration(milliseconds: 40));

    // Host A and Player B both see Host A + Player B
    expect(authority.currentLobby.players.length, equals(2));
    expect(hostLobbyEvents.last.players.map((p) => p.name),
        equals(<String>['Host A', 'Player B']));
    expect(
      playerB.currentSnapshot.lobby?.players.map((p) => p.name),
      equals(<String>['Host A', 'Player B']),
    );
  });

  test(
      'player counting: Host-playing counts Host A + Player B = 2; Dedicated excludes host',
      () async {
    final authority = await BluffSessionAuthority.start(
      port: 0,
      hostName: 'Host A',
      joinCode: '1111',
    );
    addTearDown(authority.close);

    // Only 1 player (Host A): cannot start in either mode
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: true))
          .canStart,
      isFalse,
    );
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: false))
          .canStart,
      isFalse,
    );

    final playerB = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'Player B',
      joinCode: '1111',
    );
    addTearDown(playerB.dispose);
    await playerB.connect();

    // Host-playing (Arrangement A): Host A + Player B = 2 -> CAN start
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: true))
          .canStart,
      isTrue,
    );
    // Dedicated-table (Arrangement B): only Player B = 1 -> CANNOT start
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: false))
          .canStart,
      isFalse,
    );

    final playerC = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'Player C',
      joinCode: '1111',
    );
    addTearDown(playerC.dispose);
    await playerC.connect();

    // Dedicated-table (Arrangement B): Player B + Player C = 2 -> CAN start
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: false))
          .canStart,
      isTrue,
    );
  });

  test(
      'disconnect updates lobby & eligibility; reconnect does not duplicate player',
      () async {
    final authority = await BluffSessionAuthority.start(
      port: 0,
      hostName: 'Host A',
      joinCode: '2222',
    );
    addTearDown(authority.close);

    final playerB = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'Player B',
      joinCode: '2222',
    );
    addTearDown(playerB.dispose);
    await playerB.connect();

    final originalId = playerB.currentSnapshot.playerId;
    expect(authority.currentLobby.players.length, equals(2));
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: true))
          .canStart,
      isTrue,
    );

    // Disconnect Player B -> lobby updates, Start Game becomes disabled
    await playerB.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(authority.currentLobby.players.length, equals(2));
    expect(
      authority.currentLobby.eligiblePlayers(hostPlays: true).length,
      equals(1),
    );
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: true))
          .canStart,
      isFalse,
    );

    // Reconnect Player B -> same playerId, no duplicate!
    await playerB.connect();
    await Future<void>.delayed(const Duration(milliseconds: 40));

    expect(authority.currentLobby.players.length, equals(2));
    expect(playerB.currentSnapshot.playerId, equals(originalId));
    expect(
      authority
          .canStartGame(config: const BluffSessionConfig(hostPlays: true))
          .canStart,
      isTrue,
    );
  });

  test(
      'full multiplayer Bluff round: Mode 1 host + Player B, actions, privacy, and duplicate seq',
      () async {
    final authority = await BluffSessionAuthority.start(
      port: 0,
      hostName: 'Host A',
      joinCode: '3333',
    );
    addTearDown(authority.close);

    // Connect host via LoopbackTransport using BluffSessionClient
    final hostPair = LoopbackTransportPair.create();
    authority.attachHostLoopback(hostPair.serverSide);
    final hostClient = BluffSessionClient(
      playerName: 'Host A',
      joinCode: '3333',
    );
    addTearDown(hostClient.dispose);

    // Pre-populate host identity by sending initial join with host token
    // (or connecting directly via LoopbackTransport):
    await hostPair.clientSide.send(
      ProtocolEnvelope(
        type: 'join',
        seq: 1,
        sessionId: authority.sessionId,
        playerId: BluffSessionAuthority.hostPlayerId,
        payload: <String, dynamic>{
          'playerName': 'Host A',
          'joinCode': '3333',
          'reconnectToken': authority.hostReconnectToken,
        },
      ),
    );

    final hostStates = <ProtocolEnvelope>[];
    final hostSub = hostPair.clientSide.incoming.listen(hostStates.add);
    addTearDown(hostSub.cancel);

    final playerB = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'Player B',
      joinCode: '3333',
    );
    addTearDown(playerB.dispose);
    await playerB.connect();

    Future<void> waitForTurn(int turn) async {
      bool matches(BluffClientSnapshot s) => s.publicView?.stats.turns == turn;
      if (!matches(playerB.currentSnapshot)) {
        await playerB.snapshots
            .firstWhere(matches)
            .timeout(const Duration(seconds: 5));
      }
    }

    authority.startGame(
      config: const BluffSessionConfig(hostPlays: true),
      random: Random(99),
    );
    await waitForTurn(0);

    final hostStateMsg = hostStates.lastWhere((e) => e.type == 'state_update');
    final hostPrivate = BluffPlayerView.fromJson(
      hostStateMsg.payload['privateView'] as Map<String, dynamic>,
    );
    final bPrivate = playerB.currentSnapshot.privateView!;

    expect(hostPrivate.hand.length, equals(26));
    expect(bPrivate.hand.length, equals(26));

    // Privacy check: Player B's privateView JSON never contains any of Host A's cards
    final bJson = jsonEncode(bPrivate.toJson());
    for (final c in hostPrivate.hand) {
      expect(bJson.contains(c.cardId), isFalse);
    }

    // Host A plays 1 card via LoopbackTransport
    final playedCard = hostPrivate.hand.first;
    await hostPair.clientSide.send(
      ProtocolEnvelope(
        type: 'action',
        seq: 2,
        sessionId: authority.sessionId,
        playerId: BluffSessionAuthority.hostPlayerId,
        payload: <String, dynamic>{
          'actionType': 'play_cards',
          'cardIds': <String>[playedCard.cardId],
          'declaredRank': playedCard.rank.name,
        },
      ),
    );
    await waitForTurn(1);

    expect(playerB.currentSnapshot.publicView?.pileCount, equals(1));
    expect(playerB.currentSnapshot.publicView?.currentTurnPlayerId,
        equals(playerB.currentSnapshot.playerId));

    // The reveal is delivered only to the challenger.
    await playerB.sendAction(
      ChallengeAction(playerId: playerB.currentSnapshot.playerId),
    );
    await waitForTurn(2);

    // Player B (challenger) receives reveal; Host A does NOT!
    expect(
      playerB.currentSnapshot.privateView?.lastChallengeReveal?.revealedCards
          .map((c) => c.cardId),
      contains(playedCard.cardId),
    );
    final hostLatest = BluffPlayerView.fromJson(
      hostStates
          .lastWhere((e) => e.type == 'state_update')
          .payload['privateView'] as Map<String, dynamic>,
    );
    expect(hostLatest.lastChallengeReveal, isNull);
    expect(
        hostLatest
            .publicView.stats.challenges[playerB.currentSnapshot.playerId],
        1);
    await hostPair.clientSide.send(ProtocolEnvelope(
      type: 'action',
      seq: 3,
      sessionId: authority.sessionId,
      playerId: BluffSessionAuthority.hostPlayerId,
      payload: <String, dynamic>{
        'actionType': 'play_cards',
        'cardIds': hostLatest.hand.map((c) => c.cardId).toList(),
        'declaredRank': hostLatest.hand.first.rank.name
      },
    ));
    await waitForTurn(3);
    await playerB
        .sendAction(PassAction(playerId: playerB.currentSnapshot.playerId));
    await waitForTurn(4);
    final result = playerB.currentSnapshot.publicView!;
    expect(result.winnerPlayerId, BluffSessionAuthority.hostPlayerId);
    expect(result.stats.turns, 4);
    expect(result.stats.largestPile, 25);
    expect(result.durationMs, greaterThan(0));
    expect(playerB.currentSnapshot.privateView!.publicView.durationMs,
        result.durationMs);
    authority.startGame(random: Random(33));
    await waitForTurn(0);
    expect(playerB.currentSnapshot.publicView!.stats.turns, 0);
    expect(playerB.currentSnapshot.publicView!.durationMs, isNull);
  });

  test(
      'Mode 2 dedicated host receives publicView only (no private hand) and cannot act',
      () async {
    final authority = await BluffSessionAuthority.start(
      port: 0,
      hostName: 'MasterTable',
      joinCode: '4444',
    );
    addTearDown(authority.close);

    final hostPair = LoopbackTransportPair.create();
    authority.attachHostLoopback(hostPair.serverSide);
    await hostPair.clientSide.send(
      ProtocolEnvelope(
        type: 'join',
        seq: 1,
        sessionId: authority.sessionId,
        playerId: BluffSessionAuthority.hostPlayerId,
        payload: <String, dynamic>{
          'playerName': 'MasterTable',
          'joinCode': '4444',
          'reconnectToken': authority.hostReconnectToken,
        },
      ),
    );
    final hostMessages = <ProtocolEnvelope>[];
    final sub = hostPair.clientSide.incoming.listen(hostMessages.add);
    addTearDown(sub.cancel);

    final p1 = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'P1',
      joinCode: '4444',
    );
    final p2 = BluffSessionClient(
      host: '127.0.0.1',
      port: authority.port,
      playerName: 'P2',
      joinCode: '4444',
    );
    addTearDown(p1.dispose);
    addTearDown(p2.dispose);
    await p1.connect();
    await p2.connect();

    authority.startGame(
      config: const BluffSessionConfig(hostPlays: false),
      random: Random(12),
    );
    await Future<void>.delayed(const Duration(milliseconds: 60));

    final hostState = hostMessages.lastWhere((e) => e.type == 'state_update');
    expect(hostState.payload['privateView'], isNull);
    final pub = BluffPublicView.fromJson(
      hostState.payload['publicView'] as Map<String, dynamic>,
    );
    expect(pub.playerIds, isNot(contains(BluffSessionAuthority.hostPlayerId)));
    expect(pub.playerIds.length, equals(2));
  });

  test('WebSocketTransport.connect times out cleanly on unreachable host',
      () async {
    // 192.0.2.1 (TEST-NET-1) is non-routable; should time out at ~200ms, not 60s.
    await expectLater(
      WebSocketTransport.connect(
        host: '192.0.2.1',
        port: 8765,
        timeout: const Duration(milliseconds: 200),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test(
    'authority exposes 0.0.0.0 boundAddress and client records all 7 diagnostic stages',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '5555',
      );
      addTearDown(authority.close);

      expect(authority.boundAddress, equals('0.0.0.0'));
      expect(authority.port, greaterThan(0));

      final client = BluffSessionClient(
        host: '127.0.0.1',
        port: authority.port,
        playerName: 'Tester',
        joinCode: '5555',
      );
      addTearDown(client.dispose);
      await client.connect();

      final stages =
          client.currentSnapshot.diagnostics.map((d) => d.stage).toList();
      expect(
        stages,
        equals(<ConnectionStage>[
          ConnectionStage.hostDiscovery,
          ConnectionStage.tcpConnect,
          ConnectionStage.webSocketHandshake,
          ConnectionStage.joinSend,
          ConnectionStage.joinAck,
          ConnectionStage.sessionRegistration,
          ConnectionStage.lobbyUpdateReceived,
        ]),
      );
      expect(client.currentSnapshot.diagnostics.every((d) => d.ok), isTrue);
    },
  );
}
