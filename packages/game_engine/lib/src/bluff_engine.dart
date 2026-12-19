import 'dart:math';

import 'package:card_engine/card_engine.dart';
import 'package:game_engine/src/bluff_models.dart';
import 'package:shared_models/shared_models.dart';

/// Pure-Dart Bluff rules engine: `(state, action) -> (newState, events)`.
class BluffEngine {
  const BluffEngine._();

  /// Creates and deals a new Bluff game deterministically using [random].
  static BluffState newGame(BluffConfig config, {required Random random}) {
    if (config.playerIds.length < 2) {
      throw ArgumentError('Bluff requires at least 2 players.');
    }
    if (config.playerIds.toSet().length != config.playerIds.length) {
      throw ArgumentError('Player IDs must be unique.');
    }

    final deck = Deck.create(deckCount: config.deckCount).shuffled(random);
    final deal = switch (config.distribution) {
      EqualAllDistribution() => deck.dealEqualAll(
          playerCount: config.playerIds.length,
        ),
      FixedCountDistribution(:final cardsPerPlayer) => deck.dealFixedCount(
          playerCount: config.playerIds.length,
          cardsPerPlayer: cardsPerPlayer,
        ),
    };

    final hands = <String, List<PlayingCard>>{};
    for (var i = 0; i < config.playerIds.length; i++) {
      hands[config.playerIds[i]] = deal.hands[i];
    }

    return BluffState(
      playerIds: config.playerIds,
      direction: config.direction,
      hands: hands,
      isOpeningPlay: true,
      currentTurnPlayerId: null,
    );
  }

  /// Creates a Bluff state directly from explicit [hands] (useful for tests).
  static BluffState fromHands({
    required List<String> playerIds,
    required TurnDirection direction,
    required Map<String, List<PlayingCard>> hands,
  }) {
    if (playerIds.length < 2) {
      throw ArgumentError('Bluff requires at least 2 players.');
    }
    if (playerIds.toSet().length != playerIds.length) {
      throw ArgumentError('Player IDs must be unique.');
    }
    for (final id in playerIds) {
      if (!hands.containsKey(id)) {
        throw ArgumentError('Missing hand for player $id.');
      }
    }
    return BluffState(
      playerIds: playerIds,
      direction: direction,
      hands: hands,
      isOpeningPlay: true,
      currentTurnPlayerId: null,
    );
  }

  /// Applies [action] to [state] and returns the next state and events.
  static BluffStepResult apply(BluffState state, BluffAction action) {
    if (state.winnerPlayerId != null) {
      throw const BluffInvalidActionException('Game is already finished.');
    }
    if (!state.hands.containsKey(action.playerId)) {
      throw BluffInvalidActionException('Unknown player: ${action.playerId}');
    }

    if (state.isOpeningPlay) {
      if (action is! PlayCardsAction) {
        throw const BluffInvalidActionException(
          'Opening turn must be a play.',
        );
      }
    } else if (action.playerId != state.currentTurnPlayerId) {
      throw BluffInvalidActionException(
        'It is ${state.currentTurnPlayerId}\'s turn, not ${action.playerId}\'s.',
      );
    }

    return switch (action) {
      PlayCardsAction() => _applyPlay(state, action),
      PassAction() => _applyPass(state, action),
      ChallengeAction() => _applyChallenge(state, action),
    };
  }

  static BluffStats _record(BluffState state, BluffAction action,
      {bool caught = false}) {
    final previous = state.stats;
    final id = action.playerId;
    final count = action is PlayCardsAction ? action.cardIds.length : 0;
    Map<String, int> add(Map<String, int> totals, int delta) =>
        delta == 0 ? totals : {...totals, id: (totals[id] ?? 0) + delta};
    final pile = state.pile.length + count;
    return BluffStats(
        turns: previous.turns + 1,
        largestPile: pile > previous.largestPile ? pile : previous.largestPile,
        played: add(previous.played, count),
        challenges: add(previous.challenges, action is ChallengeAction ? 1 : 0),
        catches: add(previous.catches, caught ? 1 : 0));
  }

