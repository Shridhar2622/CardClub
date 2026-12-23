import 'dart:io';

import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  test(
      'discover a room without seating, join, rename and play using the same seat',
      () async {
    final room = await BluffSessionAuthority.start(
        port: 0, joinCode: '0051', hostName: 'Kai');
    addTearDown(room.close);
    final socket = (await advertiseRoom(
        sessionId: room.sessionId,
        code: room.joinCode,
        port: room.port,
        discoveryPort: 0))!;
    addTearDown(socket.close);
    Future<List<RoomEndpoint>> search(String code, {String? id}) =>
        RoomSearch().find(code,
            expectedSessionId: id,
            destinations: [InternetAddress.loopbackIPv4.address],
            discoveryPort: socket.port,
            limitedBroadcast: false);
    expect(await search('0052'), isEmpty);
    expect(await search('0051', id: 'old'), isEmpty);
    final found = (await search('0051')).single;
    expect(room.currentLobby.players, hasLength(1));
    final guest = BluffSessionClient(
        playerName: 'Sam', joinCode: '0051', host: found.ip, port: found.port);
    addTearDown(guest.dispose);
    await guest.connect(expectedSessionId: found.sessionId);
    final id = guest.currentSnapshot.playerId;
    final dealt = guest.snapshots.firstWhere((s) => s.privateView != null);
    room.startGame(config: const BluffSessionConfig(hostPlays: true));
    final hand = (await dealt).privateView!.hand;
    final renamed =
        guest.snapshots.firstWhere((s) => s.lobby!.players.last.name == 'Lee');
    await guest.rename('Lee');
    final updated = await renamed.timeout(const Duration(seconds: 3));
    expect(updated.playerId, id);
    expect(updated.privateView!.hand, hand);
    expect(room.currentLobby.players.first.name, 'Kai');
    final played =
        guest.snapshots.firstWhere((s) => s.publicView?.pileCount == 1);
    await guest.sendAction(PlayCardsAction(
        playerId: id,
        cardIds: [hand.first.cardId],
        declaredRank: hand.first.rank));
    expect(
        (await played.timeout(const Duration(seconds: 3)))
            .publicView!
            .lastPlayedByPlayerId,
        id);
  });
}
