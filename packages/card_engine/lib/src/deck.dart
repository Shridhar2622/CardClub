import 'dart:math';

import 'package:shared_models/shared_models.dart';

/// Result of dealing cards from a [Deck].
class DealResult {
  /// Creates a deal result.
  const DealResult({
    required this.hands,
    required this.excludedCards,
  });

  /// Dealt hands, one list per player.
  final List<List<PlayingCard>> hands;

  /// Remainder/unused cards excluded from play.
  final List<PlayingCard> excludedCards;
}

/// Pure-Dart multi-deck container with seedable shuffle and deal operations.
class Deck {
  /// Creates a [Deck] wrapping an unmodifiable copy of [cards].
  Deck(List<PlayingCard> cards) : cards = List<PlayingCard>.unmodifiable(cards);

  /// Creates [deckCount] standard 52-card decks with unique `cardId`s.
  factory Deck.create({int deckCount = 1}) {
    if (deckCount <= 0) {
      throw ArgumentError.value(deckCount, 'deckCount', 'Must be >= 1.');
    }

    final allCards = <PlayingCard>[];
    for (var d = 0; d < deckCount; d++) {
      for (final suit in Suit.values) {
        for (final rank in Rank.values) {
          allCards.add(
            PlayingCard(
              cardId: 'd${d}_${suit.name}_${rank.name}',
              suit: suit,
              rank: rank,
            ),
          );
        }
      }
    }
    return Deck(allCards);
  }

  /// Immutable list of cards currently in this deck.
  final List<PlayingCard> cards;

  /// Returns a new [Deck] shuffled deterministically using Fisher-Yates.
  Deck shuffled(Random random) {
    final copy = List<PlayingCard>.of(cards);
    for (var i = copy.length - 1; i > 0; i--) {
      final j = random.nextInt(i + 1);
      final temp = copy[i];
      copy[i] = copy[j];
      copy[j] = temp;
    }
    return Deck(copy);
  }

  /// Distributes all available cards equally among [playerCount] players.
  ///
  /// Any remainder cards are returned in [DealResult.excludedCards].
  DealResult dealEqualAll({required int playerCount}) {
    if (playerCount <= 0) {
      throw ArgumentError.value(playerCount, 'playerCount', 'Must be >= 1.');
    }
    final perPlayer = cards.length ~/ playerCount;
    if (perPlayer == 0) {
      throw ArgumentError(
        'Not enough cards (${cards.length}) to deal at least 1 card to $playerCount players.',
      );
    }
    return dealFixedCount(playerCount: playerCount, cardsPerPlayer: perPlayer);
  }

  /// Deals exactly [cardsPerPlayer] cards to each of [playerCount] players.
  ///
  /// Remaining cards are returned in [DealResult.excludedCards].
  DealResult dealFixedCount({
    required int playerCount,
    required int cardsPerPlayer,
  }) {
    if (playerCount <= 0) {
      throw ArgumentError.value(playerCount, 'playerCount', 'Must be >= 1.');
    }
    if (cardsPerPlayer <= 0) {
      throw ArgumentError.value(
        cardsPerPlayer,
        'cardsPerPlayer',
        'Must be >= 1.',
      );
    }
    final totalNeeded = playerCount * cardsPerPlayer;
    if (totalNeeded > cards.length) {
      throw ArgumentError(
        'Requested $totalNeeded cards ($playerCount x $cardsPerPlayer), '
        'but deck only has ${cards.length} cards.',
      );
    }

    final hands = List<List<PlayingCard>>.generate(
      playerCount,
      (_) => <PlayingCard>[],
    );
    var index = 0;
    for (var round = 0; round < cardsPerPlayer; round++) {
      for (var p = 0; p < playerCount; p++) {
        hands[p].add(cards[index++]);
      }
    }

    final excluded = List<PlayingCard>.unmodifiable(cards.sublist(index));
    return DealResult(
      hands: List<List<PlayingCard>>.unmodifiable(
        hands.map(List<PlayingCard>.unmodifiable),
      ),
      excludedCards: excluded,
    );
  }
}
