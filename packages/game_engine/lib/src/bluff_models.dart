import 'package:shared_models/shared_models.dart';

/// Card distribution strategy for starting a Bluff game.
sealed class DistributionMode {
  const DistributionMode();
}

/// Distribute all available cards equally among players; remainder excluded.
class EqualAllDistribution extends DistributionMode {
  /// Creates an equal-all distribution mode.
  const EqualAllDistribution();
}

/// Deal a fixed [cardsPerPlayer] to each player; remaining cards excluded.
class FixedCountDistribution extends DistributionMode {
  /// Creates a fixed-count distribution mode.
  const FixedCountDistribution({required this.cardsPerPlayer});

  /// Exact number of cards dealt to each player.
  final int cardsPerPlayer;
}

/// Configuration for creating a new Bluff game.
class BluffConfig {
  /// Creates a Bluff game configuration.
  const BluffConfig({
    required this.playerIds,
    this.deckCount = 1,
    this.distribution = const EqualAllDistribution(),
    this.direction = TurnDirection.clockwise,
  });

  /// Ordered seat list around the table (no hard-coded upper limit).
  final List<String> playerIds;

  /// Number of standard 52-card decks (`>= 1`).
  final int deckCount;

  /// Card distribution mode.
  final DistributionMode distribution;

  /// Circular turn direction.
  final TurnDirection direction;
}

/// Record of the most recent play on the active pile.
class BluffPlayRecord {
  /// Creates a play record.
  const BluffPlayRecord({
    required this.playerId,
    required this.cards,
    required this.declaredRank,
  });

  /// Player who made the play.
  final String playerId;

  /// Actual cards played face-down.
  final List<PlayingCard> cards;

  /// Rank declared for this play.
  final Rank declaredRank;
}

/// Exception thrown when an illegal Bluff action is attempted.
class BluffInvalidActionException implements Exception {
  /// Creates an invalid-action exception.
  const BluffInvalidActionException(this.message);

  /// Human-readable reason the action was rejected.
  final String message;

  @override
  String toString() => 'BluffInvalidActionException: $message';
}

/// Base class for all Bluff player actions.
sealed class BluffAction {
  const BluffAction({required this.playerId});

  /// Player performing the action.
  final String playerId;
}

/// Action to play one or more cards onto the center pile.
class PlayCardsAction extends BluffAction {
  /// Creates a play-cards action.
  const PlayCardsAction({
    required super.playerId,
    required this.cardIds,
    this.declaredRank,
  });

  /// IDs of cards from the player's hand to play.
  final List<String> cardIds;

  /// Rank declared (required when starting a fresh pile).
  final Rank? declaredRank;
}

/// Action to pass on the current turn.
class PassAction extends BluffAction {
  /// Creates a pass action.
  const PassAction({required super.playerId});
}

/// Action to challenge the most recent play on the center pile.
class ChallengeAction extends BluffAction {
  /// Creates a challenge action.
  const ChallengeAction({required super.playerId});
}

/// Base class for domain events emitted by [BluffState] transitions.
sealed class BluffEvent {
  const BluffEvent();
}

/// Emitted when cards are played onto the center pile.
class CardsPlayedEvent extends BluffEvent {
  /// Creates a cards-played event.
  const CardsPlayedEvent({
    required this.playerId,
    required this.count,
    required this.declaredRank,
  });

  /// Player who played.
  final String playerId;

  /// Number of cards played.
  final int count;

  /// Declared rank.
  final Rank declaredRank;
}

/// Emitted when a player passes.
class PlayerPassedEvent extends BluffEvent {
  /// Creates a player-passed event.
  const PlayerPassedEvent({
    required this.playerId,
    required this.consecutivePasses,
    required this.firstPasserId,
  });

  /// Player who passed.
  final String playerId;

  /// Current consecutive pass count.
  final int consecutivePasses;

  /// Remembered first passer in this sequence.
  final String? firstPasserId;
}

/// Emitted when `N` consecutive passes occur and the pile is discarded.
class PileDiscardedEvent extends BluffEvent {
  /// Creates a pile-discarded event.
  const PileDiscardedEvent({
    required this.discardedCount,
    required this.nextStarterPlayerId,
  });

  /// Number of cards removed from play.
  final int discardedCount;

  /// First passer who initiates the next round.
  final String nextStarterPlayerId;
}

/// Emitted when a challenge resolves.
class ChallengeResolvedEvent extends BluffEvent {
  /// Creates a challenge-resolved event.
  const ChallengeResolvedEvent({
    required this.challengerId,
    required this.challengedPlayerId,
    required this.wasBluff,
    required this.pileSizeCollected,
    required this.nextTurnPlayerId,
  });

  /// Challenger ID.
  final String challengerId;

  /// Challenged player ID.
  final String challengedPlayerId;

  /// Whether the challenged play was a bluff.
  final bool wasBluff;

  /// Number of cards collected by the losing party.
  final int pileSizeCollected;

  /// Next player to take a turn.
  final String nextTurnPlayerId;
}