  static BluffStepResult _applyPlay(
    BluffState state,
    PlayCardsAction action,
  ) {
    if (state.pendingWinnerPlayerId != null) {
      throw const BluffInvalidActionException(
        'Cannot play while a final-card challenge window is active; pass or challenge.',
      );
    }
    if (action.cardIds.isEmpty) {
      throw const BluffInvalidActionException(
        'Must play at least one card.',
      );
    }
    if (action.cardIds.toSet().length != action.cardIds.length) {
      throw const BluffInvalidActionException(
        'Duplicate card IDs in play action.',
      );
    }

    final hand = state.hands[action.playerId]!;
    final handById = <String, PlayingCard>{
      for (final card in hand) card.cardId: card,
    };

    final playedCards = <PlayingCard>[];
    for (final id in action.cardIds) {
      final card = handById[id];
      if (card == null) {
        throw BluffInvalidActionException(
          'Card $id is not in ${action.playerId}\'s hand.',
        );
      }
      playedCards.add(card);
    }

    final Rank resolvedRank;

    if (state.pile.isEmpty) {
      if (action.declaredRank == null) {
        throw const BluffInvalidActionException(
          'Must declare a rank when starting a pile.',
        );
      }
      resolvedRank = action.declaredRank!;
    } else {
      resolvedRank = state.declaredRank!;
      if (action.declaredRank != null && action.declaredRank != resolvedRank) {
        throw BluffInvalidActionException(
          'Must declare ${resolvedRank.name}, not ${action.declaredRank!.name}.',
        );
      }
    }

    final playedIdSet = action.cardIds.toSet();
    final remainingHand = hand
        .where((c) => !playedIdSet.contains(c.cardId))
        .toList(growable: false);

    final updatedHands = Map<String, List<PlayingCard>>.of(state.hands)
      ..[action.playerId] = remainingHand;

    final updatedPile = <PlayingCard>[...state.pile, ...playedCards];
    final nextTurn = _nextPlayer(
      state.playerIds,
      action.playerId,
      state.direction,
    );

    final isFinalPlay = remainingHand.isEmpty;

    final nextState = BluffState(
      stats: _record(state, action),
      playerIds: state.playerIds,
      direction: state.direction,
      hands: updatedHands,
      pile: updatedPile,
      lastPlay: BluffPlayRecord(
        playerId: action.playerId,
        cards: playedCards,
        declaredRank: resolvedRank,
      ),
      declaredRank: resolvedRank,
      currentTurnPlayerId: nextTurn,
      isOpeningPlay: false,
      firstPasserId: null,
      consecutivePasses: 0,
      pendingWinnerPlayerId: isFinalPlay ? action.playerId : null,
      pendingWinnerPasses: 0,
      lastChallengeSummary: null,
      lastChallengeReveal: null,
    );

    return BluffStepResult(
      state: nextState,
      events: <BluffEvent>[
        CardsPlayedEvent(
          playerId: action.playerId,
          count: playedCards.length,
          declaredRank: resolvedRank,
        ),
      ],
    );
  }

  static BluffStepResult _applyPass(BluffState state, PassAction action) {
    final stats = _record(state, action);
    if (state.pile.isEmpty || state.lastPlay == null) {
      throw const BluffInvalidActionException(
        'Cannot pass on an empty pile.',
      );
    }

    if (state.pendingWinnerPlayerId != null) {
      final newPendingPasses = state.pendingWinnerPasses + 1;
      if (newPendingPasses >= state.playerIds.length - 1) {
        final winnerId = state.pendingWinnerPlayerId!;
        final nextState = BluffState(
          stats: stats,
          playerIds: state.playerIds,
          direction: state.direction,
          hands: state.hands,
          pile: const <PlayingCard>[],
          currentTurnPlayerId: null,
          isOpeningPlay: false,
          winnerPlayerId: winnerId,
          lastChallengeSummary: state.lastChallengeSummary,
          lastChallengeReveal: state.lastChallengeReveal,
        );
        return BluffStepResult(
          state: nextState,
          events: <BluffEvent>[GameWonEvent(winnerPlayerId: winnerId)],
        );
      }

      final nextTurn = _nextPlayer(
        state.playerIds,
        action.playerId,
        state.direction,
      );
      final nextState = BluffState(
        stats: stats,
        playerIds: state.playerIds,
        direction: state.direction,
        hands: state.hands,
        pile: state.pile,
        lastPlay: state.lastPlay,
        declaredRank: state.declaredRank,
        currentTurnPlayerId: nextTurn,
        isOpeningPlay: false,
        firstPasserId: state.firstPasserId,
        consecutivePasses: state.consecutivePasses,
        pendingWinnerPlayerId: state.pendingWinnerPlayerId,
        pendingWinnerPasses: newPendingPasses,
        lastChallengeSummary: state.lastChallengeSummary,
        lastChallengeReveal: state.lastChallengeReveal,
      );
      return BluffStepResult(
        state: nextState,
        events: <BluffEvent>[
          PlayerPassedEvent(
            playerId: action.playerId,
            consecutivePasses: newPendingPasses,
            firstPasserId: state.firstPasserId,
          ),
        ],
      );
    }

    final firstPasser = state.firstPasserId ?? action.playerId;
    final newPasses = state.consecutivePasses + 1;
    final playerCount = state.playerIds.length;

    if (newPasses >= playerCount) {
      final discardedCount = state.pile.length;
      final nextState = BluffState(
        stats: stats,
        playerIds: state.playerIds,
        direction: state.direction,
        hands: state.hands,
        pile: const <PlayingCard>[],
        lastPlay: null,
        declaredRank: null,
        currentTurnPlayerId: firstPasser,
        isOpeningPlay: false,
        firstPasserId: null,
        consecutivePasses: 0,
        lastChallengeSummary: state.lastChallengeSummary,
        lastChallengeReveal: state.lastChallengeReveal,
      );
      return BluffStepResult(
        state: nextState,
        events: <BluffEvent>[
          PlayerPassedEvent(
            playerId: action.playerId,
            consecutivePasses: newPasses,
            firstPasserId: firstPasser,
          ),
          PileDiscardedEvent(
            discardedCount: discardedCount,
            nextStarterPlayerId: firstPasser,
          ),
        ],
      );
    }

    final nextTurn = _nextPlayer(
      state.playerIds,
      action.playerId,
      state.direction,
    );
    final nextState = BluffState(
      stats: stats,
      playerIds: state.playerIds,
      direction: state.direction,
      hands: state.hands,
      pile: state.pile,
      lastPlay: state.lastPlay,
      declaredRank: state.declaredRank,
      currentTurnPlayerId: nextTurn,
      isOpeningPlay: false,
      firstPasserId: firstPasser,
      consecutivePasses: newPasses,
      lastChallengeSummary: state.lastChallengeSummary,
      lastChallengeReveal: state.lastChallengeReveal,
    );

    return BluffStepResult(
      state: nextState,
      events: <BluffEvent>[
        PlayerPassedEvent(
          playerId: action.playerId,
          consecutivePasses: newPasses,
          firstPasserId: firstPasser,
        ),
      ],
    );
  }

