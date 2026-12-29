import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/hand_privacy.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  Finder playFlights() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('play_flight_'),
  );

  Finder dealFlights() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('deal_flight_'),
  );

  test('consecutive offline bot matches increment matchNumber', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final runner = container.read(botMatchProvider.notifier);
    runner.startMatch(
      config: const BluffConfig(playerIds: ['You', 'Bot Alex']),
      speed: BotSpeed.fast,
      seed: 11,
      startPaused: true,
    );
    expect(container.read(botMatchProvider).matchNumber, 1);

    runner.restartSameSeed();
    expect(container.read(botMatchProvider).matchNumber, 2);
  });

  testWidgets(
    'privacy toggle during opening deal does not replay deal after first settle',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': const [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
            PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
          ],
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.two, cardId: 'b1'),
          ],
        },
      );
      final view = state.viewFor('a');

      Widget buildPrivacy({required bool hidden}) => UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 360,
              child: HandPrivacy(
                hidden: hidden,
                foreground: true,
                myTurn: true,
                child: CurvedHandSurface(
                  hand: view.hand,
                  playerView: view,
                  sessionId: 'bot',
                  matchNumber: 1,
                  selectedCardIds: const <String>{},
                  onSelectionChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildPrivacy(hidden: false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(dealFlights(), findsNWidgets(2));
      await tester.pumpAndSettle();
      expect(dealFlights(), findsNothing);

      // Toggle privacy on and off before first move -> deal must NOT replay.
      await tester.pumpWidget(buildPrivacy(hidden: true));
      await tester.pump();
      await tester.pumpWidget(buildPrivacy(hidden: false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(dealFlights(), findsNothing);
    },
  );

  testWidgets(
    'local accepted play animates face-up -> host CardBack (capped at 8), while rejected play animates nothing',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final aCards = [
        for (var i = 0; i < 10; i++)
          PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a$i'),
      ];
      var state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': aCards,
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'b1'),
          ],
        },
      );

      Widget buildHand(BluffPlayerView view, Set<String> selected) =>
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: CardBackTheme(
                design: 4,
                child: Scaffold(
                  body: SizedBox(
                    height: 360,
                    child: CurvedHandSurface(
                      hand: view.hand,
                      playerView: view,
                      sessionId: 'sess_p',
                      matchNumber: 1,
                      selectedCardIds: selected,
                      grouped: false,
                      onSelectionChanged: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          );

      final selectedIds = {for (var i = 0; i < 9; i++) 'a$i'};
      await tester.pumpWidget(buildHand(state.viewFor('a'), selectedIds));
      await tester.pumpAndSettle();

      // Rejected / unconfirmed rebuild (same hand) -> zero play flights.
      await tester.pumpWidget(buildHand(state.viewFor('a'), selectedIds));
      await tester.pump(const Duration(milliseconds: 40));
      expect(playFlights(), findsNothing);

      // Accepted 9-card play -> capped at 8 flights, transitions to CardBack(design 4).
      state = BluffEngine.apply(
        state,
        PlayCardsAction(
          playerId: 'a',
          cardIds: selectedIds.toList(),
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(buildHand(state.viewFor('a'), const <String>{}));
      await tester.pump(const Duration(milliseconds: 20));
      expect(playFlights(), findsNWidgets(8));

      // Past 35% of flight -> transitions to face-down CardBack.
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        find.descendant(
          of: playFlights().first,
          matching: find.byType(CardBack),
        ),
        findsOneWidget,
      );

      await tester.pumpAndSettle();
      expect(playFlights(), findsNothing);

      // Challenge interruption clears any active flight cleanly.
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'b'),
      ).state;
      await tester.pumpWidget(buildHand(state.viewFor('a'), const <String>{}));
      await tester.pump();
      expect(playFlights(), findsNothing);
    },
  );

  testWidgets(
    'MasterTableView animates remote play from seat and suppresses duplicate overlay for local play',
    (tester) async {
      var state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': const [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
            PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
          ],
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'b1'),
            PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'b2'),
          ],
        },
      );

      Widget buildTable(BluffPublicView view) => MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 300,
            child: MasterTableView(
              publicView: view,
              localPlayerId: 'a',
              gameLog: const <String>[],
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildTable(state.publicView()));
      await tester.pumpAndSettle();

      // Local play ('a') -> MasterTableView holds TablePile at 0 during flight, no duplicate play_0 overlay.
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'a',
          cardIds: ['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(buildTable(state.publicView()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('play_0')), findsNothing);
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        0,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        1,
      );

      // Remote play ('b') -> MasterTableView animates play_0 from seat 'b' to pile.
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'b',
          cardIds: ['b1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(buildTable(state.publicView()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('play_0')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        2,
      );
    },
  );
}
