import 'dart:convert';
import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  group('Hidden-information projections', () {
    test(
        'viewFor never contains other players cards and only challenger sees reveal',
        () {
      var state = BluffEngine.newGame(
        const BluffConfig(
          playerIds: <String>['p1', 'p2', 'p3'],
          deckCount: 1,
          distribution: EqualAllDistribution(),
          direction: TurnDirection.clockwise,
        ),
        random: Random(42),
      );

      // p1 plays a card (potentially a bluff)
      final p1Card = state.hands['p1']!.first;
      state = BluffEngine.apply(
        state,
        PlayCardsAction(
          playerId: 'p1',
          cardIds: <String>[p1Card.cardId],
          declaredRank: Rank.ace,
        ),
      ).state;

      // Before challenge: p2's view has no p1/p3 card IDs; publicView has no card IDs.
      final p2ViewBefore = state.viewFor('p2');
      final p2JsonBefore = jsonEncode(p2ViewBefore.toJson());
      final publicJsonBefore = jsonEncode(state.publicView().toJson());

      for (final card in state.hands['p1']!) {
        expect(p2JsonBefore.contains(card.cardId), isFalse);
        expect(publicJsonBefore.contains(card.cardId), isFalse);
      }
      for (final card in state.hands['p3']!) {
        expect(p2JsonBefore.contains(card.cardId), isFalse);
        expect(publicJsonBefore.contains(card.cardId), isFalse);
      }
      expect(p2JsonBefore.contains(p1Card.cardId), isFalse);
      expect(publicJsonBefore.contains(p1Card.cardId), isFalse);

      // p2 challenges p1 -> ONLY p2 sees the revealed card!
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'p2'),
      ).state;

      final p2ViewAfter = state.viewFor('p2');
      final p1ViewAfter = state.viewFor('p1');
      final p3ViewAfter = state.viewFor('p3');
      final publicAfter = state.publicView();
      final batch = state.projectViews();
      final shared = batch.table.toJson();
      for (final id in state.playerIds) {
        final seat = batch.viewFor(id);
        expect(seat.publicView, same(batch.table));
        final wire = seat.toJson(publicJson: shared);
        expect(wire, state.viewFor(id).toJson());
        expect(wire['publicView'], same(shared));
        final decoded = BluffPlayerView.fromJson(wire, table: batch.table);
        expect(decoded.publicView, same(batch.table));
        expect(decoded.toJson(), wire);
        expect(decoded.lastChallengeReveal != null, id == 'p2');
      }
      expect(() => batch.viewFor('absent'), throwsArgumentError);

      expect(
        p2ViewAfter.lastChallengeReveal?.revealedCards.map((c) => c.cardId),
        contains(p1Card.cardId),
      );
      expect(p1ViewAfter.lastChallengeReveal, isNull);
      expect(p3ViewAfter.lastChallengeReveal, isNull);
      expect(jsonEncode(p3ViewAfter.toJson()).contains(p1Card.cardId), isFalse);
      expect(jsonEncode(publicAfter.toJson()).contains(p1Card.cardId), isFalse);

      // Next play clears lastChallengeReveal
      final nextStarter = state.currentTurnPlayerId!;
      final nextCard = state.hands[nextStarter]!.first;
      state = BluffEngine.apply(
        state,
        PlayCardsAction(
          playerId: nextStarter,
          cardIds: <String>[nextCard.cardId],
          declaredRank: Rank.king,
        ),
      ).state;

      expect(state.viewFor('p2').lastChallengeReveal, isNull);
    });
  });

  group('Seeded determinism & full-game simulation', () {
    test('identical seeds and actions produce identical final states', () {
      BluffState runSample(int seed) {
        var s = BluffEngine.newGame(
          const BluffConfig(
            playerIds: <String>['p1', 'p2', 'p3', 'p4'],
            deckCount: 1,
            distribution: EqualAllDistribution(),
            direction: TurnDirection.clockwise,
          ),
          random: Random(seed),
        );
        final card = s.hands['p1']!.first;
        s = BluffEngine.apply(
          s,
          PlayCardsAction(
            playerId: 'p1',
            cardIds: <String>[card.cardId],
            declaredRank: card.rank,
          ),
        ).state;
        s = BluffEngine.apply(s, const PassAction(playerId: 'p2')).state;
        return s;
      }

      final a = runSample(777);
      final b = runSample(777);
      expect(jsonEncode(a.publicView().toJson()),
          equals(jsonEncode(b.publicView().toJson())));
      expect(a.hands['p1'], equals(b.hands['p1']));
      expect(a.hands['p2'], equals(b.hands['p2']));
    });

    test(
        'full simulated 7-player multi-deck game completes with a valid winner',
        () {
      final rng = Random(2026);
      var state = BluffEngine.newGame(
        const BluffConfig(
          playerIds: <String>['p1', 'p2', 'p3', 'p4', 'p5', 'p6', 'p7'],
          deckCount: 2,
          distribution: FixedCountDistribution(cardsPerPlayer: 6),
          direction: TurnDirection.anticlockwise,
        ),
        random: rng,
      );

      var steps = 0;
      while (state.winnerPlayerId == null && steps < 500) {
        steps++;
        final actor = state.currentTurnPlayerId ?? state.playerIds.first;
        final hand = state.hands[actor]!;

        if (state.pendingWinnerPlayerId != null) {
          // Challenge 25% of the time, otherwise pass
          if (rng.nextInt(4) == 0 && state.lastPlay?.playerId != actor) {
            state = BluffEngine.apply(
              state,
              ChallengeAction(playerId: actor),
            ).state;
          } else {
            state = BluffEngine.apply(
              state,
              PassAction(playerId: actor),
            ).state;
          }
          continue;
        }

        if (state.pile.isEmpty) {
          final card = hand.first;
          state = BluffEngine.apply(
            state,
            PlayCardsAction(
              playerId: actor,
              cardIds: <String>[card.cardId],
              declaredRank: card.rank,
            ),
          ).state;
        } else if (hand.isNotEmpty && rng.nextInt(3) != 0) {
          final count = 1 + rng.nextInt(hand.length);
          final toPlay = hand.take(count).map((c) => c.cardId).toList();
          state = BluffEngine.apply(
            state,
            PlayCardsAction(
              playerId: actor,
              cardIds: toPlay,
              declaredRank: state.declaredRank,
            ),
          ).state;
        } else if (state.lastPlay?.playerId != actor && rng.nextInt(4) == 0) {
          state = BluffEngine.apply(
            state,
            ChallengeAction(playerId: actor),
          ).state;
        } else {
          state = BluffEngine.apply(
            state,
            PassAction(playerId: actor),
          ).state;
        }
      }

      expect(state.winnerPlayerId, isNotNull);
      expect(state.hands[state.winnerPlayerId], isEmpty);
    });
  });
}
