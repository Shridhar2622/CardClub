import 'dart:convert';
import 'dart:math';

import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

typedef _Guest = ({GameTransport wire, ProtocolEnvelope joined});

Future<_Guest> _joinGuest(
  BluffSessionAuthority room,
  String name,
) async {
  final pair = LoopbackTransportPair.create();
  room.attachTransport(pair.serverSide);
  final joined = pair.clientSide.incoming.firstWhere((e) => e.type == 'joined');
  await pair.clientSide.send(
    ProtocolEnvelope(
      type: 'join',
      seq: 1,
      sessionId: room.sessionId,
      playerId: '',
      payload: {'playerName': name, 'joinCode': room.joinCode},
    ),
  );
  return (wire: pair.clientSide, joined: await joined);
}

BluffPlayerView _decodeView(ProtocolEnvelope e) {
  final data = jsonDecode(jsonEncode(e.payload)) as Map<String, dynamic>;
  return BluffPlayerView.fromJson(
    data['privateView'] as Map<String, dynamic>,
    table: BluffPublicView.fromJson(data['publicView'] as Map<String, dynamic>),
  );
}

void main() {
  test(
    '3L.11: state_update, spectator view, and reconnect omit opponent cardCount while preserving play counts and completion',
    () async {
      final room = await BluffSessionAuthority.start(
        bindNetwork: false,
        joinCode: '0456',
        sessionId: 'sess_3l11',
      );
      addTearDown(room.close);

      final hostLoop = LoopbackTransportPair.create();
      room.attachHostLoopback(hostLoop.serverSide);
      final hostJoinedFuture = hostLoop.clientSide.incoming.firstWhere(
        (e) => e.type == 'joined',
      );
      await hostLoop.clientSide.send(
        ProtocolEnvelope(
          type: 'join',
          seq: 1,
          sessionId: room.sessionId,
          playerId: '',
          payload: {
            'playerName': 'Host A',
            'joinCode': room.joinCode,
            'reconnectToken': room.hostReconnectToken,
          },
        ),
      );
      final hostJoined = await hostJoinedFuture;
      final guestB = await _joinGuest(room, 'Guest B');

      final hostUpdates = hostLoop.clientSide.incoming
          .where((e) => e.type == 'state_update')
          .asBroadcastStream();
      final guestUpdates = guestB.wire.incoming
          .where((e) => e.type == 'state_update')
          .asBroadcastStream();

      final dealA = hostUpdates.first;
      final dealB = guestUpdates.first;
      room.startGame(
        config: const BluffSessionConfig(
          deckCount: 1,
          fixedDistribution: true,
          cardsPerPlayer: 2,
        ),
        random: Random(7),
      );
      final envA = await dealA;
      final envB = await dealB;

      // Neither A nor B receives any cardCount in serialized publicView.players
      for (final env in [envA, envB]) {
        final pubMap = env.payload['publicView'] as Map<String, dynamic>;
        final players =
            (pubMap['players'] as List).cast<Map<String, dynamic>>();
        for (final p in players) {
          expect(p.containsKey('cardCount'), isFalse);
        }
        final decoded = _decodeView(env);
        expect(decoded.publicView.players.every((p) => p.cardCount == null),
            isTrue);
      }

      // Re-encoded publicView (as sent to dedicated tables / spectators) omits cardCount
      final spectatorPub = _decodeView(envA).publicView.toJson();
      for (final p
          in (spectatorPub['players'] as List).cast<Map<String, dynamic>>()) {
        expect(p.containsKey('cardCount'), isFalse);
      }

      final viewA = _decodeView(envA);
      final viewB = _decodeView(envB);
      expect(viewA.hand.length, 2);
      expect(viewB.hand.length, 2);

      // A plays 1 card (truthful) -> public lastPlayCount & pileCount are preserved
      final playA1 = hostUpdates.first;
      final playB1 = guestUpdates.first;
      await hostLoop.clientSide.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 2,
          sessionId: room.sessionId,
          playerId: hostJoined.playerId,
          payload: {
            'actionType': 'play_cards',
            'cardIds': [viewA.hand.first.cardId],
            'declaredRank': viewA.hand.first.rank.name,
          },
        ),
      );
      final afterPlayA = _decodeView(await playA1);
      final afterPlayB = _decodeView(await playB1);
      expect(afterPlayA.hand.length, 1);
      expect(afterPlayB.hand.length, 2);
      expect(afterPlayB.publicView.lastPlayCount, 1);
      expect(afterPlayB.publicView.pileCount, 1);

      // B challenges A's truthful play -> B collects the 1 card, updating B's private count to 3
      final chalA = hostUpdates.first;
      final chalB = guestUpdates.first;
      await guestB.wire.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 2,
          sessionId: room.sessionId,
          playerId: guestB.joined.playerId,
          payload: {'actionType': 'challenge'},
        ),
      );
      final afterChalA = _decodeView(await chalA);
      final afterChalB = _decodeView(await chalB);
      expect(afterChalB.hand.length, 3);
      expect(afterChalA.hand.length, 1);
      expect(afterChalA.publicView.pileCount, 0);
      expect(afterChalA.publicView.lastChallengeSummary?.pileSizeCollected, 1);

      // Reconnect preserves privacy (no opponent cardCount) and private hand length
      final reconnectLoop = LoopbackTransportPair.create();
      room.attachTransport(reconnectLoop.serverSide);
      final reconnectedFuture = reconnectLoop.clientSide.incoming.firstWhere(
        (e) => e.type == 'state_update',
      );
      await reconnectLoop.clientSide.send(
        ProtocolEnvelope(
          type: 'join',
          seq: 1,
          sessionId: room.sessionId,
          playerId: guestB.joined.playerId,
          payload: {
            'playerName': 'Guest B',
            'joinCode': room.joinCode,
            'reconnectToken': guestB.joined.payload['reconnectToken'],
          },
        ),
      );
      final reconnectedEnv = await reconnectedFuture;
      final reconnectedView = _decodeView(reconnectedEnv);
      expect(reconnectedView.hand.length, 3);
      expect(
        reconnectedView.publicView.players.every((p) => p.cardCount == null),
        isTrue,
      );

      // A plays final card -> B passes -> A wins (last-card challenge window + completion)
      final winA = hostUpdates.first;
      await hostLoop.clientSide.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 3,
          sessionId: room.sessionId,
          playerId: hostJoined.playerId,
          payload: {
            'actionType': 'play_cards',
            'cardIds': [afterChalA.hand.first.cardId],
            'declaredRank': afterChalA.hand.first.rank.name,
          },
        ),
      );
      await winA;
      final winPassA = hostUpdates.first;
      await reconnectLoop.clientSide.send(
        ProtocolEnvelope(
          type: 'action',
          seq: 3,
          sessionId: room.sessionId,
          playerId: guestB.joined.playerId,
          payload: {'actionType': 'pass'},
        ),
      );
      final finalView = _decodeView(await winPassA);
      expect(finalView.publicView.winnerPlayerId, hostJoined.playerId);
    },
  );
}