  static BluffStepResult _applyChallenge(
    BluffState state,
    ChallengeAction action,
  ) {
    final lastPlay = state.lastPlay;
    if (lastPlay == null || state.pile.isEmpty) {
      throw const BluffInvalidActionException(
        'Nothing to challenge on an empty pile.',
      );
    }
    if (lastPlay.playerId == action.playerId) {
      throw const BluffInvalidActionException(
        'Cannot challenge your own play.',
      );
    }

    final declared = state.declaredRank!;
    final wasBluff = lastPlay.cards.any((c) => c.rank != declared);
    final loserId = wasBluff ? lastPlay.playerId : action.playerId;
    final nextTurnId = wasBluff ? action.playerId : lastPlay.playerId;
    final pileSize = state.pile.length;

    final updatedHands = Map<String, List<PlayingCard>>.of(state.hands);
    updatedHands[loserId] = <PlayingCard>[
      ...updatedHands[loserId]!,
      ...state.pile,
    ];

    final summary = BluffChallengeSummary(
      challengerId: action.playerId,
      challengedPlayerId: lastPlay.playerId,
      wasBluff: wasBluff,
      pileSizeCollected: pileSize,
      nextTurnPlayerId: nextTurnId,
    );

    final reveal = BluffChallengeReveal(
      challengerId: action.playerId,
      challengedPlayerId: lastPlay.playerId,
      declaredRank: declared,
      revealedCards: lastPlay.cards,
      wasBluff: wasBluff,
      pileSizeCollected: pileSize,
    );

    final events = <BluffEvent>[
      ChallengeResolvedEvent(
        challengerId: action.playerId,
        challengedPlayerId: lastPlay.playerId,
        wasBluff: wasBluff,
        pileSizeCollected: pileSize,
        nextTurnPlayerId: nextTurnId,
      ),
    ];

    final truthfulFinalWin =
        !wasBluff && updatedHands[lastPlay.playerId]!.isEmpty;
    if (truthfulFinalWin) {
      events.add(GameWonEvent(winnerPlayerId: lastPlay.playerId));
    }

    final nextState = BluffState(
      stats: _record(state, action, caught: wasBluff),
      playerIds: state.playerIds,
      direction: state.direction,
      hands: updatedHands,
      pile: const <PlayingCard>[],
      lastPlay: null,
      declaredRank: null,
      currentTurnPlayerId: truthfulFinalWin ? null : nextTurnId,
      isOpeningPlay: false,
      firstPasserId: null,
      consecutivePasses: 0,
      pendingWinnerPlayerId: null,
      pendingWinnerPasses: 0,
      winnerPlayerId: truthfulFinalWin ? lastPlay.playerId : null,
      lastChallengeSummary: summary,
      lastChallengeReveal: reveal,
    );

    return BluffStepResult(state: nextState, events: events);
  }

  static String _nextPlayer(
    List<String> playerIds,
    String currentPlayerId,
    TurnDirection direction,
  ) {
    final index = playerIds.indexOf(currentPlayerId);
    final step = direction == TurnDirection.clockwise ? 1 : -1;
    final nextIndex = (index + step + playerIds.length) % playerIds.length;
    return playerIds[nextIndex];
  }
}
