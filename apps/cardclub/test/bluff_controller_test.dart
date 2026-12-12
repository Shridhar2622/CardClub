import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  test('BluffGameController starts game, applies actions, and logs events', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(bluffControllerProvider.notifier);
    controller.startNewGame(
      config: const BluffConfig(
        playerIds: <String>['A', 'B', 'C', 'D'],
        deckCount: 1,
      ),
      hostingMode: HostingMode.mode1HostPlays,
      seed: 42,
    );

    var s = container.read(bluffControllerProvider);
    expect(s.hasGame, isTrue);
    expect(s.publicView?.isOpeningPlay, isTrue);

    final aView = s.viewFor('A')!;
    final bView = s.viewFor('B')!;
    expect(aView.hand.length, equals(13));
    expect(
      aView.hand
          .map((c) => c.cardId)
          .toSet()
          .intersection(bView.hand.map((c) => c.cardId).toSet()),
      isEmpty,
    );

    // A plays 1 card
    final card = aView.hand.first;
    controller.playCards(
      playerId: 'A',
      cardIds: <String>[card.cardId],
      declaredRank: Rank.ace,
    );

    s = container.read(bluffControllerProvider);
    expect(s.publicView?.pileCount, equals(1));
    expect(s.publicView?.declaredRank, equals(Rank.ace));
    expect(s.publicView?.currentTurnPlayerId, equals('B'));
    expect(s.gameLog.first, contains('A played 1 card(s) — Declared: A'));
  });

  test('invalid action sets errorMessage without corrupting state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(bluffControllerProvider.notifier);
    controller.startNewGame(
      config: const BluffConfig(playerIds: <String>['A', 'B', 'C']),
      hostingMode: HostingMode.mode2DedicatedTable,
      seed: 7,
    );

    // Cannot pass on empty pile
    controller.pass('A');
    final s = container.read(bluffControllerProvider);
    expect(s.errorMessage, isNotNull);
    expect(s.publicView?.isOpeningPlay, isTrue);
  });
}
