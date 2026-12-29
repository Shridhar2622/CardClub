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

/// Public play styles, assigned by seat for reproducible matches.
enum BotPersonality {
  trickster('Trickster', .63, .12),
  detective('Detective', .21, .34),
  gambler('Gambler', .52, .24),
  wildcard('Wildcard', .40, .18),
  conservative('Conservative', .12, .08),
  strategist('Strategist', .28, .16);

  const BotPersonality(this.label, this.bluff, this.challenge);
  final String label;
  final double bluff;
  final double challenge;

  static BotPersonality forSeat(int index) => values[index % values.length];
}

/// Stronger levels weigh public evidence more heavily.
enum BotDifficulty {
  easy('Easy', 0),
  normal('Normal', .45),
  hard('Hard', .75),
  expert('Expert', 1);

  const BotDifficulty(this.label, this.weight);
  final String label;
  final double weight;
}

/// Pure seeded strategy. History contains only publicly resolved challenges.
class BalancedBluffBot implements BluffBotStrategy {
  const BalancedBluffBot({
    this.personality = BotPersonality.strategist,
    this.difficulty = BotDifficulty.normal,
  });

  final BotPersonality personality;
  final BotDifficulty difficulty;

  @override
  BluffAction decide(
    BluffPlayerView view, {
    required Random random,
    int deckCount = 1,
    Map<String, double> opponentHistory = const {},
  }) {
    final pub = view.publicView;
    final hand = view.hand;
    final me = view.playerId;
    if (pub.winnerPlayerId != null) {
      throw StateError('Cannot decide action after game has finished.');
    }
    final style = personality == BotPersonality.wildcard
        ? BotPersonality.values
            .where((p) => p != BotPersonality.wildcard)
            .elementAt(random.nextInt(BotPersonality.values.length - 1))
        : personality;
    final skill = difficulty.weight;
    final rank = pub.declaredRank;
    final copies = 4 * deckCount;
    if (rank == null || pub.pileCount == 0) {
      final groups = <Rank, List<PlayingCard>>{};
      for (final card in hand) {
        (groups[card.rank] ??= []).add(card);
      }
      final leads = groups.values.toList()..shuffle(random);
      final best = leads.reduce((a, b) => a.length >= b.length ? a : b);
      final lead = difficulty == BotDifficulty.easy ? leads.first : best;
      final claim = lead.first.rank;
      final bluff = leads.length > 1 && random.nextDouble() < style.bluff * .6;
      final cards =
          bluff ? leads.firstWhere((g) => g.first.rank != claim).take(1) : lead;
      return PlayCardsAction(
          playerId: me,
          cardIds: cards.map((c) => c.cardId).toList(),
          declaredRank: claim);
    }

    final matches = hand.where((c) => c.rank == rank).toList();
    final last = pub.lastPlayedByPlayerId;
    final finalPlay = pub.pendingWinnerPlayerId != null;
    final risk = (pub.pileCount / (hand.length + pub.pileCount));
    if (last != null && last != me) {
      // Older plays may themselves be lies. Only count our own cards
      // against the latest claim when proving it impossible.
      final claimed = matches.length + pub.lastPlayCount;
      if (claimed > copies) return ChallengeAction(playerId: me);
      final history = opponentHistory[last] ?? 0;
      final pressure = pub.pendingWinnerPlayerId == last ||
          (pub.stats.played[last] ?? 0) >= hand.length;
      final suspicion = (claimed - 1) / copies * .32 +
          history * (style == BotPersonality.strategist ? .36 : .24) +
          (pressure ? .12 : 0) -
          risk * .16;
      final chance =
          style.challenge + skill * suspicion + (finalPlay ? .38 : 0);
      if (random.nextDouble() < chance.clamp(.03, .95))
        return ChallengeAction(playerId: me);
    }
    if (finalPlay) return PassAction(playerId: me);

    final cautious = style == BotPersonality.gambler ? .06 : .28;
    final chance =
        style.bluff + (hand.length <= 2 ? .18 : 0) - skill * risk * cautious;
    final canMix = matches.isNotEmpty &&
        matches.length < hand.length &&
        matches.length < copies;
    final bluff = (matches.isEmpty || canMix) &&
        random.nextDouble() < chance * (matches.isEmpty ? 1 : .3);
    if (!bluff && matches.isEmpty) return PassAction(playerId: me);
    final cards = [...matches];
    if (bluff) {
      final others = hand.where((c) => c.rank != rank).toList()
        ..shuffle(random);
      final limit = min(others.length, copies - matches.length);
      final extra = style == BotPersonality.gambler
          ? limit
          : 1 + random.nextInt(min(limit, 2));
      cards.addAll(others.take(extra));
    }
    return PlayCardsAction(
        playerId: me,
        cardIds: cards.map((c) => c.cardId).toList(),
        declaredRank: rank);
  }
}
