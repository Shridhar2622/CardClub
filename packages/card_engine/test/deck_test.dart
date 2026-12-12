import 'dart:math';

import 'package:card_engine/card_engine.dart';
import 'package:test/test.dart';

void main() {
  group('Deck creation', () {
    test('creates 52 unique cards for 1 deck', () {
      final deck = Deck.create(deckCount: 1);
      expect(deck.cards.length, equals(52));
      expect(deck.cards.map((c) => c.cardId).toSet().length, equals(52));
    });

    test('creates 104 unique cardIds for 2 decks', () {
      final deck = Deck.create(deckCount: 2);
      expect(deck.cards.length, equals(104));
      expect(deck.cards.map((c) => c.cardId).toSet().length, equals(104));
    });

    test('rejects deckCount <= 0', () {
      expect(() => Deck.create(deckCount: 0), throwsArgumentError);
      expect(() => Deck.create(deckCount: -1), throwsArgumentError);
    });
  });

  group('Deck shuffle', () {
    test('is deterministic for identical seeds', () {
      final deckA = Deck.create(deckCount: 1).shuffled(Random(12345));
      final deckB = Deck.create(deckCount: 1).shuffled(Random(12345));
      final deckC = Deck.create(deckCount: 1).shuffled(Random(99999));

      expect(deckA.cards, equals(deckB.cards));
      expect(deckA.cards, isNot(equals(deckC.cards)));
    });
  });

  group('Deck deal', () {
    test('equalAll distributes evenly and excludes remainder', () {
      final deck = Deck.create(deckCount: 1).shuffled(Random(7));
      final result = deck.dealEqualAll(playerCount: 3);

      expect(result.hands.length, equals(3));
      for (final hand in result.hands) {
        expect(hand.length, equals(17));
      }
      expect(result.excludedCards.length, equals(1));

      final dealtIds =
          result.hands.expand((h) => h).map((c) => c.cardId).toSet();
      expect(dealtIds.length, equals(51));
      expect(
        dealtIds.contains(result.excludedCards.single.cardId),
        isFalse,
      );
    });

    test('equalAll supports more than 6 players (no cap at 6)', () {
      final deck = Deck.create(deckCount: 2).shuffled(Random(11));
      final result = deck.dealEqualAll(playerCount: 8);

      expect(result.hands.length, equals(8));
      for (final hand in result.hands) {
        expect(hand.length, equals(13));
      }
      expect(result.excludedCards, isEmpty);
    });

    test('fixedCount deals exact count and excludes remaining cards', () {
      final deck = Deck.create(deckCount: 1).shuffled(Random(21));
      final result = deck.dealFixedCount(playerCount: 4, cardsPerPlayer: 10);

      expect(result.hands.length, equals(4));
      for (final hand in result.hands) {
        expect(hand.length, equals(10));
      }
      expect(result.excludedCards.length, equals(12));
    });

    test('fixedCount rejects impossible counts', () {
      final deck = Deck.create(deckCount: 1);
      expect(
        () => deck.dealFixedCount(playerCount: 5, cardsPerPlayer: 11),
        throwsArgumentError,
      );
      expect(
        () => deck.dealFixedCount(playerCount: 4, cardsPerPlayer: 0),
        throwsArgumentError,
      );
    });
  });
}
