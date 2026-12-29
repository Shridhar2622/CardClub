import 'dart:convert';
import 'dart:math';

import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

typedef _Seat = ({GameTransport wire, ProtocolEnvelope joined});

Future<_Seat> _join(BluffSessionAuthority room, {bool compact = true}) async {
  final pair = LoopbackTransportPair.create();
  room.attachTransport(pair.serverSide);
  final wire = pair.clientSide;
  final joined = wire.incoming.firstWhere((e) => e.type == 'joined');
  await wire.send(ProtocolEnvelope(
      type: 'join',
      seq: 1,
      sessionId: room.sessionId,
      playerId: '',
      payload: {
        'playerName': 'Guest',
        'joinCode': room.joinCode,
        if (compact) 'singlePublicView': true,
      }));
  return (wire: wire, joined: await joined);
}

Future<ProtocolEnvelope> _next(GameTransport wire) => wire.incoming
    .firstWhere((e) => e.type == 'state_update')
    .timeout(const Duration(seconds: 2));

Future<void> _move(_Seat seat, Map<String, dynamic> payload) =>
    seat.wire.send(ProtocolEnvelope(
        type: 'action',
        seq: 2,
        sessionId: seat.joined.sessionId,
        playerId: seat.joined.playerId,
        payload: payload));

BluffPlayerView _decode(ProtocolEnvelope e) {
  final data = jsonDecode(jsonEncode(e.payload)) as Map<String, dynamic>;
  return BluffPlayerView.fromJson(data['privateView'] as Map<String, dynamic>,
      table:
          BluffPublicView.fromJson(data['publicView'] as Map<String, dynamic>));
}

void _compare(List<ProtocolEnvelope> batch, String phase) {
  int compact = 0, legacy = 0;
  final ids = <String>{};
  for (final e in batch) {
    final view = _decode(e);
    expect(view.playerId, e.playerId);
    for (final card in view.hand) {
      expect(ids.add(card.cardId), isTrue);
    }
    final private = e.payload['privateView'] as Map<String, dynamic>;
    expect(private, isNot(contains('publicView')));
    final original = {
      ...e.toJson(),
      'payload': {...e.payload, 'privateView': view.toJson()}
    };
    expect(view.toJson(), {...private, 'publicView': e.payload['publicView']});
    compact += utf8.encode(jsonEncode(e.toJson())).length;
    legacy += utf8.encode(jsonEncode(original)).length;
  }
  expect(compact, lessThan(legacy * .76),
      reason: '$phase serialized bytes: $legacy -> $compact');
}

void main() {
  for (final players in [4, 6]) {
    test('$players seats preserve private projections and shrink full updates',
        () async {
      final room = await BluffSessionAuthority.start(
          bindNetwork: false, joinCode: '0123', sessionId: 'sess_123456');
      addTearDown(room.close);
      final guests = [for (var i = 1; i < players; i++) await _join(room)];
      Future<List<ProtocolEnvelope>> next() =>
          Future.wait(guests.map((s) => _next(s.wire)));
      final deal = next();
      room.startGame(random: Random(42));
      final opening = await deal;
      _compare(opening, '$players deal');
      final card = _decode(opening.first).hand.first;
      final played = next();
      await _move(guests.first, {
        'actionType': 'play_cards',
        'cardIds': [card.cardId],
        'declaredRank': card.rank.name
      });
      final play = await played;
      _compare(play, '$players play');
      expect(_decode(play.first).publicView.pileCount, 1);
      final challenge = next();
      await _move(guests[1], {'actionType': 'challenge'});
      final result = await challenge;
      _compare(result, '$players challenge');
      for (final e in result) {
        expect(_decode(e).lastChallengeReveal != null,
            e.playerId == guests[1].joined.playerId);
      }
    });
  }

  test('mixed clients and reconnects negotiate independently', () async {
    final room = await BluffSessionAuthority.start(bindNetwork: false);
    addTearDown(room.close);
    final legacy = await _join(room, compact: false);
    final pair = LoopbackTransportPair.create();
    room.attachTransport(pair.serverSide);
    final client =
        BluffSessionClient(playerName: 'Sam', joinCode: room.joinCode);
    addTearDown(client.dispose);
    await client.connect(transport: pair.clientSide);
    final oldState = _next(legacy.wire);
    final newState = _next(pair.clientSide);
    final decoded = client.snapshots.firstWhere((s) => s.privateView != null);
    room.startGame(random: Random(42));
    final old = await oldState;
    final original = BluffPlayerView.fromJson(
        old.payload['privateView'] as Map<String, dynamic>);
    final updated = await newState;
    expect(
        updated.payload['privateView'] as Map, isNot(contains('publicView')));
    expect((await decoded).privateView!.toJson(), _decode(updated).toJson());
    // Simulate an older authority sending the original shape on the next move.
    final oldPayload = {
      ...updated.payload,
      'privateView': _decode(updated).toJson(),
      'version': (updated.payload['version'] as int) + 1
    };
    final next = client.snapshots.firstWhere((s) => s.privateView != null);
    await pair.serverSide.send(ProtocolEnvelope(
      type: 'state_update',
      seq: updated.seq + 1,
      sessionId: room.sessionId,
      playerId: updated.playerId,
      payload: oldPayload,
    ));
    expect((await next).privateView!.toJson(), oldPayload['privateView']);
    for (final compact in [true, false]) {
      final replacement = LoopbackTransportPair.create();
      room.attachTransport(replacement.serverSide);
      final restored = _next(replacement.clientSide);
      await replacement.clientSide.send(ProtocolEnvelope(
          type: 'join',
          seq: 3,
          playerId: legacy.joined.playerId,
          sessionId: room.sessionId,
          payload: {
            'reconnectToken': legacy.joined.payload['reconnectToken'],
            if (compact) 'singlePublicView': true
          }));
      final snapshot = await restored;
      expect((snapshot.payload['privateView'] as Map).containsKey('publicView'),
          !compact);
      expect(_decode(snapshot).toJson(), original.toJson());
    }
  });

  test('dedicated table receives no hand even with singlePublicView', () async {
    final room = await BluffSessionAuthority.start(bindNetwork: false);
    addTearDown(room.close);
    final pair = LoopbackTransportPair.create();
    room.attachHostLoopback(pair.serverSide);
    final host =
        BluffSessionClient(playerName: 'Host', joinCode: room.joinCode);
    addTearDown(host.dispose);
    await host.connect(
        transport: pair.clientSide,
        playerId: BluffSessionAuthority.hostPlayerId,
        reconnectToken: room.hostReconnectToken);
    await _join(room);
    await _join(room);
    final deal = _next(pair.clientSide);
    room.startGame(config: const BluffSessionConfig(hostPlays: false));
    final payload = (await deal).payload;
    expect(payload['privateView'], isNull);
    expect(payload['publicView'], isNotNull);
    expect(jsonEncode(payload), isNot(contains('"cardId"')));
  });
}
