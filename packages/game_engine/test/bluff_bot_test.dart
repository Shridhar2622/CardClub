import 'dart:math';

import 'package:game_engine/game_engine.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

PlayingCard _c(String id, Suit s, Rank r) =>
    PlayingCard(cardId: id, suit: s, rank: r);

void main() {
  const bot = BalancedBluffBot();

  test('2-player bot match completes cleanly without illegal actions', () {
    final rng = Random(101);
    var state = BluffEngine.newGame(
      const BluffConfig(
        playerIds: <String>['You', 'Bot Alex'],
        deckCount: 1,
      ),
      random: rng,
    );

    var turns = 0;
    while (state.winnerPlayerId == null && turns < 1000) {
      turns++;
      final actor = state.currentTurnPlayerId ?? state.playerIds.first;
      final view = state.viewFor(actor);
      final action = bot.decide(view, random: rng, deckCount: 1);
      state = BluffEngine.apply(state, action).state;
    }

    expect(state.winnerPlayerId, isNotNull);
    expect(state.hands[state.winnerPlayerId], isEmpty);
  });

  test('multi-deck and >6 player bot matches terminate across multiple seeds',
      () {
    for (final seed in <int>[1, 7, 42, 99, 2026]) {
      final rng = Random(seed);
      var state = BluffEngine.newGame(
        const BluffConfig(
          playerIds: <String>['P1', 'P2', 'P3', 'P4', 'P5', 'P6', 'P7'],
          deckCount: 2,
          distribution: FixedCountDistribution(cardsPerPlayer: 6),
          direction: TurnDirection.anticlockwise,
        ),
        random: rng,
      );

      var turns = 0;
      while (state.winnerPlayerId == null && turns < 1000) {
        turns++;
        final actor = state.currentTurnPlayerId ?? state.playerIds.first;
        final view = state.viewFor(actor);
        final action = bot.decide(view, random: rng, deckCount: 2);
        state = BluffEngine.apply(state, action).state;
      }

      expect(state.winnerPlayerId, isNotNull, reason: 'Failed on seed $seed');
    }
  });

  test('identical seeds produce deterministic bot replay', () {
    BluffState runMatch(int seed) {
      final rng = Random(seed);
      var state = BluffEngine.newGame(
        const BluffConfig(
          playerIds: <String>['You', 'Bot Alex', 'Bot Sam', 'Bot Max'],
          deckCount: 1,
        ),
        random: rng,
      );
      for (var i = 0; i < 15 && state.winnerPlayerId == null; i++) {
        final actor = state.currentTurnPlayerId ?? state.playerIds.first;
        final action = bot.decide(state.viewFor(actor), random: rng);
        state = BluffEngine.apply(state, action).state;
      }
      return state;
    }

    final a = runMatch(555);
    final b = runMatch(555);
    expect(a.publicView().pileCount, equals(b.publicView().pileCount));
    expect(
      a.publicView().currentTurnPlayerId,
      equals(b.publicView().currentTurnPlayerId),
    );
    expect(a.hands['You'], equals(b.hands['You']));
  });

  test('bot detects impossible claim using multi-deck card counting', () {
    // 1 deck has 4 Aces. If bot holds 3 Aces and player claims 2 Aces (3+2=5 > 4),
    // bot knows for certain it is a bluff and challenges.
    var state = BluffEngine.fromHands(
      playerIds: const <String>['A', 'B'],
      direction: TurnDirection.clockwise,
      hands: <String, List<PlayingCard>>{
        'A': <PlayingCard>[
          _c('a1', Suit.spades, Rank.ace),
          _c('a2', Suit.hearts, Rank.two),
          _c('a3', Suit.clubs, Rank.three),
        ],
        'B': <PlayingCard>[
          _c('b1', Suit.diamonds, Rank.ace),
          _c('b2', Suit.clubs, Rank.ace),
          _c('b3', Suit.hearts, Rank.ace),
        ],
      },
    );

    state = BluffEngine.apply(
      state,
      const PlayCardsAction(
        playerId: 'A',
        cardIds: <String>['a2', 'a3'],
        declaredRank: Rank.ace,
      ),
    ).state;

    final action =
        bot.decide(state.viewFor('B'), random: Random(1), deckCount: 1);
    expect(action, isA<ChallengeAction>());

    // With 2 decks (8 Aces), 3+2=5 <= 8 is NOT impossible, so bot doesn't force-challenge.
    final actionTwoDecks = bot.decide(
      state.viewFor('B'),
      random: Random(1),
      deckCount: 2,
    );
    expect(actionTwoDecks, isNotNull);
  });

  test('bot handles insufficient cards and pendingWinnerPlayerId cleanly', () {
    var state = BluffEngine.fromHands(
      playerIds: const <String>['A', 'B'],
      direction: TurnDirection.clockwise,
      hands: <String, List<PlayingCard>>{
        'A': <PlayingCard>[
          _c('a1', Suit.spades, Rank.king),
          _c('a2', Suit.hearts, Rank.king),
        ],
        'B': <PlayingCard>[
          _c('b1', Suit.diamonds, Rank.four),
        ],
      },
    );

    // A plays 2 Kings (final cards -> pendingWinnerPlayerId = A)
    state = BluffEngine.apply(
      state,
      const PlayCardsAction(
        playerId: 'A',
        cardIds: <String>['a1', 'a2'],
        declaredRank: Rank.king,
      ),
    ).state;

    expect(state.pendingWinnerPlayerId, equals('A'));
    final action = bot.decide(state.viewFor('B'), random: Random(9));
    expect(action is PassAction || action is ChallengeAction, isTrue);

    // Executing the bot action is always legal
    final next = BluffEngine.apply(state, action).state;
    expect(next, isNotNull);
  });
}
