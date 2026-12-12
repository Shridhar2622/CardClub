import 'package:shared_models/shared_models.dart';
import 'package:test/test.dart';

void main() {
  group('PlayingCard', () {
    test('supports JSON round-trip and value equality', () {
      const card = PlayingCard(
        cardId: 'd0_spades_ace',
        suit: Suit.spades,
        rank: Rank.ace,
      );

      final json = card.toJson();
      final decoded = PlayingCard.fromJson(json);

      expect(decoded, equals(card));
      expect(decoded.cardId, equals('d0_spades_ace'));
      expect(decoded.suit, equals(Suit.spades));
      expect(decoded.rank, equals(Rank.ace));
    });

    test('cards from different decks with same suit/rank have distinct IDs',
        () {
      const cardA = PlayingCard(
        cardId: 'd0_hearts_king',
        suit: Suit.hearts,
        rank: Rank.king,
      );
      const cardB = PlayingCard(
        cardId: 'd1_hearts_king',
        suit: Suit.hearts,
        rank: Rank.king,
      );

      expect(cardA, isNot(equals(cardB)));
    });
  });

  group('Bluff views', () {
    test('BluffPlayerView JSON round-trip preserves hand and reveal', () {
      const card = PlayingCard(
        cardId: 'd0_clubs_seven',
        suit: Suit.clubs,
        rank: Rank.seven,
      );
      const publicView = BluffPublicView(
        playerIds: <String>['p1', 'p2', 'p3'],
        direction: TurnDirection.clockwise,
        players: <BluffPlayerSummary>[
          BluffPlayerSummary(playerId: 'p1', cardCount: 5),
          BluffPlayerSummary(playerId: 'p2', cardCount: 4),
          BluffPlayerSummary(playerId: 'p3', cardCount: 6),
        ],
        currentTurnPlayerId: 'p2',
        isOpeningPlay: false,
        pileCount: 2,
        declaredRank: Rank.ace,
        requiredCardCount: 2,
        lastPlayedByPlayerId: 'p1',
        lastPlayCount: 2,
        firstPasserId: null,
        consecutivePasses: 0,
        pendingWinnerPlayerId: null,
        winnerPlayerId: null,
        lastChallengeSummary: null,
      );
      const playerView = BluffPlayerView(
        playerId: 'p2',
        publicView: publicView,
        hand: <PlayingCard>[card],
        lastChallengeReveal: BluffChallengeReveal(
          challengerId: 'p2',
          challengedPlayerId: 'p1',
          declaredRank: Rank.ace,
          revealedCards: <PlayingCard>[card],
          wasBluff: true,
          pileSizeCollected: 2,
        ),
      );

      final decoded = BluffPlayerView.fromJson(playerView.toJson());
      expect(decoded.playerId, equals('p2'));
      expect(decoded.hand, equals(<PlayingCard>[card]));
      expect(decoded.lastChallengeReveal?.revealedCards,
          equals(<PlayingCard>[card]));
      expect(decoded.publicView.pileCount, equals(2));
    });
  });
}
