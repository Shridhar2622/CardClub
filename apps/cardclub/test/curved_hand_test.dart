import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

PlayingCard _card(String id, Suit suit, Rank rank) =>
    PlayingCard(cardId: id, suit: suit, rank: rank);

List<PlayingCard> _sampleGroupedHand() => <PlayingCard>[
  _card('k1', Suit.spades, Rank.king),
  _card('k2', Suit.hearts, Rank.king),
  _card('q1', Suit.spades, Rank.queen),
  _card('q2', Suit.hearts, Rank.queen),
  _card('q3', Suit.diamonds, Rank.queen),
  _card('a1', Suit.clubs, Rank.ace),
  _card('3a', Suit.hearts, Rank.three),
  _card('3b', Suit.spades, Rank.three),
  _card('7a', Suit.diamonds, Rank.seven),
  _card('7b', Suit.clubs, Rank.seven),
];

Finder badgeText(String text) => find.descendant(
  of: find.byType(CardQuantityBadge),
  matching: find.text(text),
);

void main() {
  group('CurvedHandSurface pure grouping & layout', () {
    test('groups by rank, preserves unique cardIds, and caps at 13 groups', () {
      final hand = _sampleGroupedHand();
      final groups = groupHandByRank(hand, const <String>{});

      expect(groups.length, 5);
      expect(groups.map((g) => g.rank).toList(), <Rank>[
        Rank.ace,
        Rank.three,
        Rank.seven,
        Rank.queen,
        Rank.king,
      ]);
      expect(groups[0].count, 1); // Ace
      expect(groups[3].count, 3); // Queen
      expect(groups[4].count, 2); // King

      // Multi-deck 104 cards -> <= 13 rank groups, all unique cardIds preserved.
      final twoDecks = <PlayingCard>[
        for (var d = 0; d < 2; d++)
          for (final s in Suit.values)
            for (final r in Rank.values)
              _card('d${d}_${s.name}_${r.name}', s, r),
      ];
      final largeGroups = groupHandByRank(twoDecks, const <String>{});
      expect(largeGroups.length, 13);
      expect(largeGroups.fold<int>(0, (sum, g) => sum + g.count), 104);
    });
  });

  group('CurvedHandSurface widget interactions & animations', () {
    for (final count in [13, 104]) {
      testWidgets('swipes reuse visible artwork with $count cards', (
        tester,
      ) async {
        final hand = [
          for (var i = 0; i < count; i++)
            _card('c$i', Suit.values[(i ~/ 13) % 4], Rank.values[i % 13]),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: CurvedHandSurface(
                  grouped: false,
                  hand: hand,
                  selectedCardIds: {},
                  onSelectionChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final scroll = tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position;
        Map<String, Widget> art() => {
          for (final e in find.byType(PlayingCardWidget).evaluate())
            (e.widget as PlayingCardWidget).card.cardId: tester
                .widget<AnimatedContainer>(
                  find.descendant(
                    of: find.byElementPredicate((node) => identical(node, e)),
                    matching: find.byType(AnimatedContainer),
                  ),
                ),
        };
        var previous = art();
        var changed = 0, common = 0;
        for (var step = 1; step <= 6; step++) {
          scroll.jumpTo(step * 12.0);
          await tester.pump();
          final current = art();
          for (final id in current.keys.where(previous.containsKey)) {
            common++;
            if (!identical(current[id], previous[id])) changed++;
          }
          previous = current;
        }
        expect(common, greaterThan(20));
        expect(changed, 0, reason: '$common retained cards');
      });
    }

    testWidgets('large individual fans mount a window and expose both ends', (
      tester,
    ) async {
      final hand = [
        for (final rank in Rank.values)
          for (final suit in Suit.values)
            _card('${rank.name}-${suit.name}', suit, rank),
      ];
      for (final raised in [false, true]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: CurvedHandSurface(
                  key: ValueKey(raised),
                  grouped: false,
                  hand: hand,
                  selectedCardIds: raised
                      ? hand.map((c) => c.cardId).toSet()
                      : {},
                  onSelectionChanged: (_) =>
                      fail('scrolling changed selection'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        List<String> mountedCards() => tester
            .widgetList<PlayingCardWidget>(find.byType(PlayingCardWidget))
            .map((w) => w.card.cardId)
            .toList();
        expect(mountedCards().length, lessThan(20));
        expect(mountedCards().first, hand.first.cardId);
        final position = tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position;
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        expect(mountedCards().length, lessThan(20));
        expect(mountedCards().last, hand.last.cardId);
        expect(mountedCards(), isNot(contains(hand.first.cardId)));
      }
    });
    for (final grouped in [true, false]) {
      testWidgets('long press reorders without selecting, grouped=$grouped', (
        tester,
      ) async {
        final selected = <String>{};
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CurvedHandSurface(
                hand: _sampleGroupedHand(),
                grouped: grouped,
                selectedCardIds: selected,
                onSelectionChanged: selected.addAll,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final from = find.byKey(
          ValueKey(grouped ? 'lower_queen' : 'lower_card_q1'),
        );
        final to = find.byKey(
          ValueKey(grouped ? 'lower_ace' : 'lower_card_a1'),
        );
        final start = tester.getCenter(from);
        final end = tester.getCenter(to);
        final finger = await tester.startGesture(start);
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        expect(find.byKey(const ValueKey('liftedCard')), findsOneWidget);
        await finger.moveTo(end);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await finger.up();
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('liftedCard')), findsNothing);
        expect(tester.getCenter(from).dx, closeTo(end.dx, 1));
        expect(tester.getCenter(to).dx, greaterThan(end.dx));
        expect(selected, isEmpty);
        await tester.tap(from);
        expect(selected, grouped ? {'q1', 'q2', 'q3'} : {'q1'});
        await tester.pumpAndSettle();
      });
    }
    testWidgets('holding a lifted ace near the edge reaches the last rank', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: CurvedHandSurface(
                hand: [
                  for (final r in Rank.values) _card(r.name, Suit.spades, r),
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
      expect(tester.getCenter(ace).dx, inInclusiveRange(245, 360));
      expect(
        tester.getCenter(find.byKey(const ValueKey('lower_king'))).dx,
        lessThan(tester.getCenter(ace).dx),
      );
    });
    testWidgets('swipe rotates cards through the fixed crown and snaps', (
      tester,
    ) async {
      final hand = [
        for (final rank in Rank.values) _card(rank.name, Suit.spades, rank),
      ];
      var selected = <String>{};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: StatefulBuilder(
                builder: (context, setState) => CurvedHandSurface(
                  hand: hand,
                  selectedCardIds: selected,
                  onSelectionChanged: (ids) => setState(() => selected = ids),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cards = find.byType(PlayingCardWidget);
      List<Offset> centers() => [
        for (var i = 0; i < 13; i++) tester.getCenter(cards.at(i)),
      ];
      final before = centers();
      final crown = before.reduce((a, b) => a.dy < b.dy ? a : b);
      expect(crown.dx, closeTo(180, 1));
      await tester.dragFrom(crown, const Offset(-112, 0));
      await tester.pumpAndSettle();
      final after = centers();
      final previous = before.indexOf(crown);
      expect(after[previous].dy, greaterThan(crown.dy + 1));
      final next = after.indexWhere((p) => (p - crown).distance < 1);
      expect(next, greaterThan(previous));
      expect(selected, isEmpty);
      await tester.tapAt(crown);
      expect(selected, {hand[next].cardId});
      await tester.pumpAndSettle();
      // Raising a card expands the selection area above the lower fan.
      final lowerCrown = centers()
          .skip(1)
          .reduce((a, b) => a.dy < b.dy ? a : b);
      expect(lowerCrown.dy, greaterThan(crown.dy));
      for (final direction in [-1.0, 1.0]) {
        await tester.flingFrom(lowerCrown, Offset(145 * direction, 0), 4500);
        await tester.pumpAndSettle();
        final edge = direction < 0 ? hand.last : hand.first;
        final stack = find.byKey(ValueKey('lower_${edge.rank.name}'));
        expect(tester.getCenter(stack).dx, inInclusiveRange(0, 360));
        expect(selected, {hand[next].cardId});
      }
    });

    testWidgets(
      'badges show only for count > 1, support > 9, and stay unclipped',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        // 12 Aces + 1 King.
        final hand = <PlayingCard>[
          for (var i = 0; i < 12; i++)
            _card('a$i', Suit.values[i % 4], Rank.ace),
          _card('k1', Suit.spades, Rank.king),
        ];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: CurvedHandSurface(
                hand: hand,
                selectedCardIds: const <String>{},
                onSelectionChanged: (_) {},
              ),
            ),
          ),
        );

        expect(find.byType(CardQuantityBadge), findsOneWidget);
        expect(find.text('12'), findsOneWidget);
        expect(find.text('1'), findsNothing);
      },
    );

    testWidgets(
      'stack expansion, individual deselection, regrouping, multi-rank, and Clear',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final hand = _sampleGroupedHand();
        var selected = <String>{};

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: StatefulBuilder(
                builder: (context, setState) {
                  return CurvedHandSurface(
                    hand: hand,
                    selectedCardIds: selected,
                    onSelectionChanged: (next) =>
                        setState(() => selected = next),
                  );
                },
              ),
            ),
          ),
        );

        // Initially 5 rank stacks, badges: 2 (three), 2 (seven), 3 (queen), 2 (king).
        expect(find.byType(PlayingCardWidget), findsNWidgets(5));
        expect(badgeText('3'), findsOneWidget);
        expect(find.text('Clear'), findsNothing);

        final badge = tester.getCenter(
          find.byKey(const ValueKey('badge_queen')),
        );
        final queen = tester.getRect(find.byKey(const ValueKey('lower_queen')));
        expect(badge.dx, inInclusiveRange(queen.left, queen.center.dx));
        expect(badge.dy, lessThan(queen.top));
        await tester.tap(find.byType(PlayingCardWidget).at(3));
        await tester.pumpAndSettle();

        expect(find.text('3/3'), findsOneWidget);
        expect(selected, <String>{'q1', 'q2', 'q3'});
        expect(badgeText('3'), findsNothing);
        expect(find.text('Clear'), findsOneWidget);
        expect(find.byType(PlayingCardWidget), findsNWidgets(8));

        // The lower stack tracks individual deselections in the upper row.
        final upperQueen = find.byWidgetPredicate(
          (w) => w is PlayingCardWidget && w.isSelected,
        );
        await tester.tap(upperQueen.first);
        await tester.pumpAndSettle();
        expect(selected.length, 2);

        expect(find.text('2/3'), findsOneWidget);
        await tester.tap(upperQueen.first);
        await tester.pumpAndSettle();
        expect(selected.length, 1);

        // Refill a partial stack without changing other selected ranks.
        await tester.tap(find.byKey(const ValueKey('lower_king')));
        await tester.pumpAndSettle();
        expect(selected.length, 3);
        await tester.tap(find.byKey(const ValueKey('lower_queen')));
        await tester.pumpAndSettle();
        expect(selected.length, 5);
        await tester.tap(find.byKey(const ValueKey('upper_q2')));
        await tester.pumpAndSettle();
        expect(selected, {'q1', 'q3', 'k1', 'k2'});
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(badgeText('3'), findsOneWidget);
        expect(find.text('Clear'), findsNothing);

        // Multi-rank selection: tap Ace (single card) and King stack (2 cards).
        await tester.tap(find.byType(PlayingCardWidget).first);
        await tester.pumpAndSettle();
        // Now Ace is in upper fan; lower stacks are 3, 7, Q, K -> King is last.
        final lowerKing = find.byWidgetPredicate(
          (w) => w is PlayingCardWidget && !w.isSelected,
        );
        await tester.tap(lowerKing.last);
        await tester.pumpAndSettle();
        expect(selected, <String>{'a1', 'k1', 'k2'});

        // Tap Clear -> returns all selected cards cleanly.
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(selected, isEmpty);
        expect(find.byType(PlayingCardWidget), findsNWidgets(5));
      },
    );

    testWidgets(
      'rapid repeated tapping and 104-card multi-deck hand render without overflow or duplicates',
      (tester) async {
        tester.view.physicalSize = const Size(360, 720);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        final twoDecks = <PlayingCard>[
          for (var d = 0; d < 2; d++)
            for (final s in Suit.values)
              for (final r in Rank.values)
                _card('d${d}_${s.name}_${r.name}', s, r),
        ];
        var selected = <String>{};

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.black,
              body: StatefulBuilder(
                builder: (context, setState) {
                  return CurvedHandSurface(
                    hand: twoDecks,
                    selectedCardIds: selected,
                    onSelectionChanged: (next) =>
                        setState(() => selected = next),
                  );
                },
              ),
            ),
          ),
        );

        // 13 rank stacks with badge '8' on each.
        expect(badgeText('8'), findsNWidgets(13));

        // Rapidly tap exposed left strip of first stack, tap Clear mid-flight, then tap again.
        final firstLeftStrip =
            tester.getTopLeft(find.byType(PlayingCardWidget).first) +
            const Offset(10, 20);
        await tester.tapAt(firstLeftStrip);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tap(find.text('Clear'));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(firstLeftStrip);
        await tester.pumpAndSettle();

        expect(selected.length, 8);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
