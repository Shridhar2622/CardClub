import 'dart:math';

import 'package:game_engine/src/bluff_models.dart';
import 'package:shared_models/shared_models.dart';

/// Extensible strategy interface for offline Bluff AI bots.
///
/// Implementations must rely ONLY on [view] ([BluffPlayerView]) and must never
/// inspect authoritative [BluffState] or other players' hands.
abstract interface class BluffBotStrategy {
  /// Chooses a legal [BluffAction] for [view.playerId].
  BluffAction decide(
    BluffPlayerView view, {
    required Random random,
    int deckCount = 1,
  });
}

/// Balanced Bluff bot strategy supporting multi-deck card-counting inference,
/// truthful plays, strategic bluffs, and pending-winner challenge checks.
class BalancedBluffBot implements BluffBotStrategy {
  /// Creates a balanced Bluff bot.
  const BalancedBluffBot();

  @override
  BluffAction decide(
    BluffPlayerView view, {
    required Random random,
    int deckCount = 1,
  }) {
    final pub = view.publicView;
    final hand = view.hand;
    final myId = view.playerId;

    if (pub.winnerPlayerId != null) {
      throw StateError('Cannot decide action after game has finished.');
    }

    // 1. Final-card challenge window: only Challenge or Pass is legal.
    if (pub.pendingWinnerPlayerId != null) {
      if (pub.lastPlayedByPlayerId != null &&
          pub.lastPlayedByPlayerId != myId) {
        final declared = pub.declaredRank!;
        final ownCount = hand.where((c) => c.rank == declared).length;
        final maxInDecks = 4 * deckCount;
        // Impossible claim (more cards claimed/held than exist across decks)
        if (ownCount + pub.lastPlayCount > maxInDecks) {
          return ChallengeAction(playerId: myId);
        }
        // Suspicious final play: challenge ~55% of the time
        if (random.nextDouble() < 0.55) {
          return ChallengeAction(playerId: myId);
        }
      }
      return PassAction(playerId: myId);
    }

    // 2. Empty pile / opening play: must play at least 1 card and declare a rank.
    if (pub.pileCount == 0 || pub.requiredCardCount == null) {
      return _decideFreshPlay(hand, myId, random);
    }

    // 3. Active pile: evaluate Challenge first (only if someone else played last).
    final declared = pub.declaredRank!;
    final requiredCount = pub.requiredCardCount!;
    final canChallenge =
        pub.lastPlayedByPlayerId != null && pub.lastPlayedByPlayerId != myId;

    if (canChallenge) {
      final ownCount = hand.where((c) => c.rank == declared).length;
      final maxInDecks = 4 * deckCount;
      if (ownCount + pub.lastPlayCount > maxInDecks) {
        return ChallengeAction(playerId: myId);
      }
      final challengeChance = pub.lastPlayCount >= 3
          ? 0.28
          : (pub.lastPlayCount == 2 ? 0.18 : 0.10);
      if (random.nextDouble() < challengeChance) {
        return ChallengeAction(playerId: myId);
      }
    }

    // 4. Insufficient cards to match requiredCount -> Pass.
    if (hand.length < requiredCount) {
      return PassAction(playerId: myId);
    }

    // 5. Truthful play if bot holds enough cards of declaredRank.
    final matching = hand.where((c) => c.rank == declared).toList();
    if (matching.length >= requiredCount) {
      return PlayCardsAction(
        playerId: myId,
        cardIds: matching.take(requiredCount).map((c) => c.cardId).toList(),
        declaredRank: declared,
      );
    }

    // 6. Strategic bluff (more willing when hand is small or 1-card play).
    final bluffChance = hand.length <= requiredCount + 1 ? 0.45 : 0.25;
    if (random.nextDouble() < bluffChance) {
      final shuffled = List<PlayingCard>.of(hand)..shuffle(random);
      return PlayCardsAction(
        playerId: myId,
        cardIds: shuffled.take(requiredCount).map((c) => c.cardId).toList(),
        declaredRank: declared,
      );
    }

    return PassAction(playerId: myId);
  }

  BluffAction _decideFreshPlay(
    List<PlayingCard> hand,
    String myId,
    Random random,
  ) {
    // Group by rank and pick most frequent rank for a strong truthful lead.
    final byRank = <Rank, List<PlayingCard>>{};
    for (final card in hand) {
      byRank.putIfAbsent(card.rank, () => <PlayingCard>[]).add(card);
    }

    final sortedGroups = byRank.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    // Occasional bluff lead (~15%) if bot has at least 2 cards
    if (hand.length >= 2 && random.nextDouble() < 0.15) {
      final bluffCard = hand[random.nextInt(hand.length)];
      final declared = sortedGroups.first.key;
      return PlayCardsAction(
        playerId: myId,
        cardIds: <String>[bluffCard.cardId],
        declaredRank: declared,
      );
    }

    final bestGroup = sortedGroups.first;
    final count = bestGroup.value.length.clamp(1, 3);
    return PlayCardsAction(
      playerId: myId,
      cardIds: bestGroup.value.take(count).map((c) => c.cardId).toList(),
      declaredRank: bestGroup.key,
    );
  }
}
