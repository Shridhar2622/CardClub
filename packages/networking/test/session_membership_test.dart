import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  test(
      'a repeated WebSocket move resyncs the sender without advancing play twice',
      () async {
    final server = await BluffSessionAuthority.start(port: 0);
    addTearDown(server.close);
    final wire = await WebSocketTransport.connect(
        host: InternetAddress.loopbackIPv4.address, port: server.port);
    addTearDown(wire.close);
    final joined = wire.incoming.firstWhere((e) => e.type == 'joined');
    await wire.send(ProtocolEnvelope(
        type: 'join',
        seq: 1,
        sessionId: server.sessionId,
        playerId: '',
        payload: {'joinCode': server.joinCode, 'playerName': 'Alex'}));
    final id = (await joined).playerId;
    final first = wire.incoming.firstWhere((e) => e.type == 'state_update');
    server.startGame(random: Random(33));
    final deal = await first;
    final hand = BluffPlayerView.fromJson(
            deal.payload['privateView'] as Map<String, dynamic>)
        .hand;
    final card = hand.first;
    final move = ProtocolEnvelope(
        type: 'action',
        seq: 2,
        sessionId: server.sessionId,
        playerId: id,
        payload: {
          'actionType': 'play_cards',
          'cardIds': [card.cardId],
          'declaredRank': card.rank.name
        });
    final replies = wire.incoming
        .where((e) => e.type == 'state_update' || e.type == 'error')
        .take(2)
        .toList();
    await wire.send(move);
    await wire.send(move);
    for (final response in await replies.timeout(const Duration(seconds: 5))) {
      expect(response.type, 'state_update');
      expect(response.payload['version'], (deal.payload['version'] as int) + 1);
      final view = BluffPlayerView.fromJson(
          response.payload['privateView'] as Map<String, dynamic>);
      expect(view.publicView.stats.turns, 1);
      expect(view.publicView.pileCount, 1);
      expect(view.hand, hasLength(hand.length - 1));
    }
  });
  test(
      'a lost connection after joined fails without waiting for the lobby timeout',
      () async {
    final pair = LoopbackTransportPair.create();
    final client = BluffSessionClient(playerName: 'Sam', joinCode: '1234');
    addTearDown(client.dispose);
    final request = pair.serverSide.incoming.first;
    final connecting = client.connect(transport: pair.clientSide);
    final rejected = expectLater(connecting, throwsStateError);
    await request;
    final ack = client.snapshots.firstWhere((s) => s.reconnectToken == 'token');
    await pair.serverSide.send(const ProtocolEnvelope(
        type: 'joined',
        seq: 1,
        sessionId: 'room',
        playerId: 'sam',
        payload: {'reconnectToken': 'token'}));
    expect((await ack).connected, isFalse, reason: 'Lobby is still pending');
    await pair.serverSide.close();
    await rejected.timeout(const Duration(seconds: 1));
    expect(client.currentSnapshot.connected, isFalse);
  });

  test('leaving during join cancels the handshake immediately', () async {
    final pair = LoopbackTransportPair.create();
    final client = BluffSessionClient(playerName: 'Sam', joinCode: '1234');
    addTearDown(client.dispose);
    addTearDown(pair.serverSide.close);
    final request = pair.serverSide.incoming.first;
    final cancelled = expectLater(
        client.connect(transport: pair.clientSide), throwsStateError);
    await request;
    await client.leave();
    await cancelled.timeout(const Duration(seconds: 1));
    expect(client.currentSnapshot.connected, isFalse);
  });
  late BluffSessionAuthority room;
  setUp(() async {
    room = await BluffSessionAuthority.start(bindNetwork: false);
    addTearDown(room.close);
  });

  LoopbackTransport attach() {
    final pair = LoopbackTransportPair.create();
    room.attachTransport(pair.serverSide);
    addTearDown(pair.clientSide.close);
    return pair.clientSide;
  }

  Future<BluffSessionClient> join(String name) async {
    final client =
        BluffSessionClient(playerName: name, joinCode: room.joinCode);
    addTearDown(client.dispose);
    await client.connect(transport: attach());
    return client;
  }

  test('retrying a join on one connection keeps one seat and token', () async {
    final wire = attach();
    final request = ProtocolEnvelope(
        type: 'join',
        seq: 1,
        sessionId: '',
        playerId: '',
        payload: {'joinCode': room.joinCode, 'playerName': 'Alex'});
    Future<ProtocolEnvelope> register() async {
      final response = wire.incoming.firstWhere((e) => e.type == 'joined');
      await wire.send(request);
      return response;
    }

    final first = await register();
    final version = room.currentLobby.version;
    final retry = await register();
    expect(retry.playerId, first.playerId);
    expect(retry.payload['reconnectToken'], first.payload['reconnectToken']);
    expect(room.currentLobby.version, version);
    expect(room.currentLobby.players, hasLength(2));
  });

  test('unregistered actions are rejected before game validation', () async {
    final wire = attach();
    final response = wire.incoming.first;
    await wire.send(ProtocolEnvelope(
        type: 'action',
        seq: 1,
        sessionId: room.sessionId,
        playerId: BluffSessionAuthority.hostPlayerId,
        payload: {'actionType': 'pass'}));
    expect((await response).payload['code'], 'UNAUTHORIZED');
  });

  test(
      'a replacement connection owns the seat after the previous client leaves',
      () async {
    final old = await join('Alex');
    final id = old.currentSnapshot.playerId;
    final replacement =
        BluffSessionClient(playerName: 'Alex', joinCode: room.joinCode);
    addTearDown(replacement.dispose);
    await replacement.connect(
        transport: attach(),
        playerId: id,
        reconnectToken: old.currentSnapshot.reconnectToken);
    await old.leave();
    await Future<void>.delayed(Duration.zero);
    expect(room.currentLobby.eligiblePlayers(hostPlays: false).single.playerId,
        id);
    await replacement.leave();
    await Future<void>.delayed(Duration.zero);
    expect(room.currentLobby.players, hasLength(1));
  });

  test('a public-only rematch snapshot clears the previous private hand',
      () async {
    final alex = await join('Alex');
    final sam = await join('Sam');
    final pat = await join('Pat');
    final first = alex.snapshots.firstWhere((s) => s.privateView != null);
    final other = sam.snapshots.firstWhere((s) => s.privateView != null);
    room.startGame(
      config: const BluffSessionConfig(
        hostPlays: false,
        fixedDistribution: true,
        cardsPerPlayer: 1,
      ),
      random: Random(10),
    );
    final alexSnap = await first;
    final held = alexSnap.privateView!.hand.map((c) => c.cardId).toSet();
    expect(held, isNotEmpty);
    expect((await other).privateView!.hand.any((c) => held.contains(c.cardId)),
        isFalse);
    await alex.sendAction(
      PlayCardsAction(
        playerId: alexSnap.playerId,
        cardIds: [alexSnap.privateView!.hand.first.cardId],
        declaredRank: alexSnap.privateView!.hand.first.rank,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await sam.sendAction(PassAction(playerId: sam.currentSnapshot.playerId));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await pat.sendAction(PassAction(playerId: pat.currentSnapshot.playerId));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final gone = room.lobbySnapshots
        .firstWhere((l) => l.eligiblePlayers(hostPlays: false).length == 2);
    await alex.disconnect();
    await gone;
    room.returnToLobby();
    room.startGame(random: Random(20));
    final next =
        alex.snapshots.firstWhere((s) => s.publicView?.players.length == 2);
    await alex.connect(transport: attach());
    expect((await next).privateView, isNull);
  });
}
