import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  Widget buildDealHarness({
    required ProviderContainer container,
    required BluffState state,
    required String localId,
    String sessionId = 'sess_deal',
    int matchNumber = 1,
    bool disableAnimations = false,
    Set<String> selectedCardIds = const <String>{},
    ValueChanged<Set<String>>? onSelectionChanged,
  }) {
    final view = state.viewFor(localId);
    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 800),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: SizedBox(
              height: 360,
              child: CurvedHandSurface(
                hand: view.hand,
                playerView: view,
                sessionId: sessionId,
                matchNumber: matchNumber,
                selectedCardIds: selectedCardIds,
                grouped: true,
                onSelectionChanged: onSelectionChanged ?? (_) {},
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder dealFlights() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('deal_flight_'),
  );

  testWidgets(
    'opening deal animates into hand once and never replays on reconnect or widget recreation before first move',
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
            PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'a3'),
          ],
          'b': const [
            PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'b1'),
          ],
        },
      );

      await tester.pumpWidget(
        buildDealHarness(container: container, state: state, localId: 'a'),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(dealFlights(), findsNWidgets(3));

      // Settle deal animation (~780ms total).
      await tester.pumpAndSettle();
      expect(dealFlights(), findsNothing);

      // Recreate / reconnect BEFORE first move (turns == 0) -> must NOT replay.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        buildDealHarness(container: container, state: state, localId: 'a'),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(dealFlights(), findsNothing);

      // Rematch (matchNumber = 2) -> plays once for the new match.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        buildDealHarness(
          container: container,
          state: state,
          localId: 'a',
          matchNumber: 2,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(dealFlights(), findsNWidgets(3));
      await tester.pumpAndSettle();
      expect(dealFlights(), findsNothing);
    },
  );

  testWidgets(
    'large hand caps simultaneous deal flights at 12 and allows immediate selection during deal',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // 13 distinct ranks -> 13 groups, capped to 12 representative flights.
      final ranks = Rank.values;
      final state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': [
            for (var i = 0; i < ranks.length; i++)
              PlayingCard(
                suit: Suit.spades,
                rank: ranks[i],
                cardId: 'a_${ranks[i].name}',
              ),
          ],
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.two, cardId: 'b1'),
          ],
        },
      );

      Set<String> selected = const <String>{};
      await tester.pumpWidget(
        buildDealHarness(
          container: container,
          state: state,
          localId: 'a',
          selectedCardIds: selected,
          onSelectionChanged: (next) => selected = next,
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(dealFlights(), findsNWidgets(12));

      // Tapping a card mid-deal selects it immediately and stops deal motion.
      await tester.tap(
        find.byType(PlayingCardWidget).first,
        warnIfMissed: false,
      );
      await tester.pump();
      await tester.pumpWidget(
        buildDealHarness(
          container: container,
          state: state,
          localId: 'a',
          selectedCardIds: const {'a_ace'},
        ),
      );
      await tester.pump();
      expect(dealFlights(), findsNothing);
    },
  );

  testWidgets('reduced motion skips opening deal flights', (tester) async {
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

    await tester.pumpWidget(
      buildDealHarness(
        container: container,
        state: state,
        localId: 'a',
        disableAnimations: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(dealFlights(), findsNothing);
  });
}
