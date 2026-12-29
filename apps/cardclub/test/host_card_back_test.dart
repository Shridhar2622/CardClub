import 'dart:ui' show Tristate;

import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  test('CardBackTheme registry resolves IDs and falls back safely', () {
    expect(CardBackTheme.designs.length, 13);
    expect(CardBackTheme.indexForId('back_00'), 0);
    expect(CardBackTheme.indexForId('back_12'), 12);
    expect(CardBackTheme.indexForId(null), CardBackTheme.defaultDesign);
    expect(
      CardBackTheme.indexForId('unknown_future_back'),
      CardBackTheme.defaultDesign,
    );
    expect(CardBackTheme.idForIndex(7), 'back_07');
    expect(CardBackTheme.idForIndex(-1), 'back_07');
  });

  testWidgets(
    'CreateBluffGameScreen loads saved card back, displays previews, and saves selection',
    (tester) async {
      const channel = MethodChannel('cardclub/feedback');
      var savedData = <String, Object?>{'cardBack': 2};
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'read') return savedData;
        if (call.method == 'save') {
          savedData = Map<String, Object?>.from(call.arguments as Map);
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: CreateBluffGameScreen(isMultiplayer: false)),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Card Back'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Card Back'), findsOneWidget);

      // Saved design 2 (index 2 -> Card back 3) is selected initially.
      final back3 = find.bySemanticsLabel('Card back 3');
      expect(
        tester.getSemantics(back3).flagsCollection.isSelected,
        Tristate.isTrue,
      );

      // Tap Card back 1 (index 0) -> persists cardBack: 0.
      final back1 = find.bySemanticsLabel('Card back 1');
      await tester.tap(back1);
      await tester.pump();
      expect(savedData['cardBack'], 0);
    },
  );

  testWidgets(
    'multiplayer locks host card back and hides personal picker without overwriting saved offline preference',
    (tester) async {
      const channel = MethodChannel('cardclub/feedback');
      final savedData = <String, Object?>{'cardBack': 10};
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'read') return savedData;
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      final state = BluffEngine.fromHands(
        playerIds: const <String>['A', 'B'],
        direction: TurnDirection.clockwise,
        hands: const <String, List<PlayingCard>>{
          'A': <PlayingCard>[
            PlayingCard(cardId: 'a1', suit: Suit.spades, rank: Rank.ace),
          ],
          'B': <PlayingCard>[
            PlayingCard(cardId: 'b1', suit: Suit.hearts, rank: Rank.king),
          ],
        },
      );
      final pub = state.publicView();

      int? observedDesign;
      Widget buildHostFeedback(int? locked) => MaterialApp(
        home: Scaffold(
          body: GameFeedback(
            view: pub,
            foreground: true,
            bots: locked == null,
            fast: false,
            lockedCardBackDesign: locked,
            child: Builder(
              builder: (context) {
                observedDesign = CardBackTheme.of(context);
                return IconButton(
                  icon: const Icon(Icons.tune),
                  onPressed: () => GameFeedback.settings(context),
                );
              },
            ),
          ),
        ),
      );

      // Multiplayer: locked to host design 3, personal saved 10 untouched.
      await tester.pumpWidget(buildHostFeedback(3));
      await tester.pumpAndSettle();
      expect(observedDesign, 3);
      expect(savedData['cardBack'], 10);

      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      expect(find.text('Sounds'), findsOneWidget);
      expect(find.text('Card back'), findsNothing);

      // Close bottom sheet and leave multiplayer -> restores personal preference 10.
      Navigator.of(tester.element(find.text('Sounds'))).pop();
      await tester.pumpAndSettle();

      await tester.pumpWidget(buildHostFeedback(null));
      await tester.pumpAndSettle();
      expect(observedDesign, 10);

      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();
      expect(find.text('Card back'), findsOneWidget);
    },
  );
}
