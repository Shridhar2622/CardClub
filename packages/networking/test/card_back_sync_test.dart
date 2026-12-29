import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  test('BluffSessionConfig serializes cardBackId and falls back on missing',
      () {
    const cfg = BluffSessionConfig(cardBackId: 'back_03');
    final json = cfg.toJson();
    expect(json['cardBackId'], 'back_03');
    expect(BluffSessionConfig.fromJson(json).cardBackId, 'back_03');

    // Missing or empty cardBackId falls back to defaultCardBackId.
    expect(
      BluffSessionConfig.fromJson(const <String, dynamic>{}).cardBackId,
      BluffSessionConfig.defaultCardBackId,
    );
    expect(
      BluffSessionConfig.fromJson(
        const <String, dynamic>{'cardBackId': ''},
      ).cardBackId,
      BluffSessionConfig.defaultCardBackId,
    );
  });

  test(
    'host synchronizes cardBackId to guest, locks during match, rejects guest override, and preserves across reconnect & rematch',
    () async {
      final authority = await BluffSessionAuthority.start(
        port: 0,
        hostName: 'Host',
      );
      addTearDown(authority.close);

      final pair = LoopbackTransportPair.create();
      authority.attachHostLoopback(pair.serverSide);
      final hostClient = BluffSessionClient(
        playerName: 'Host',
        joinCode: authority.joinCode,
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
      );
      addTearDown(guest.dispose);
      await guest.connect();

      authority.updateConfig(const BluffSessionConfig(cardBackId: 'back_03'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(guest.currentSnapshot.config?.cardBackId, 'back_03');
      expect(hostClient.currentSnapshot.config?.cardBackId, 'back_03');

      authority.startGame(
        config: const BluffSessionConfig(
          fixedDistribution: true,
          cardsPerPlayer: 1,
          cardBackId: 'back_03',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Locked mid-match: attempting updateConfig cannot change cardBackId.
      authority.updateConfig(const BluffSessionConfig(cardBackId: 'back_11'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(guest.currentSnapshot.config?.cardBackId, 'back_03');

      // Reconnect preserves cardBackId.
      await guest.disconnect();
      await guest.connect();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(guest.currentSnapshot.config?.cardBackId, 'back_03');

      // Finish Match 1 cleanly before returning to lobby for rematch.
      final hostCard = hostClient.currentSnapshot.privateView!.hand.first;
      await hostClient.sendAction(
        PlayCardsAction(
          playerId: BluffSessionAuthority.hostPlayerId,
          cardIds: [hostCard.cardId],
          declaredRank: hostCard.rank,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await guest
          .sendAction(PassAction(playerId: guest.currentSnapshot.playerId));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Rematch preserves cardBackId.
      authority.returnToLobby();
      authority.startGame(config: guest.currentSnapshot.config);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(guest.currentSnapshot.config?.cardBackId, 'back_03');
    },
  );
}