/// Emitted when a player wins the game.
class GameWonEvent extends BluffEvent {
  /// Creates a game-won event.
  const GameWonEvent({required this.winnerPlayerId});

  /// Winning player ID.
  final String winnerPlayerId;
}

/// Immutable authoritative state of a Bluff game.
class BluffState {
  /// Creates an authoritative Bluff state.
  BluffState({
    this.stats = const BluffStats.empty(),
    required List<String> playerIds,
    required this.direction,
    required Map<String, List<PlayingCard>> hands,
    List<PlayingCard> pile = const <PlayingCard>[],
    this.lastPlay,
    this.declaredRank,
    this.currentTurnPlayerId,
    this.isOpeningPlay = true,
    this.firstPasserId,
    this.consecutivePasses = 0,
    this.pendingWinnerPlayerId,
    this.pendingWinnerPasses = 0,
    this.winnerPlayerId,
    this.lastChallengeSummary,
    this.lastChallengeReveal,
  })  : playerIds = List<String>.unmodifiable(playerIds),
        hands = Map<String, List<PlayingCard>>.unmodifiable(
          hands.map(
            (k, v) => MapEntry<String, List<PlayingCard>>(
              k,
              List<PlayingCard>.unmodifiable(v),
            ),
          ),
        ),
        pile = List<PlayingCard>.unmodifiable(pile);

  /// Ordered seat IDs.
  final List<String> playerIds;

  /// Circular turn direction.
  final TurnDirection direction;

  /// Private hands keyed by player ID.
  final Map<String, List<PlayingCard>> hands;

  /// Accumulated face-down center pile.
  final List<PlayingCard> pile;

  /// Most recent play on the active pile (`null` if pile is empty).
  final BluffPlayRecord? lastPlay;

  /// Active declared rank for the current pile.
  final Rank? declaredRank;

  /// Active turn player (`null` during opening play or after game win).
  final String? currentTurnPlayerId;

  /// `true` before the very first play of the game.
  final bool isOpeningPlay;

  /// Remembered first passer in the current passing sequence.
  final String? firstPasserId;

  /// Consecutive passes since the most recent play.
  final int consecutivePasses;

  /// Player who emptied their hand and awaits challenge/pass resolution.
  final String? pendingWinnerPlayerId;

  /// Number of other players who have passed since [pendingWinnerPlayerId] played.
  final int pendingWinnerPasses;

  /// Winning player ID (`null` until game over).
  final String? winnerPlayerId;

  /// Public summary of the most recent challenge.
  final BluffChallengeSummary? lastChallengeSummary;

  /// Private challenge reveal (only exposed to the challenger via [viewFor]).
  final BluffChallengeReveal? lastChallengeReveal;

  final BluffStats stats;

  /// Projects only public table state (zero private card identities).
  BluffPublicView publicView({int? durationMs}) {
    return BluffPublicView(
      stats: stats,
      durationMs: winnerPlayerId == null ? null : durationMs,
      playerIds: playerIds,
      direction: direction,
      players: playerIds
          .map(
            (id) => BluffPlayerSummary(
              playerId: id,
              cardCount: hands[id]?.length ?? 0,
            ),
          )
          .toList(growable: false),
      currentTurnPlayerId: currentTurnPlayerId,
      isOpeningPlay: isOpeningPlay,
      pileCount: pile.length,
      declaredRank: declaredRank,
      requiredCardCount: null,
      lastPlayedByPlayerId: lastPlay?.playerId,
      lastPlayCount: lastPlay?.cards.length ?? 0,
      firstPasserId: firstPasserId,
      consecutivePasses: consecutivePasses,
      pendingWinnerPlayerId: pendingWinnerPlayerId,
      winnerPlayerId: winnerPlayerId,
      lastChallengeSummary: lastChallengeSummary,
    );
  }

  /// One public projection for a broadcast, with private views bound to this state.
  ({BluffPublicView table, BluffPlayerView Function(String) viewFor})
      projectViews({int? durationMs}) {
    final table = publicView(durationMs: durationMs);
    return (table: table, viewFor: (id) => _viewFor(id, table));
  }

  /// Projects [playerId]'s private view (hand + challenger-only reveal).
  BluffPlayerView viewFor(String playerId, {int? durationMs}) =>
      _viewFor(playerId, publicView(durationMs: durationMs));

  BluffPlayerView _viewFor(String playerId, BluffPublicView table) {
    final hand = hands[playerId];
    if (hand == null) {
      throw ArgumentError.value(playerId, 'playerId', 'Unknown player.');
    }
    final reveal = lastChallengeReveal;
    return BluffPlayerView(
      playerId: playerId,
      publicView: table,
      hand: hand,
      lastChallengeReveal:
          (reveal != null && reveal.challengerId == playerId) ? reveal : null,
    );
  }
}

/// Output of [BluffEngine.apply].
class BluffStepResult {
  /// Creates a step result.
  const BluffStepResult({required this.state, required this.events});

  /// Next immutable game state.
  final BluffState state;

  /// Domain events emitted by this transition.
  final List<BluffEvent> events;
}
