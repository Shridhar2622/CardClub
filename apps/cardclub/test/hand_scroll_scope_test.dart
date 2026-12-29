import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

List<PlayingCard> _makeHand(int count, {String prefix = 'c'}) {
  final cards = <PlayingCard>[];
  for (var i = 0; i < count; i++) {
    final suit = Suit.values[(i ~/ 13) % Suit.values.length];
    final rank = Rank.values[i % 13];
    cards.add(PlayingCard(suit: suit, rank: rank, cardId: '${prefix}_$i'));
  }
  return cards;
}

void main() {
  testWidgets(
    'scrollable lower and upper fans actually scroll without rebuilding unaffected fan cards',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final cases = <(int count, bool grouped)>[
        (26, false),
        (52, true),
        (52, false),
      ];

      for (final (count, grouped) in cases) {
        final hand = _makeHand(count);
        final selectedIds = {for (var i = 0; i < 14; i++) hand[i].cardId};

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CurvedHandSurface(
                hand: hand,
                selectedCardIds: selectedIds,
                grouped: grouped,
                onSelectionChanged: (_) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scrollables = find.byType(SingleChildScrollView);
        expect(scrollables, findsNWidgets(2), reason: '$count/$grouped');

        final upperCtrl = tester
            .widget<SingleChildScrollView>(scrollables.first)
            .controller!;
        final lowerCtrl = tester
            .widget<SingleChildScrollView>(scrollables.last)
            .controller!;
        expect(upperCtrl.position.maxScrollExtent, greaterThan(0));
        expect(lowerCtrl.position.maxScrollExtent, greaterThan(0));

        final upperBefore = tester
            .widgetList<PlayingCardWidget>(
              find.descendant(
                of: scrollables.first,
                matching: find.byType(PlayingCardWidget),
              ),
            )
            .toList();
        expect(upperBefore, isNotEmpty);

        // Scroll lower fan and verify offset actually changes.
        final lowerOffsetBefore = lowerCtrl.offset;
        await tester.drag(scrollables.last, const Offset(-120, 0));
        await tester.pump();
        expect(lowerCtrl.offset, isNot(lowerOffsetBefore));

        final upperAfter = tester
            .widgetList<PlayingCardWidget>(
              find.descendant(
                of: scrollables.first,
                matching: find.byType(PlayingCardWidget),
              ),
            )
            .toList();
        expect(upperAfter.length, upperBefore.length);
        for (var i = 0; i < upperBefore.length; i++) {
          expect(
            identical(upperBefore[i], upperAfter[i]),
            isTrue,
            reason: 'upper card $i ($count/$grouped)',
          );
        }

        // Scroll upper fan and verify offset actually changes.
        await tester.pumpAndSettle();
        final lowerBefore = tester
            .widgetList<PlayingCardWidget>(
              find.descendant(
                of: scrollables.last,
                matching: find.byType(PlayingCardWidget),
              ),
            )
            .toList();

        final upperOffsetBefore = upperCtrl.offset;
        await tester.drag(scrollables.first, const Offset(-120, 0));
        await tester.pump();
        expect(upperCtrl.offset, isNot(upperOffsetBefore));

        final lowerAfter = tester
            .widgetList<PlayingCardWidget>(
              find.descendant(
                of: scrollables.last,
                matching: find.byType(PlayingCardWidget),
              ),
            )
            .toList();
        expect(lowerAfter.length, lowerBefore.length);
        for (var i = 0; i < lowerBefore.length; i++) {
          expect(
            identical(lowerBefore[i], lowerAfter[i]),
            isTrue,
            reason: 'lower card $i ($count/$grouped)',
          );
        }
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'non-scrollable 13-card grouped hand fits within viewport without scroll extent',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final hand = _makeHand(13);
      final selectedIds = {hand[0].cardId, hand[1].cardId};

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CurvedHandSurface(
              hand: hand,
              selectedCardIds: selectedIds,
              grouped: true,
              onSelectionChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scrollables = find.byType(SingleChildScrollView);
      final upperCtrl = tester
          .widget<SingleChildScrollView>(scrollables.first)
          .controller!;
      expect(upperCtrl.position.maxScrollExtent, 0.0);
    },
  );

  testWidgets(
    'engine-driven challenge starts CollectionMotion, supports mid-flight scrolling, and highlights landed cards',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final s0 = BluffEngine.fromHands(
        playerIds: const ['A', 'B'],
        direction: TurnDirection.clockwise,
        hands: {
          'A': [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a_ace'),
            PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a_king'),
          ],
          'B': _makeHand(26, prefix: 'b'),
        },
      );
      final s1 = BluffEngine.apply(
        s0,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['a_ace'],
          declaredRank: Rank.ace,
        ),
      ).state;
      // B challenges A's truthful play -> B collects a_ace.
      final s2 = BluffEngine.apply(
        s1,
        const ChallengeAction(playerId: 'B'),
      ).state;

      Widget buildFor(BluffState st) {
        final pv = st.viewFor('B');
        return MaterialApp(
          home: Scaffold(
            body: CurvedHandSurface(
              hand: pv.hand,
              playerView: pv,
              grouped: false,
              selectedCardIds: const {},
              onSelectionChanged: (_) {},
            ),
          ),
        );
      }

      await tester.pumpWidget(buildFor(s1));
      await tester.pumpAndSettle();

      await tester.pumpWidget(buildFor(s2));
      // Advance past revealMs (1800 ms) into active flight.
      await tester.pump(const Duration(milliseconds: 1850));
      expect(find.byKey(const ValueKey('incoming_a_ace')), findsOneWidget);

      // Scroll lower fan mid-flight and confirm offset changes.
      final lowerScroll = find.byType(SingleChildScrollView).last;
      final lowerCtrl = tester
          .widget<SingleChildScrollView>(lowerScroll)
          .controller!;
      final offsetBefore = lowerCtrl.offset;
      await tester.drag(lowerScroll, const Offset(-80, 0));
      await tester.pump();
      expect(lowerCtrl.offset, isNot(offsetBefore));

      // Complete flight -> incoming card lands and received badge is shown.
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('incoming_a_ace')), findsNothing);
      lowerCtrl.jumpTo(0.0);
      await tester.pumpAndSettle();
      expect(find.text('+1'), findsOneWidget);
    },
  );

  testWidgets('edge auto-scrolling preserves final manual card order', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: CurvedHandSurface(
              hand: [
                for (final r in Rank.values)
                  PlayingCard(suit: Suit.spades, rank: r, cardId: r.name),
              ],
              selectedCardIds: const {},
              onSelectionChanged: (_) => fail('unexpected tap'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final ace = find.byKey(const ValueKey('lower_ace'));
    final start = tester.getCenter(ace);
    final finger = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    await finger.moveTo(Offset(350, start.dy));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await finger.up();
    await tester.pumpAndSettle();

    expect(
      tester.getCenter(find.byKey(const ValueKey('lower_ace'))).dx,
      greaterThan(
        tester.getCenter(find.byKey(const ValueKey('lower_king'))).dx,
      ),
    );
  });
}
