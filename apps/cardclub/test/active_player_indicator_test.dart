import 'dart:ui' show Tristate;

import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

PlayingCard _c(String id, Suit s, Rank r) =>
    PlayingCard(cardId: id, suit: s, rank: r);

BluffState _sampleMatch() {
  return BluffEngine.fromHands(
    playerIds: const <String>['A', 'B', 'C'],
    direction: TurnDirection.clockwise,
    hands: <String, List<PlayingCard>>{
      'A': <PlayingCard>[
        _c('a1', Suit.spades, Rank.king),
        _c('a2', Suit.hearts, Rank.ace),
      ],
      'B': <PlayingCard>[
        _c('b1', Suit.diamonds, Rank.seven),
        _c('b2', Suit.spades, Rank.four),
      ],
      'C': <PlayingCard>[
        _c('c1', Suit.clubs, Rank.queen),
        _c('c2', Suit.hearts, Rank.two),
      ],
    },
  );
}

void main() {
  testWidgets(
    'active player seat uses CardClub green border/glow, transitions turns, preserves last-play badge, and supports compact & full layouts',
    (tester) async {
      // A plays 1 card -> B becomes active turn; A retains last-play badge (1).
      var state = BluffEngine.apply(
        _sampleMatch(),
        const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['a1'],
          declaredRank: Rank.king,
        ),
      ).state;

      for (final compact in <bool>[false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: SizedBox(
                width: 412,
                height: compact ? 260 : 760,
                child: MasterTableView(
                  publicView: state.publicView(),
                  gameLog: const <String>['A played 1'],
                  compact: compact,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final seatB = find.byKey(const ValueKey('seat_B'));
        final seatA = find.byKey(const ValueKey('seat_A'));
        expect(seatB, findsOneWidget);
        expect(seatA, findsOneWidget);

        // Only B is active (Semantics selected == Tristate.isTrue).
        expect(
          tester.getSemantics(seatB).flagsCollection.isSelected,
          Tristate.isTrue,
        );
        expect(
          tester.getSemantics(seatA).flagsCollection.isSelected,
          Tristate.isFalse,
        );

        // Verify A no longer has the old seat played-count badge, while central declaration shows A's play.
        expect(
          tester.getSemantics(seatA).label,
          isNot(contains('last played 1 card')),
        );
        expect(find.text('A declared'), findsOneWidget);
        expect(find.text('1 × K'), findsOneWidget);
        expect(find.text('1 King'), findsOneWidget);

        // Verify B's AnimatedContainer uses CardClub green border & glow.
        final activeBox = tester.widget<AnimatedContainer>(
          find
              .descendant(of: seatB, matching: find.byType(AnimatedContainer))
              .first,
        );
        final activeDeco = activeBox.decoration! as BoxDecoration;
        expect((activeDeco.border! as Border).top.color, kCardClubGreen);
        expect(
          activeDeco.boxShadow!.first.color,
          kCardClubGreen.withValues(alpha: 0.35),
        );
        expect(activeBox.duration, const Duration(milliseconds: 210));

        // Verify A's AnimatedContainer is inactive (white24 border).
        final inactiveBox = tester.widget<AnimatedContainer>(
          find
              .descendant(of: seatA, matching: find.byType(AnimatedContainer))
              .first,
        );
        final inactiveDeco = inactiveBox.decoration! as BoxDecoration;
        expect((inactiveDeco.border! as Border).top.color, Colors.white24);
      }

      // B passes -> C becomes active; A still keeps last-play badge.
      state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              backgroundColor: Colors.black,
              body: MasterTableView(
                publicView: state.publicView(),
                gameLog: const <String>['B passed'],
                compact: false,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final seatC = find.byKey(const ValueKey('seat_C'));
      final seatB = find.byKey(const ValueKey('seat_B'));

      expect(
        tester.getSemantics(seatC).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      expect(
        tester.getSemantics(seatB).flagsCollection.isSelected,
        Tristate.isFalse,
      );
      expect(find.text('A declared'), findsOneWidget);
      expect(find.text('1 × K'), findsOneWidget);

      // Reduced motion disables AnimatedContainer duration.
      final reducedBox = tester.widget<AnimatedContainer>(
        find
            .descendant(of: seatC, matching: find.byType(AnimatedContainer))
            .first,
      );
      expect(reducedBox.duration, Duration.zero);
    },
  );
}
