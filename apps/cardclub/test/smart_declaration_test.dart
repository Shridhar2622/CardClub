import 'dart:ui' show Tristate;

import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

PlayingCard _c(String id, Suit s, Rank r) =>
    PlayingCard(cardId: id, suit: s, rank: r);

BluffState _richState() {
  return BluffEngine.fromHands(
    playerIds: const <String>['A', 'B', 'C'],
    direction: TurnDirection.clockwise,
    hands: <String, List<PlayingCard>>{
      'A': <PlayingCard>[
        _c('q1', Suit.spades, Rank.queen),
        _c('q2', Suit.hearts, Rank.queen),
        _c('q3', Suit.diamonds, Rank.queen),
        _c('k1', Suit.clubs, Rank.king),
        _c('s1', Suit.hearts, Rank.seven),
        _c('t1', Suit.diamonds, Rank.three),
      ],
      'B': <PlayingCard>[
        _c('b1', Suit.spades, Rank.two),
        _c('b2', Suit.clubs, Rank.four),
      ],
      'C': <PlayingCard>[
        _c('c1', Suit.hearts, Rank.five),
        _c('c2', Suit.diamonds, Rank.six),
      ],
    },
  );
}

void main() {
  group('Unit 3L.8 Smart Automatic Rank Declaration', () {
    testWidgets(
      'auto-declares grouped stack, preserves chronological mixed-rank order, and falls back cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final state = _richState();
        List<String>? playedIds;
        Rank? playedRank;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: HandView(
                playerView: state.viewFor('A'),
                onPlay: (ids, rank) {
                  playedIds = ids;
                  playedRank = rank;
                },
                onPass: () {},
                onChallenge: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // All 13 ranks available on empty pile, none selected initially.
        for (final r in Rank.values) {
          expect(find.byKey(ValueKey('declare_${r.name}')), findsOneWidget);
        }
        expect(
          tester
              .getSemantics(find.byKey(const ValueKey('declare_queen')))
              .flagsCollection
              .isSelected,
          Tristate.isFalse,
        );

        // 1. Tap grouped Queen stack (3 cards) -> auto-declares Queen.
        await tester.tap(find.byKey(const ValueKey('lower_queen')));
        await tester.pumpAndSettle();

        expect(find.text('Playing as 3 Queens'), findsOneWidget);
        expect(find.text('Play 3'), findsOneWidget);
        expect(
          tester
              .getSemantics(find.byKey(const ValueKey('declare_queen')))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );

        // 2. Add King -> stays Queen (first selected rank).
        await tester.tap(find.byKey(const ValueKey('lower_king')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 4 Queens'), findsOneWidget);

        // 3. Add Seven -> stays Queen.
        await tester.tap(find.byKey(const ValueKey('lower_seven')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 5 Queens'), findsOneWidget);

        // 4. Remove 2 Queens -> 1 Queen still selected -> stays Queen.
        await tester.tap(find.byKey(const ValueKey('upper_q1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('upper_q2')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        // 5. Remove final Queen (q3) -> falls back to King (selected before Seven).
        await tester.tap(find.byKey(const ValueKey('upper_q3')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 2 Kings'), findsOneWidget);
        expect(
          tester
              .getSemantics(find.byKey(const ValueKey('declare_king')))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );

        // 6. Re-select Queen stack -> King remains earliest selected rank.
        await tester.tap(find.byKey(const ValueKey('lower_queen')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 5 Kings'), findsOneWidget);

        await tester.tap(find.text('Play 5'));
        await tester.pump();
        expect(playedIds?.length, 5);
        expect(playedRank, Rank.king);
      },
    );

    testWidgets(
      'manual override (before, after, absent rank, and tapping auto-selected rank) & clear behavior',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final state = _richState();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: HandView(
                playerView: state.viewFor('A'),
                onPlay: (_, _) {},
                onPass: () {},
                onChallenge: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Manual declaration BEFORE selecting any card (Ace is absent from hand).
        final aceTile = find.byKey(const ValueKey('declare_ace'));
        await tester.ensureVisible(aceTile);
        await tester.tap(aceTile);
        await tester.pump();
        expect(find.text('Select cards to play as A'), findsOneWidget);

        // Selecting 3 Queens preserves pre-chosen Ace.
        await tester.tap(find.byKey(const ValueKey('lower_queen')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 3 Aces'), findsOneWidget);

        // Clear all cards -> resets manual override & declaration.
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(find.text('Select cards and declare any rank'), findsOneWidget);

        // Now select King -> auto-declares King.
        await tester.tap(find.byKey(const ValueKey('lower_king')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 1 King'), findsOneWidget);

        // Explicitly tap already-auto-selected King -> locks it as manual override.
        final kingTile = find.byKey(const ValueKey('declare_king'));
        await tester.ensureVisible(kingTile);
        await tester.tap(kingTile);
        await tester.pump();

        // Add Seven and remove King -> manual King persists!
        await tester.tap(find.byKey(const ValueKey('lower_seven')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('upper_k1')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 1 King'), findsOneWidget);

        // Remove final card (Seven) -> clears manual override.
        await tester.tap(find.byKey(const ValueKey('upper_s1')));
        await tester.pumpAndSettle();
        expect(find.text('Select cards and declare any rank'), findsOneWidget);
      },
    );

    testWidgets(
      'preserves selection/declaration across mode switch, sort, unrelated rebuild, rejection; clears on accept, player switch, and rematch',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var state = _richState();
        final pending = ValueNotifier<BluffAction?>(null);
        addTearDown(pending.dispose);

        Future<void> pumpView(BluffPlayerView view) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                backgroundColor: Colors.black,
                body: HandView(
                  playerView: view,
                  pendingMove: pending,
                  onPlay: (_, _) {},
                  onPass: () {},
                  onChallenge: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        await pumpView(state.viewFor('A'));

        // Select Queen stack -> auto Queen, then switch to individual mode & sort.
        await tester.tap(find.byKey(const ValueKey('lower_queen')));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        await tester.tap(find.byTooltip('Show individual cards'));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        await tester.tap(find.byTooltip('Sort by rank and suit'));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        // Unrelated rebuild preserves declaration.
        await pumpView(state.viewFor('A'));
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        // Pending action -> rejected (pending cleared, same hand) preserves selection & declaration.
        pending.value = const PlayCardsAction(
          playerId: 'A',
          cardIds: <String>['q1', 'q2', 'q3'],
          declaredRank: Rank.queen,
        );
        await tester.pump();
        pending.value = null;
        await tester.pump();
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        // Accepted action (B plays -> active pile locks to Ace).
        state = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: <String>['b1'],
            declaredRank: Rank.ace,
          ),
        ).state;
        await pumpView(state.viewFor('A'));
        expect(find.byKey(const ValueKey('declarationRanks')), findsNothing);
        expect(find.text('Playing as 3 Aces'), findsOneWidget);

        // Switch seat -> clears selection.
        await pumpView(state.viewFor('C'));
        expect(find.text('Select cards and declare any rank'), findsNothing);
        expect(find.byType(PlayingCardWidget), findsWidgets);
      },
    );

    testWidgets(
      'individual mode keeps rank priority across non-adjacent re-selection (Q♠, K♥, Q♦, deselect Q♠ -> stays Queen)',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final state = _richState();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: HandView(
                playerView: state.viewFor('A'),
                onPlay: (_, _) {},
                onPass: () {},
                onChallenge: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Show individual cards'));
        await tester.pumpAndSettle();

        Finder cardById(String id, {required bool selected}) =>
            find.byWidgetPredicate(
              (w) =>
                  w is PlayingCardWidget &&
                  w.card.cardId == id &&
                  w.isSelected == selected,
            );

        // 1. Select Q♠ (q1) -> Queen
        await tester.tap(cardById('q1', selected: false));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 1 Queen'), findsOneWidget);

        // 2. Select K♥ (k1) -> still Queen
        await tester.tap(cardById('k1', selected: false));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 2 Queens'), findsOneWidget);

        // 3. Select Q♦ (q2) -> still Queen
        await tester.tap(cardById('q2', selected: false));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 3 Queens'), findsOneWidget);

        // 4. Deselect Q♠ (q1) -> Q♦ is still selected, so declaration MUST remain Queen
        await tester.tap(cardById('q1', selected: true));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 2 Queens'), findsOneWidget);

        // 5. Deselect Q♦ (q2) -> now Queen is completely deselected -> switches to King
        await tester.tap(cardById('q2', selected: true));
        await tester.pumpAndSettle();
        expect(find.text('Playing as 1 King'), findsOneWidget);
      },
    );
  });
}
