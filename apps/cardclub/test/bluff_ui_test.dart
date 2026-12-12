import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

PlayingCard _c(String id, Suit s, Rank r) =>
    PlayingCard(cardId: id, suit: s, rank: r);

BluffState _sampleState() {
  return BluffEngine.fromHands(
    playerIds: const <String>['A', 'B', 'C'],
    direction: TurnDirection.clockwise,
    hands: <String, List<PlayingCard>>{
      'A': <PlayingCard>[
        _c('a1', Suit.spades, Rank.king),
        _c('a2', Suit.hearts, Rank.ace),
        _c('a3', Suit.clubs, Rank.three),
      ],
      'B': <PlayingCard>[
        // Note: B has NO Ace, so B must still be able to bluff Ace on an active Ace pile!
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
    'Mode 1: hand-derived rank picker, bluff on active pile, and challenger-only reveal',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(bluffControllerProvider.notifier)
          .startFromState(
            state: _sampleState(),
            hostingMode: HostingMode.mode1HostPlays,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BluffGameScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Seat counts & empty pile shown
      expect(find.text('A • 3'), findsOneWidget);
      expect(find.text('Pile: 0'), findsOneWidget);

      // Select card 'K' (a1) and declare 'A' (Ace) -> bluff!
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pump();
      await tester.tap(find.text('A').last);
      await tester.pump();

      expect(find.text('Selected: 1'), findsOneWidget);
      expect(find.text('Declaring: A'), findsOneWidget);

      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      expect(find.text('Pile: 1'), findsOneWidget);
      expect(find.text('Declared: A'), findsOneWidget);
      expect(find.text("B's Turn"), findsOneWidget);

      // Switch dev seat to B (who holds NO Aces)
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();

      // B still sees Declaring: A locked and can select a card to bluff or Challenge
      expect(find.text('Declaring: A'), findsOneWidget);
      expect(find.text('Your Turn'), findsOneWidget);

      // B challenges A!
      await tester.tap(find.text('Challenge'));
      await tester.pumpAndSettle();

      // B (challenger) sees the private reveal
      expect(find.textContaining('Private Reveal'), findsOneWidget);

      // Switch to C -> C must NOT see the private reveal!
      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Private Reveal'), findsNothing);
    },
  );

  testWidgets(
    'Mode 2: dedicated Master Table renders full-screen with Game Log',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(900, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(bluffControllerProvider.notifier)
          .startFromState(
            state: _sampleState(),
            hostingMode: HostingMode.mode2DedicatedTable,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BluffGameScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bluff • Master Table'), findsOneWidget);
      expect(find.text('Game Log'), findsOneWidget);
      expect(find.text('A • 3'), findsOneWidget);
    },
  );
}
