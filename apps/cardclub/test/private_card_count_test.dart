import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/hand_view/hand_privacy.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

BluffState _threePlayerState() => BluffEngine.fromHands(
  playerIds: const ['A', 'B', 'C'],
  direction: TurnDirection.clockwise,
  hands: {
    'A': [
      PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
      PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
      PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'a3'),
    ],
    'B': [
      for (var i = 0; i < 8; i++)
        PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'b$i'),
    ],
    'C': [PlayingCard(suit: Suit.clubs, rank: Rank.three, cardId: 'c1')],
  },
);

void main() {
  testWidgets(
    'HandView shows Your cards: N including selected cards and hides during privacy mode',
    (tester) async {
      var state = _threePlayerState();
      var hidden = false;

      Widget buildHand() => MaterialApp(
        home: Scaffold(
          body: HandPrivacy(
            hidden: hidden,
            foreground: true,
            myTurn: true,
            child: HandView(
              playerView: state.viewFor('A'),
              onPlay: (ids, rank) {},
              onPass: () {},
              onChallenge: () {},
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildHand());
      await tester.pumpAndSettle();
      expect(find.text('Your cards: 3'), findsOneWidget);

      // Selecting a card keeps Your cards: 3 until the play is accepted.
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      expect(find.text('Your cards: 3'), findsOneWidget);

      // Privacy mode hides the personal count along with the hand.
      hidden = true;
      await tester.pumpWidget(buildHand());
      await tester.pumpAndSettle();
      expect(find.text('Your cards: 3'), findsNothing);
      hidden = false;

      // After an accepted play of 1 card, personal count updates to 2.
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(buildHand());
      await tester.pumpAndSettle();
      expect(find.text('Your cards: 2'), findsOneWidget);
    },
  );

  testWidgets(
    'MasterTableView omits opponent card counts from text, tooltips, semantics, and decorative fans',
    (tester) async {
      final state = _threePlayerState();
      final pub = state.publicView();
      expect(pub.players.every((p) => p.cardCount == null), isTrue);

      for (final compact in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MasterTableView(
                compact: compact,
                publicView: pub,
                gameLog: const [],
                playerNames: const {'A': 'Alice', 'B': 'Bob', 'C': 'Charlie'},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Alice'), findsOneWidget);
        expect(find.text('Bob'), findsOneWidget);
        expect(find.text('Charlie'), findsOneWidget);
        // No counts in text or tooltips
        expect(find.textContaining('• 3'), findsNothing);
        expect(find.textContaining('• 8'), findsNothing);
        expect(find.textContaining('• 1'), findsNothing);
        expect(find.byTooltip('Alice • 3'), findsNothing);
        expect(find.byTooltip('Bob • 8'), findsNothing);
        expect(find.byTooltip('Charlie • 1'), findsNothing);

        // Decorative seat fans are identical (3 cards each) regardless of 3 vs 8 vs 1
        final seatFans = tester
            .widgetList<TableFan>(find.byType(TableFan))
            .where((f) => !f.pile)
            .toList();
        if (!compact) {
          expect(seatFans, hasLength(3));
        }
        expect(seatFans.every((f) => f.count == 3), isTrue);
      }
    },
  );

  test('collectionRecipient distinguishes challenges from N-pass discards and stale rebuilds', () {
    var s0 = _threePlayerState();
    final s1 = BluffEngine.apply(
      s0,
      const PlayCardsAction(
        playerId: 'A',
        cardIds: ['a1'],
        declaredRank: Rank.ace,
      ),
    ).state;

    // Truthful challenge: B challenges A -> B collects
    final challenged = BluffEngine.apply(
      s1,
      const ChallengeAction(playerId: 'B'),
    ).state;
    expect(collectionRecipient(s1.publicView(), challenged.publicView()), 'B');
    // Re-evaluating same state (rebuild/reconnect) does not retrigger
    expect(
      collectionRecipient(challenged.publicView(), challenged.publicView()),
      isNull,
    );

    // Ordinary N-pass discard after a prior challenge summary exists: must NOT trigger collection
    final s2 = BluffEngine.apply(
      challenged,
      const PlayCardsAction(
        playerId: 'A',
        cardIds: ['a2'],
        declaredRank: Rank.king,
      ),
    ).state;
    final p1 = BluffEngine.apply(s2, const PassAction(playerId: 'B')).state;
    final p2 = BluffEngine.apply(p1, const PassAction(playerId: 'C')).state;
    final discarded = BluffEngine.apply(
      p2,
      const PassAction(playerId: 'A'),
    ).state;
    expect(discarded.publicView().pileCount, 0);
    expect(
      collectionRecipient(p2.publicView(), discarded.publicView()),
      isNull,
    );
  });
}
