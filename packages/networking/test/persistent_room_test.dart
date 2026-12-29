import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  test(
    'consecutive rematches preserve room/tokens/connections, reset hands/stats, and block startGame during active match',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '5511',
      );
      addTearDown(authority.close);

      final hostPair = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostPair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: '5511',
        isHost: true,
      );
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        transport: hostPair.clientSide,
        expectedSessionId: authority.sessionId,
      );

      final guest = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '5511',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest.dispose);
      await guest.connect(expectedSessionId: authority.sessionId);

      final guestId = guest.currentSnapshot.playerId;
      final guestToken = guest.currentSnapshot.reconnectToken;

      const cfg = BluffSessionConfig(
        deckCount: 1,
        fixedDistribution: true,
        cardsPerPlayer: 1,
        direction: TurnDirection.clockwise,
        hostPlays: true,
      );

      // Match 1
      authority.startGame(config: cfg, random: Random(7));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(authority.matchNumber, 1);
      expect(guest.currentSnapshot.matchNumber, 1);

      // Starting another match while Match 1 is active is rejected.
      expect(() => authority.startGame(config: cfg), throwsStateError);

      // Finish Match 1: whoever plays their only card, other passes -> winner.
      final hostCard = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [hostCard.cardId],
          declaredRank: hostCard.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await guest.sendAction(PassAction(playerId: guestId));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(
        guest.currentSnapshot.publicView?.winnerPlayerId,
        BluffSessionAuthority.hostPlayerId,
      );

      // Match 2 (Play Again without reconnecting)
      authority.startGame(config: cfg, random: Random(99));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(authority.matchNumber, 2);
      expect(guest.currentSnapshot.matchNumber, 2);
      expect(guest.currentSnapshot.playerId, guestId);
      expect(guest.currentSnapshot.reconnectToken, guestToken);
      expect(guest.currentSnapshot.publicView?.winnerPlayerId, isNull);
      expect(guest.currentSnapshot.publicView?.stats.turns, 0);
      expect(guest.currentSnapshot.privateView?.hand.length, 1);
      // Private-state isolation: guest hand never contains host's cards.
      final hostIds = hostClient.currentSnapshot.privateView!.hand
          .map((c) => c.cardId)
          .toSet();
      final guestIds =
          guest.currentSnapshot.privateView!.hand.map((c) => c.cardId).toSet();
      expect(hostIds.intersection(guestIds), isEmpty);
    },
  );

  test(
    'match isolation rejects stale/malformed/missing matchNumber on rematches and actions in lobby',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '5522',
      );
      addTearDown(authority.close);

      final hostPair = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostPair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: '5522',
        isHost: true,
      );
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        transport: hostPair.clientSide,
        expectedSessionId: authority.sessionId,
      );

      // Raw guest transport to send crafted action payloads directly.
      final raw = await WebSocketTransport.connect(
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(raw.close);
      final errors = <ProtocolEnvelope>[];
      final joinedCompleter = Completer<String>();
      final sub = raw.incoming.listen((env) {
        if (env.type == 'joined' && !joinedCompleter.isCompleted) {
          joinedCompleter.complete(env.playerId);
        } else if (env.type == 'error') {
          errors.add(env);
        }
      });
      addTearDown(sub.cancel);

      await raw.send(
        ProtocolEnvelope(
          type: 'join',
          seq: 1,
          sessionId: authority.sessionId,
          playerId: '',
          payload: const {'playerName': 'Raw', 'joinCode': '5522'},
        ),
      );
      final rawId = await joinedCompleter.future;

      const cfg = BluffSessionConfig(
        deckCount: 1,
        fixedDistribution: true,
        cardsPerPlayer: 1,
        hostPlays: true,
      );
      authority.startGame(config: cfg, random: Random(1));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Action in Match 1 without matchNumber (legacy) is not rejected as STALE_MATCH.
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 2,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {
            'actionType': 'pass'
          }, // illegal on empty pile, not stale
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(errors.last.payload['code'], 'INVALID_ACTION');

      // Finish Match 1 and start Match 2.
      final hostCard = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [hostCard.cardId],
          declaredRank: hostCard.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 3,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {'matchNumber': 1, 'actionType': 'pass'},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      authority.startGame(config: cfg, random: Random(2));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      errors.clear();

      // Delayed action with matchNumber=1 during Match 2 -> STALE_MATCH.
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 4,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {'matchNumber': 1, 'actionType': 'pass'},
        ),
      );
      // Missing matchNumber during Match 2 -> STALE_MATCH.
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 5,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {'actionType': 'pass'},
        ),
      );
      // Malformed matchNumber -> MALFORMED_ACTION.
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 6,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {'matchNumber': 0, 'actionType': 'pass'},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(errors.map((e) => e.payload['code']).toList(), const [
        'STALE_MATCH',
        'STALE_MATCH',
        'MALFORMED_ACTION',
      ]);

      // returnToLobby is blocked while Match 2 is active.
      expect(() => authority.returnToLobby(), throwsStateError);

      // Finish Match 2, then return to lobby.
      final hostCard2 = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [hostCard2.cardId],
          declaredRank: hostCard2.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 7,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {'matchNumber': 2, 'actionType': 'pass'},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Returning to lobby rejects actions with GAME_NOT_STARTED.
      authority.returnToLobby();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await raw.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 8,
          sessionId: authority.sessionId,
          playerId: rawId,
          payload: const {'matchNumber': 2, 'actionType': 'pass'},
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(errors.last.payload['code'], 'GAME_NOT_STARTED');
    },
  );

  test(
    'returnToLobby is idempotent, allows late joining & eligibility recalculation, recovers disconnected guests cleanly, and ignores stale state_update',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '5533',
      );
      addTearDown(authority.close);

      final hostPair = LoopbackTransportPair.create();
      authority.attachHostLoopback(hostPair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: '5533',
        isHost: true,
      );
      addTearDown(hostClient.dispose);
      await hostClient.connect(
        transport: hostPair.clientSide,
        expectedSessionId: authority.sessionId,
      );

      final guest1 = BluffSessionClient(
        playerName: 'Guest1',
        joinCode: '5533',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest1.dispose);
      await guest1.connect(expectedSessionId: authority.sessionId);

      const cfg = BluffSessionConfig(
        deckCount: 1,
        fixedDistribution: true,
        cardsPerPlayer: 1,
        hostPlays: true,
      );
      authority.startGame(config: cfg, random: Random(5));
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Finish Match 1 before returning to lobby.
      final hostCard = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [hostCard.cardId],
          declaredRank: hostCard.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await guest1
          .sendAction(PassAction(playerId: guest1.currentSnapshot.playerId));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Guest1 disconnects before host returns to lobby (misses return_to_lobby).
      final g1Id = guest1.currentSnapshot.playerId;
      final g1Token = guest1.currentSnapshot.reconnectToken!;
      await guest1.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      authority.returnToLobby();
      final lobbyVerAfterReturn = authority.currentLobby.version;
      // Calling returnToLobby again is a no-op (idempotent).
      authority.returnToLobby();
      expect(authority.currentLobby.version, lobbyVerAfterReturn);

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(hostClient.currentSnapshot.gameStarted, isFalse);
      expect(hostClient.currentSnapshot.publicView, isNull);
      expect(hostClient.currentSnapshot.privateView, isNull);

      // Guest1 reconnects while in lobby -> receives gameStarted=false & null views.
      await guest1.connect(
        expectedSessionId: authority.sessionId,
        playerId: g1Id,
        reconnectToken: g1Token,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(guest1.currentSnapshot.gameStarted, isFalse);
      expect(guest1.currentSnapshot.publicView, isNull);

      // New player Guest2 can join between matches without creating a new server.
      final guest2 = BluffSessionClient(
        playerName: 'Guest2',
        joinCode: '5533',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest2.dispose);
      await guest2.connect(expectedSessionId: authority.sessionId);
      expect(authority.currentLobby.players.length, 3);

      // Guest1 disconnects; eligibility recalculates (Host + Guest2 = 2).
      await guest1.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(authority.canStartGame(config: cfg).canStart, isTrue);

      authority.startGame(config: cfg, random: Random(6));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(guest2.currentSnapshot.matchNumber, 2);
      expect(guest2.currentSnapshot.privateView?.hand.length, 1);

      // Stale state_update from Match 1 pushed to a client in lobby must be ignored.
      final pair = LoopbackTransportPair.create();
      addTearDown(pair.clientSide.close);
      addTearDown(pair.serverSide.close);
      final staleCheck = BluffSessionClient(
        playerName: 'Stale',
        joinCode: '5533',
      );
      addTearDown(staleCheck.dispose);
      final connectFut = staleCheck.connect(transport: pair.clientSide);
      await pair.serverSide.incoming.first;
      await pair.serverSide.send(
        const ProtocolEnvelope(
          type: 'joined',
          seq: 1,
          sessionId: 's_stale',
          playerId: 'p_s',
          payload: {'reconnectToken': 'tok', 'rejoined': false},
        ),
      );
      await pair.serverSide.send(
        ProtocolEnvelope(
          type: 'lobby_update',
          seq: 2,
          sessionId: 's_stale',
          playerId: 'p_s',
          payload: const LobbySnapshot(
            version: 1,
            sessionId: 's_stale',
            joinCode: '5533',
            hostPlayerId: 'host',
            gameStarted: false,
            players: [],
          ).toPayloadJson(),
        ),
      );
      await connectFut;
      await pair.serverSide.send(
        ProtocolEnvelope(
          type: 'state_update',
          seq: 3,
          sessionId: 's_stale',
          playerId: 'p_s',
          payload: {
            'version': 1,
            'matchNumber': 1,
            'publicView': BluffEngine.newGame(
              const BluffConfig(playerIds: ['a', 'b']),
              random: Random(1),
            ).publicView().toJson(),
            'gameLog': const <String>[],
          },
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(staleCheck.currentSnapshot.publicView, isNull);
    },
  );

  test(
    'endRoom notifies connected guests with room_closed and closes transports gracefully',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
        joinCode: '5544',
      );
      addTearDown(authority.close);

      final guest = BluffSessionClient(
        playerName: 'Guest',
        joinCode: '5544',
        host: InternetAddress.loopbackIPv4.address,
        port: authority.port,
      );
      addTearDown(guest.dispose);
      await guest.connect(expectedSessionId: authority.sessionId);

      await authority.endRoom();
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(guest.currentSnapshot.roomClosed, isTrue);
      expect(guest.currentSnapshot.connected, isFalse);
      expect(guest.currentSnapshot.errorMessage, 'Host ended the room.');
    },
  );
}
