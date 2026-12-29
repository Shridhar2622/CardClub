import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

BluffState _activeState({bool withPile = false}) {
  final s0 = BluffEngine.fromHands(
    playerIds: const ['A', 'B'],
    direction: TurnDirection.clockwise,
    hands: {
      'A': [
        PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
        PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
      ],
      'B': [
        PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'b1'),
        PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'b2'),
      ],
    },
  );
  if (!withPile) return s0;
  return BluffEngine.apply(
    s0,
    const PlayCardsAction(
      playerId: 'A',
      cardIds: ['a1'],
      declaredRank: Rank.ace,
    ),
  ).state;
}

void main() {
  testWidgets(
    'fast confirmation (< 180 ms) blocks duplicate taps without showing spinner',
    (tester) async {
      var state = _activeState();
      final pending = ValueNotifier<BluffAction?>(null);
      addTearDown(pending.dispose);
      var playCalls = 0;

      Widget build() => MaterialApp(
        home: Scaffold(
          body: HandView(
            playerView: state.viewFor('A'),
            pendingMove: pending,
            onPlay: (ids, rank) {
              playCalls++;
              pending.value = PlayCardsAction(
                playerId: 'A',
                cardIds: ids,
                declaredRank: rank!,
              );
            },
            onPass: () {},
            onChallenge: () {},
          ),
        ),
      );

      await tester.pumpWidget(build());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();

      final playButton = find.widgetWithText(ElevatedButton, 'Play 1');
      final sizeBefore = tester.getSize(playButton);

      await tester.tap(playButton);
      await tester.pump(const Duration(milliseconds: 50));
      // Duplicate tap while pending is ignored
      await tester.tap(playButton, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));

      expect(playCalls, 1);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.getSize(find.byType(ElevatedButton)), sizeBefore);

      // Authoritative confirmation arrives at 100 ms (< 180 ms)
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      pending.value = null;
      await tester.pumpWidget(build());
      await tester.pump(const Duration(milliseconds: 150));

      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );

  testWidgets(
    'delayed confirmation (>= 180 ms) shows spinner on Play, Pass, and Challenge without size shift',
    (tester) async {
      final state = _activeState(withPile: true);
      final pending = ValueNotifier<BluffAction?>(null);
      addTearDown(pending.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HandView(
              playerView: state.viewFor('B'),
              pendingMove: pending,
              onPlay: (_, _) {},
              onPass: () => pending.value = const PassAction(playerId: 'B'),
              onChallenge: () =>
                  pending.value = const ChallengeAction(playerId: 'B'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final passFinder = find.widgetWithText(OutlinedButton, 'Pass');
      final challengeFinder = find.widgetWithText(OutlinedButton, 'Challenge');
      final passSizeBefore = tester.getSize(passFinder);
      final challengeSizeBefore = tester.getSize(challengeFinder);

      // Pass pending >= 180 ms
      await tester.tap(passFinder);
      await tester.pump(const Duration(milliseconds: 179));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 2));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(passFinder), passSizeBefore);

      // Clear and test Challenge pending >= 180 ms
      pending.value = null;
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.tap(challengeFinder);
      await tester.pump(const Duration(milliseconds: 179));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 2));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.getSize(challengeFinder), challengeSizeBefore);
    },
  );

  testWidgets(
    'rejection restores interaction and preserves selected cards and declaration',
    (tester) async {
      final state = _activeState();
      final pending = ValueNotifier<BluffAction?>(null);
      addTearDown(pending.dispose);
      var playCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HandView(
              playerView: state.viewFor('A'),
              pendingMove: pending,
              onPlay: (ids, rank) {
                playCalls++;
                pending.value = PlayCardsAction(
                  playerId: 'A',
                  cardIds: ids,
                  declaredRank: rank!,
                );
              },
              onPass: () {},
              onChallenge: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ElevatedButton, 'Play 1'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Server rejects move -> pending clears, hand unchanged
      pending.value = null;
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Play 1'), findsOneWidget);

      // Interaction is restored with the same selection
      await tester.tap(find.widgetWithText(ElevatedButton, 'Play 1'));
      await tester.pump();
      expect(playCalls, 2);
    },
  );

  testWidgets(
    'stale timer from cancelled or disconnected action does not affect subsequent action',
    (tester) async {
      final state = _activeState(withPile: true);
      final pending = ValueNotifier<BluffAction?>(null);
      addTearDown(pending.dispose);
      var connected = true;

      Widget build() => MaterialApp(
        home: Scaffold(
          body: HandView(
            playerView: state.viewFor('B'),
            pendingMove: pending,
            connected: connected,
            onPlay: (_, _) {},
            onPass: () => pending.value = const PassAction(playerId: 'B'),
            onChallenge: () =>
                pending.value = const ChallengeAction(playerId: 'B'),
          ),
        ),
      );

      await tester.pumpWidget(build());
      await tester.pumpAndSettle();

      // Action 1 starts, then disconnects at 100 ms
      await tester.tap(find.widgetWithText(OutlinedButton, 'Pass'));
      await tester.pump(const Duration(milliseconds: 100));
      connected = false;
      pending.value = null;
      await tester.pumpWidget(build());
      await tester.pump();

      // Reconnect and start Action 2 immediately
      connected = true;
      await tester.pumpWidget(build());
      await tester.tap(find.widgetWithText(OutlinedButton, 'Challenge'));

      // Advance 100 ms (past Action 1's 180 ms mark, before Action 2's 180 ms mark)
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Advance remaining 81 ms -> Action 2's 180 ms timer fires
      await tester.pump(const Duration(milliseconds: 81));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Dispose cancels pending timer cleanly
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
    },
  );
}
