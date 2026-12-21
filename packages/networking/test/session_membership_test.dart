import 'dart:async';
import 'dart:math';

import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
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
    final ack = client.snapshots.firstWhere((s) => s.connected);
    await pair.serverSide.send(const ProtocolEnvelope(
        type: 'joined',
        seq: 1,
        sessionId: 'room',
        playerId: 'sam',
        payload: {'reconnectToken': 'token'}));
    await ack;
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
    final first = alex.snapshots.firstWhere((s) => s.privateView != null);
    final other = sam.snapshots.firstWhere((s) => s.privateView != null);
    room.startGame(random: Random(10));
    final held = (await first).privateView!.hand.map((c) => c.cardId).toSet();
    expect(held, isNotEmpty);
    expect((await other).privateView!.hand.any((c) => held.contains(c.cardId)),
        isFalse);
    final gone = room.lobbySnapshots
        .firstWhere((l) => l.eligiblePlayers(hostPlays: false).length == 1);
    await alex.disconnect();
    await gone;
    room.startGame(random: Random(20));
    final next =
        alex.snapshots.firstWhere((s) => s.publicView?.players.length == 2);
    await alex.connect(transport: attach());
    expect((await next).privateView, isNull);
  });
}
