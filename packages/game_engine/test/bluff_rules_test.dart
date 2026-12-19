import 'package:game_engine/game_engine.dart';
import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

PlayingCard _card(String id, Suit suit, Rank rank) =>
    PlayingCard(cardId: id, suit: suit, rank: rank);

BluffState _fourPlayerState({
  TurnDirection direction = TurnDirection.clockwise,
  Map<String, List<PlayingCard>>? customHands,
}) {
  final defaultHands = <String, List<PlayingCard>>{
    'A': <PlayingCard>[
      _card('a1', Suit.spades, Rank.ace),
      _card('a2', Suit.hearts, Rank.ace),
      _card('a3', Suit.clubs, Rank.five),
    ],
    'B': <PlayingCard>[
      _card('b1', Suit.diamonds, Rank.king),
      _card('b2', Suit.spades, Rank.two),
      _card('b3', Suit.hearts, Rank.three),
    ],
    'C': <PlayingCard>[
      _card('c1', Suit.clubs, Rank.queen),
      _card('c2', Suit.diamonds, Rank.four),
      _card('c3', Suit.spades, Rank.six),
    ],
    'D': <PlayingCard>[
      _card('d1', Suit.hearts, Rank.ace),
      _card('d2', Suit.clubs, Rank.seven),
      _card('d3', Suit.diamonds, Rank.eight),
    ],
  };

  return BluffEngine.fromHands(
    playerIds: const <String>['A', 'B', 'C', 'D'],
    direction: direction,
    hands: customHands ?? defaultHands,
  );
}

