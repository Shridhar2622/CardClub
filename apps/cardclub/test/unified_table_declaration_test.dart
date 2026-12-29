import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

PlayingCard _c(String id, Suit s, Rank r) =>
    PlayingCard(cardId: id, suit: s, rank: r);

BluffState _threePlayerState() {
  return BluffEngine.fromHands(
    playerIds: const <String>['p1', 'p2', 'p3'],
    direction: TurnDirection.clockwise,
    hands: <String, List<PlayingCard>>{
      'p1': <PlayingCard>[
        _c('a1', Suit.spades, Rank.queen),
        _c('a2', Suit.hearts, Rank.queen),
        _c('a3', Suit.diamonds, Rank.queen),
        _c('a4', Suit.clubs, Rank.ace),
      ],
      'p2': <PlayingCard>[
        _c('b1', Suit.clubs, Rank.queen),
        _c('b2', Suit.spades, Rank.king),
        _c('b3', Suit.hearts, Rank.two),
      ],
      'p3': <PlayingCard>[
        _c('c1', Suit.diamonds, Rank.five),
        _c('c2', Suit.clubs, Rank.six),
      ],
    },
  );
}

void main() {
  group('Unit 3L.9 Unified Master Table & Live Declaration Display', () {
    testWidgets(
      'displays "You declared" vs player name, cumulative pile vs latest play, pass persistence, consecutive identical plays, and challenge reset',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        const names = <String, String>{
          'p1': 'Shridhar With A Very Long Name',
          'p2': 'Surya',
          'p3': 'Rahul',
        };

        var state = _threePlayerState();

        Future<void> pumpTable({
          String? localPlayerId,
          bool compact = true,
        }) async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                backgroundColor: Colors.black,
                body: MasterTableView(
                  publicView: state.publicView(),
                  gameLog: const <String>[],
                  playerNames: names,
                  localPlayerId: localPlayerId,
                  compact: compact,
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        // Opening state: no cards played, Pile: 0.
        await pumpTable(localPlayerId: 'p2');
        expect(find.text('No cards played'), findsOneWidget);
        expect(find.text('Pile: 0'), findsOneWidget);

        // p1 plays 3 cards truthfully as Queen -> p2 sees "Shridhar... declared", "3 × Q", "3 Queens", "Pile: 3".
        state = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'p1',
            cardIds: <String>['a1', 'a2', 'a3'],
            declaredRank: Rank.queen,
          ),
        ).state;
        await pumpTable(localPlayerId: 'p2');
        expect(
          find.text('Shridhar With A Very Long Name declared'),
          findsOneWidget,
        );
        expect(find.text('3 × Q'), findsOneWidget);
        expect(find.text('3 Queens'), findsOneWidget);
        expect(find.text('Pile: 3'), findsOneWidget);
        expect(find.byType(PlayingCardWidget), findsNothing);

        // p2 bluffs 2 cards (Queen + King) as Queen -> p2 sees "You declared", "2 × Q", "2 Queens", "Pile: 5".
        // Truthful and bluff plays produce identical public structure.
        state = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'p2',
            cardIds: <String>['b1', 'b2'],
            declaredRank: Rank.queen,
          ),
        ).state;
        await pumpTable(localPlayerId: 'p2');
        expect(find.text('You declared'), findsOneWidget);
        expect(find.text('2 × Q'), findsOneWidget);
        expect(find.text('2 Queens'), findsOneWidget);
        expect(find.text('Pile: 5'), findsOneWidget);

        // p3 passes -> declaration persists ("You declared", "2 × Q", "Pile: 5").
        state = BluffEngine.apply(
          state,
          const PassAction(playerId: 'p3'),
        ).state;
        await pumpTable(localPlayerId: 'p2');
        expect(find.text('You declared'), findsOneWidget);
        expect(find.text('2 × Q'), findsOneWidget);
        expect(find.text('Pile: 5'), findsOneWidget);

        // Dedicated Master Table (localPlayerId == null) shows actual name "Surya declared".
        await pumpTable(localPlayerId: null, compact: false);
        expect(find.text('Surya declared'), findsOneWidget);
        expect(find.text('2 × Q'), findsOneWidget);
        expect(find.text('Pile: 5'), findsOneWidget);

        // p1 challenges p2 -> pile resets to 0 and declaration clears to "No cards played".
        state = BluffEngine.apply(
          state,
          const ChallengeAction(playerId: 'p1'),
        ).state;
        await pumpTable(localPlayerId: 'p2');
        expect(find.text('No cards played'), findsOneWidget);
        expect(find.text('Pile: 0'), findsOneWidget);
        expect(find.text('2 × Q'), findsNothing);
      },
    );

    testWidgets(
      'host (Mode 1) and guest (Mode 3) use identical split layout and collapsed handle summary',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final state = BluffEngine.apply(
          _threePlayerState(),
          const PlayCardsAction(
            playerId: 'p1',
            cardIds: <String>['a1', 'a2'],
            declaredRank: Rank.queen,
          ),
        ).state;

        for (final mode in <HostingMode>[
          HostingMode.mode1HostPlays,
          HostingMode.mode3PlayerDevice,
        ]) {
          final container = ProviderContainer();
          container
              .read(bluffControllerProvider.notifier)
              .startFromState(
                state: state,
                hostingMode: mode,
                localViewerId: mode == HostingMode.mode1HostPlays ? 'p1' : 'p2',
              );

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(home: BluffGameScreen(key: ValueKey(mode))),
            ),
          );
          await tester.pumpAndSettle();

          // Both host and guest render MasterTableView + draggable tableGrip.
          expect(find.byType(MasterTableView), findsOneWidget);
          expect(find.byKey(const ValueKey('tableGrip')), findsOneWidget);
          expect(find.text('2 × Q'), findsOneWidget);
          expect(find.text('Pile: 2'), findsOneWidget);

          // Collapse table -> compact handle summary shows latest declaration ONCE.
          await tester.tap(find.byKey(const ValueKey('tableGrip')));
          await tester.pumpAndSettle();
          expect(find.byType(MasterTableView), findsNothing);
          expect(find.textContaining('2 × Q'), findsOneWidget);
          expect(find.textContaining('claimed 2 Queens'), findsNothing);

          container.dispose();
        }
      },
    );

    testWidgets(
      'private reveal dismisses locally, preserves selection/declaration, stays dismissed on sort/rebuild, reappears on new challenge, and avoids duplicate challenge banners',
      (tester) async {
        tester.view.physicalSize = const Size(390, 820);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        var state = _threePlayerState();
        state = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'p1',
            cardIds: <String>['a1'],
            declaredRank: Rank.queen,
          ),
        ).state;
        state = BluffEngine.apply(
          state,
          const ChallengeAction(playerId: 'p2'),
        ).state;

        final container = ProviderContainer();
        addTearDown(container.dispose);
        container
            .read(bluffControllerProvider.notifier)
            .startFromState(
              state: state,
              hostingMode: HostingMode.mode1HostPlays,
              localViewerId: 'p2',
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: BluffGameScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Challenger sees Private Reveal, NOT a duplicate public challenge banner simultaneously.
        expect(find.textContaining('Private Reveal'), findsOneWidget);
        expect(find.textContaining('told the truth ·'), findsNothing);

        // Select Queen stack (2 Queens: a1 + b1) before dismissing reveal.
        final queenStack = find.byKey(const ValueKey('lower_queen'));
        await tester.ensureVisible(queenStack);
        await tester.tap(queenStack);
        await tester.pumpAndSettle();
        expect(find.text('Playing as 2 Queens'), findsOneWidget);

        // Dismiss Private Reveal -> immediately hidden, selection & declaration preserved.
        final dismissBtn = find.byKey(const ValueKey('dismissPrivateReveal'));
        await tester.ensureVisible(dismissBtn);
        await tester.tap(dismissBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Private Reveal'), findsNothing);
        expect(find.text('Playing as 2 Queens'), findsOneWidget);

        // Sort does not bring back dismissed reveal.
        final sortBtn = find.byTooltip('Sort by rank and suit');
        await tester.ensureVisible(sortBtn);
        await tester.tap(sortBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Private Reveal'), findsNothing);

        // New play + new challenge -> Private Reveal reappears.
        state = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'p1',
            cardIds: <String>['a2'],
            declaredRank: Rank.queen,
          ),
        ).state;
        container
            .read(bluffControllerProvider.notifier)
            .startFromState(
              state: state,
              hostingMode: HostingMode.mode1HostPlays,
              localViewerId: 'p2',
            );
        await tester.pumpAndSettle();
        state = BluffEngine.apply(
          state,
          const ChallengeAction(playerId: 'p2'),
        ).state;
        container
            .read(bluffControllerProvider.notifier)
            .startFromState(
              state: state,
              hostingMode: HostingMode.mode1HostPlays,
              localViewerId: 'p2',
            );
        await tester.pumpAndSettle();
        expect(find.textContaining('Private Reveal'), findsOneWidget);
      },
    );
  });
}
