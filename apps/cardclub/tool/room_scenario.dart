import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

/// Synthetic players only. Never attach this test driver to a live game.
typedef Report = void Function(String);

void check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<BluffClientSnapshot> until(
  BluffSessionClient client,
  bool Function(BluffClientSnapshot) matches,
) async {
  if (matches(client.currentSnapshot)) return client.currentSnapshot;
  return client.snapshots
      .firstWhere(matches)
      .timeout(const Duration(seconds: 20));
}

Future<void> hostMatches(
  BluffSessionAuthority room,
  int guests,
  Report report,
) async {
  final pair = LoopbackTransportPair.create();
  room.attachHostLoopback(pair.serverSide);
  final host = BluffSessionClient(playerName: 'Host', joinCode: room.joinCode);
  try {
    await host.connect(
      transport: pair.clientSide,
      playerId: BluffSessionAuthority.hostPlayerId,
      reconnectToken: room.hostReconnectToken,
    );
    report('ready');
    await until(
      host,
      (s) => s.lobby?.eligiblePlayers(hostPlays: false).length == guests,
    );
    for (final playing in [true, false]) {
      final seats = guests + (playing ? 1 : 0);
      room.startGame(
        config: BluffSessionConfig(
          hostPlays: playing,
          fixedDistribution: true,
          cardsPerPlayer: playing ? 3 : 4,
        ),
        random: Random(playing ? 11 : 23),
      );
      final start = await until(
        host,
        (s) =>
            s.publicView?.isOpeningPlay == true &&
            s.publicView?.playerIds.length == seats,
      );
      check((start.privateView != null) == playing, 'host projection');
      if (playing) {
        await until(
          host,
          (s) => s.publicView?.currentTurnPlayerId == s.playerId,
        );
        await host.sendAction(PassAction(playerId: start.playerId));
      }
      final end = await until(
        host,
        (s) => s.publicView?.winnerPlayerId != null,
      );
      check(end.publicView!.stats.turns == seats, 'host turn count');
      report(
        'host seats=$seats turns=${end.publicView!.stats.turns} private=$playing',
      );
      // Wait for guests to acknowledge the result via a disconnect and rejoin.
      if (playing) {
        await until(
          host,
          (s) => s.lobby!.eligiblePlayers(hostPlays: false).length < guests,
        );
        await until(
          host,
          (s) => s.lobby!.eligiblePlayers(hostPlays: false).length == guests,
        );
      }
    }
    await until(
      host,
      (s) => s.lobby!.eligiblePlayers(hostPlays: false).isEmpty,
    );
  } finally {
    await host.dispose();
    await room.close();
  }
}

Future<void> playGuests({
  required String address,
  required int port,
  required String code,
  required String session,
  required int count,
  required Report report,
}) async {
  final clients = List.generate(
    count,
    (i) => BluffSessionClient(
      playerName: 'Guest $i',
      joinCode: code,
      host: address,
      port: port,
    ),
  );
  try {
    await Future.wait(
      clients.map((c) => c.connect(expectedSessionId: session)),
    );
    final byId = {for (final c in clients) c.currentSnapshot.playerId: c};
    check(byId.length == count, 'duplicate seat');
    Future<void> reconnect(BluffSessionClient c) async {
      final before = c.currentSnapshot;
      final ids = before.privateView!.hand.map((card) => card.cardId).join(',');
      final observer = clients.firstWhere((other) => other != c);
      await c.disconnect();
      await until(
        observer,
        (s) => s.lobby!.players.any(
          (p) => p.playerId == before.playerId && !p.connected,
        ),
      );
      await c.connect();
      check(c.currentSnapshot.playerId == before.playerId, 'lost seat');
      check(
        c.currentSnapshot.privateView!.hand
                .map((card) => card.cardId)
                .join(',') ==
            ids,
        'changed reconnect hand',
      );
    }

    for (final playing in [true, false]) {
      final seats = count + (playing ? 1 : 0);
      final deals = await Future.wait(
        clients.map(
          (c) => until(
            c,
            (s) =>
                s.publicView?.isOpeningPlay == true &&
                s.publicView?.playerIds.length == seats,
          ),
        ),
      );
      final seen = <String>{};
      for (final s in deals) {
        final private = s.privateView!;
        check(
          private.playerId == s.playerId &&
              private.hand.length == (playing ? 3 : 4),
          'wrong hand',
        );
        for (final card in private.hand) {
          check(seen.add(card.cardId), 'duplicate card');
          for (final other in deals) {
            if (other == s) continue;
            check(
              !jsonEncode(other.privateView!.toJson())
                  .contains(jsonEncode(card.cardId)),
              'private card crossed seats',
            );
          }
        }
        check(s.lobby!.players.length == count + 1, 'duplicate player');
      }
      final ids = deals.first.publicView!.playerIds;
      final lead = ids.firstWhere(byId.containsKey);
      final leader = byId[lead]!;
      final hand = leader.currentSnapshot.privateView!.hand;
      await leader.sendAction(
        PlayCardsAction(
          playerId: lead,
          cardIds: hand.map((c) => c.cardId).toList(),
          declaredRank: hand.first.rank,
        ),
      );
      final first = await until(leader, (s) => s.publicView!.stats.turns == 1);
      final next = byId[first.publicView!.currentTurnPlayerId]!;
      await until(next, (s) => s.publicView!.stats.turns == 1);
      await reconnect(next);
      for (var turn = 1; turn < count; turn++) {
        final view = (await until(
          leader,
          (s) => s.publicView!.stats.turns == turn,
        )).publicView!;
        final id = view.currentTurnPlayerId!;
        await byId[id]!.sendAction(PassAction(playerId: id));
      }
      for (final c in clients) {
        final result = await until(
          c,
          (s) => s.publicView!.winnerPlayerId == lead,
        );
        check(result.publicView!.stats.turns == seats, 'guest turn count');
      }
      report(
        'guests seats=$seats private hands distinct, reconnected on turn, winner agreed',
      );
      if (playing) await reconnect(leader);
    }
  } finally {
    await Future.wait(
      clients.map((c) async {
        await c.leave();
        await c.dispose();
      }),
    );
  }
}