void main() {
  group('Opening play & turn direction', () {
    test('any player can initiate the first play of the game', () {
      var state = _fourPlayerState();
      expect(state.isOpeningPlay, isTrue);
      expect(state.currentTurnPlayerId, isNull);

      // Player C initiates instead of A.
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'C',
          cardIds: <String>['c1'],
          declaredRank: Rank.queen,
        ),
      ).state;

      expect(state.isOpeningPlay, isFalse);
      expect(state.declaredRank, equals(Rank.queen));
      expect(state.publicView().requiredCardCount, isNull);
      expect(state.currentTurnPlayerId, equals('D'));
    });

    test('anticlockwise turn direction moves backwards around seats', () {
      var state = _fourPlayerState(direction: TurnDirection.anticlockwise);

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;

      expect(state.currentTurnPlayerId, equals('D'));

      state = BluffEngine.apply(state, const PassAction(playerId: 'D')).state;
      expect(state.currentTurnPlayerId, equals('C'));
    });

    test('cannot pass on empty pile', () {
      final state = _fourPlayerState();
      expect(
        () => BluffEngine.apply(state, const PassAction(playerId: 'A')),
        throwsA(isA<BluffInvalidActionException>()),
      );
    });
  });

  group('Play validation', () {
    test('larger mixed reply reveals only the reply and collects the full pile',
        () {
      var s = BluffEngine.apply(
          _fourPlayerState(),
          const PlayCardsAction(
            playerId: 'A',
            cardIds: ['a1'],
            declaredRank: Rank.ace,
          )).state;
      s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: ['b1', 'b2'],
            declaredRank: Rank.ace,
          )).state;
      expect(s.publicView().lastPlayCount, 2);
      s = BluffEngine.apply(s, const ChallengeAction(playerId: 'C')).state;
      expect(
          s
              .viewFor('C')
              .lastChallengeReveal!
              .revealedCards
              .map((c) => c.cardId),
          ['b1', 'b2']);
      expect(s.viewFor('D').lastChallengeReveal, isNull);
      expect(s.viewFor('B').hand.length, 4);
      final stats = s.publicView().stats;
      expect(stats.turns, 3);
      expect(stats.largestPile, 3);
      expect(stats.played, {'A': 1, 'B': 2});
      expect(stats.challenges, {'C': 1});
      expect(stats.catches, {'C': 1});
      expect(BluffPublicView.fromJson(s.publicView().toJson()).stats.toJson(),
          stats.toJson());
      expect(_fourPlayerState().stats.turns, 0);
    });

    test('passes count once and never disclose an unchallenged bluff', () {
      var s = BluffEngine.apply(
              _fourPlayerState(),
              const PlayCardsAction(
                  playerId: 'A',
                  cardIds: ['a1', 'a2', 'a3'],
                  declaredRank: Rank.ace))
          .state;
      for (final id in ['B', 'C', 'D']) {
        s = BluffEngine.apply(s, PassAction(playerId: id)).state;
      }
      expect(s.winnerPlayerId, 'A');
      expect(s.stats.turns, 4);
      expect(s.stats.largestPile, 3);
      expect(s.stats.challenges, isEmpty);
      expect(s.stats.catches, isEmpty);
      expect(s.stats.toJson().toString(), isNot(contains('a3')));
    });

    test('rejects out-of-turn play, empty play, and wrong rank', () {
      var state = _fourPlayerState();
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1', 'a2'],
          declaredRank: Rank.ace,
        ),
      ).state;

      // Out of turn (C instead of B)
      expect(
        () => BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'C',
            cardIds: <String>['c1', 'c2'],
            declaredRank: Rank.ace,
          ),
        ),
        throwsA(isA<BluffInvalidActionException>()),
      );

      // Empty selection
      expect(
        () => BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: <String>[],
            declaredRank: Rank.ace,
          ),
        ),
        throwsA(isA<BluffInvalidActionException>()),
      );

      // Wrong declared rank (king instead of ace)
      expect(
        () => BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: <String>['b1', 'b2'],
            declaredRank: Rank.king,
          ),
        ),
        throwsA(isA<BluffInvalidActionException>()),
      );
    });

    test('a player can respond with fewer cards including their entire hand',
        () {
      var state = _fourPlayerState(
        customHands: <String, List<PlayingCard>>{
          'A': <PlayingCard>[
            _card('a1', Suit.spades, Rank.ace),
            _card('a2', Suit.hearts, Rank.ace),
            _card('a3', Suit.clubs, Rank.five),
          ],
          'B': <PlayingCard>[
            _card('b1', Suit.diamonds, Rank.king),
          ],
          'C': <PlayingCard>[
            _card('c1', Suit.clubs, Rank.queen),
            _card('c2', Suit.diamonds, Rank.four),
          ],
          'D': <PlayingCard>[
            _card('d1', Suit.hearts, Rank.ace),
            _card('d2', Suit.clubs, Rank.seven),
          ],
        },
      );

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1', 'a2'],
          declaredRank: Rank.ace,
        ),
      ).state;

      final reply = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: <String>['b1'],
            declaredRank: Rank.ace,
          )).state;
      expect(reply.publicView().lastPlayCount, 1);
      expect(reply.pendingWinnerPlayerId, 'B');

      // B can pass
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      expect(state.currentTurnPlayerId, equals('C'));
    });
  });

  group('First passer & N consecutive passes', () {
    test(
        'Scenario A: N=4 consecutive passes discards pile and B starts next round',
        () {
      var state = _fourPlayerState();

      // A plays
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      expect(state.firstPasserId, isNull);
      expect(state.consecutivePasses, equals(0));

      // B passes -> firstPasser = B
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      expect(state.firstPasserId, equals('B'));
      expect(state.consecutivePasses, equals(1));

      // C passes
      state = BluffEngine.apply(state, const PassAction(playerId: 'C')).state;
      expect(state.firstPasserId, equals('B'));
      expect(state.consecutivePasses, equals(2));

      // D passes (3 passes, pile NOT discarded yet!)
      state = BluffEngine.apply(state, const PassAction(playerId: 'D')).state;
      expect(state.consecutivePasses, equals(3));
      expect(state.pile.length, equals(1));
      expect(state.currentTurnPlayerId, equals('A'));

      // A passes -> 4th consecutive pass == N -> discard pile, B starts next round!
      final result = BluffEngine.apply(state, const PassAction(playerId: 'A'));
      state = result.state;

      expect(state.pile, isEmpty);
      expect(state.firstPasserId, isNull);
      expect(state.consecutivePasses, equals(0));
      expect(state.declaredRank, isNull);
      expect(state.publicView().requiredCardCount, isNull);
      expect(state.currentTurnPlayerId, equals('B'));
      expect(result.events.whereType<PileDiscardedEvent>().length, equals(1));
    });

    test('Scenario B: new play resets firstPasserId and consecutivePasses', () {
      var state = _fourPlayerState();

      // A plays
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;

      // B passes (firstPasser = B), C passes
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      state = BluffEngine.apply(state, const PassAction(playerId: 'C')).state;
      expect(state.firstPasserId, equals('B'));
      expect(state.consecutivePasses, equals(2));

      // D plays -> resets firstPasserId = null, consecutivePasses = 0
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'D',
          cardIds: <String>['d1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      expect(state.firstPasserId, isNull);
      expect(state.consecutivePasses, equals(0));
      expect(state.currentTurnPlayerId, equals('A'));

      // A passes -> new firstPasser = A (1)
      state = BluffEngine.apply(state, const PassAction(playerId: 'A')).state;
      expect(state.firstPasserId, equals('A'));
      expect(state.consecutivePasses, equals(1));

      // B passes (2) - B had opportunity to challenge D here
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      // C passes (3)
      state = BluffEngine.apply(state, const PassAction(playerId: 'C')).state;
      expect(state.currentTurnPlayerId, equals('D'));

      // D passes (4 == N) -> pile discarded, A starts next round!
      state = BluffEngine.apply(state, const PassAction(playerId: 'D')).state;
      expect(state.pile, isEmpty);
      expect(state.firstPasserId, isNull);
      expect(state.consecutivePasses, equals(0));
      expect(state.currentTurnPlayerId, equals('A'));
    });
  });

  group('Challenge resolution & winning', () {
    test(
        'caught bluff: challenged player takes pile and challenger gets next turn',
        () {
      var state = _fourPlayerState();

      // A bluffs: plays 'a3' (5 of clubs) declaring Ace
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a3'],
          declaredRank: Rank.ace,
        ),
      ).state;

      // B challenges A
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;

      expect(state.pile, isEmpty);
      expect(state.hands['A']!.length, equals(3)); // got 'a3' back
      expect(state.hands['B']!.length, equals(3));
      expect(state.currentTurnPlayerId, equals('B'));
      expect(state.lastChallengeSummary?.wasBluff, isTrue);
    });

    test(
        'truthful play: challenger takes pile and challenged player gets next turn',
        () {
      var state = _fourPlayerState();

      // A plays 'a1' (Ace of spades) truthfully declaring Ace
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;

      // B challenges A
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;

      expect(state.pile, isEmpty);
      expect(state.hands['A']!.length, equals(2));
      expect(state.hands['B']!.length, equals(4)); // B picked up A's card
      expect(state.currentTurnPlayerId, equals('A'));
      expect(state.lastChallengeSummary?.wasBluff, isFalse);
    });

    test('final-card bluff caught does not win', () {
      var state = _fourPlayerState(
        customHands: <String, List<PlayingCard>>{
          'A': <PlayingCard>[_card('a3', Suit.clubs, Rank.five)],
          'B': <PlayingCard>[_card('b1', Suit.diamonds, Rank.king)],
          'C': <PlayingCard>[_card('c1', Suit.clubs, Rank.queen)],
          'D': <PlayingCard>[_card('d1', Suit.hearts, Rank.ace)],
        },
      );

      // A plays last card bluffing Ace
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a3'],
          declaredRank: Rank.ace,
        ),
      ).state;

      expect(state.pendingWinnerPlayerId, equals('A'));
      expect(state.winnerPlayerId, isNull);

      // B passes, C challenges A!
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'C'),
      ).state;

      expect(state.winnerPlayerId, isNull);
      expect(state.pendingWinnerPlayerId, isNull);
      expect(state.hands['A']!.length, equals(1));
      expect(state.currentTurnPlayerId, equals('C'));
    });

    test('final-card truthful play wins after N-1 passes', () {
      var state = _fourPlayerState(
        customHands: <String, List<PlayingCard>>{
          'A': <PlayingCard>[_card('a1', Suit.spades, Rank.ace)],
          'B': <PlayingCard>[_card('b1', Suit.diamonds, Rank.king)],
          'C': <PlayingCard>[_card('c1', Suit.clubs, Rank.queen)],
          'D': <PlayingCard>[_card('d1', Suit.hearts, Rank.ace)],
        },
      );

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;

      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      state = BluffEngine.apply(state, const PassAction(playerId: 'C')).state;
      expect(
          state.winnerPlayerId, isNull); // D still gets a chance to challenge!

      state = BluffEngine.apply(state, const PassAction(playerId: 'D')).state;
      expect(state.winnerPlayerId, equals('A'));
    });

    test('final-card truthful play wins immediately if challenged', () {
      var state = _fourPlayerState(
        customHands: <String, List<PlayingCard>>{
          'A': <PlayingCard>[_card('a1', Suit.spades, Rank.ace)],
          'B': <PlayingCard>[_card('b1', Suit.diamonds, Rank.king)],
          'C': <PlayingCard>[_card('c1', Suit.clubs, Rank.queen)],
          'D': <PlayingCard>[_card('d1', Suit.hearts, Rank.ace)],
        },
      );

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;

      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;

      expect(state.winnerPlayerId, equals('A'));
      expect(state.hands['B']!.length, equals(2));
    });

    test('challenging multi-card accumulated pile awards all cards to loser',
        () {
      var state = _fourPlayerState();

      // A plays 'a1' (Ace of spades), B plays 'b2' (2 of spades, bluffing Ace)
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'B',
          cardIds: <String>['b2'],
          declaredRank: Rank.ace,
        ),
      ).state;

      expect(state.pile.length, equals(2));

      // C challenges B -> B was bluffing, so B collects both a1 and b2
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'C'),
      ).state;

      expect(state.pile, isEmpty);
      expect(
        state.hands['B']!.map((c) => c.cardId),
        containsAll(<String>['a1', 'b2']),
      );
      expect(state.hands['B']!.length, equals(4));
      expect(state.currentTurnPlayerId, equals('C'));
    });
  });

  group('Additional invalid-action guards', () {
    test('rejects challenging when pile is empty', () {
      var state = _fourPlayerState();

      // Opening turn (empty pile)
      expect(
        () => BluffEngine.apply(state, const ChallengeAction(playerId: 'A')),
        throwsA(isA<BluffInvalidActionException>()),
      );

      // After a challenge clears the pile
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;

      expect(state.pile, isEmpty);
      expect(
        () => BluffEngine.apply(state, const ChallengeAction(playerId: 'A')),
        throwsA(isA<BluffInvalidActionException>()),
      );
    });

    test('rejects challenging your own play', () {
      var state = _fourPlayerState();
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
      state = BluffEngine.apply(state, const PassAction(playerId: 'C')).state;
      state = BluffEngine.apply(state, const PassAction(playerId: 'D')).state;

      // Turn returns to A; A cannot challenge A's own play
      expect(state.currentTurnPlayerId, equals('A'));
      expect(
        () => BluffEngine.apply(state, const ChallengeAction(playerId: 'A')),
        throwsA(isA<BluffInvalidActionException>()),
      );
    });

    test('rejects playing while pendingWinnerPlayerId is active', () {
      var state = _fourPlayerState(
        customHands: <String, List<PlayingCard>>{
          'A': <PlayingCard>[_card('a1', Suit.spades, Rank.ace)],
          'B': <PlayingCard>[_card('b1', Suit.diamonds, Rank.king)],
          'C': <PlayingCard>[_card('c1', Suit.clubs, Rank.queen)],
          'D': <PlayingCard>[_card('d1', Suit.hearts, Rank.ace)],
        },
      );

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;

      expect(state.pendingWinnerPlayerId, equals('A'));
      expect(
        () => BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: <String>['b1'],
            declaredRank: Rank.ace,
          ),
        ),
        throwsA(isA<BluffInvalidActionException>()),
      );
    });

    test('rejects all actions after a winner has been declared', () {
      var state = _fourPlayerState(
        customHands: <String, List<PlayingCard>>{
          'A': <PlayingCard>[_card('a1', Suit.spades, Rank.ace)],
          'B': <PlayingCard>[_card('b1', Suit.diamonds, Rank.king)],
          'C': <PlayingCard>[_card('c1', Suit.clubs, Rank.queen)],
          'D': <PlayingCard>[_card('d1', Suit.hearts, Rank.ace)],
        },
      );

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;

      expect(state.winnerPlayerId, equals('A'));
      expect(
        () => BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: <String>['b1'],
            declaredRank: Rank.king,
          ),
        ),
        throwsA(isA<BluffInvalidActionException>()),
      );
      expect(
        () => BluffEngine.apply(state, const PassAction(playerId: 'B')),
        throwsA(isA<BluffInvalidActionException>()),
      );
      expect(
        () => BluffEngine.apply(state, const ChallengeAction(playerId: 'B')),
        throwsA(isA<BluffInvalidActionException>()),
      );
    });
  });
}
