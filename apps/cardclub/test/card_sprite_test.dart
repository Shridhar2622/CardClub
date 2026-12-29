import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

class _FailingAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) {
    throw FlutterError('Simulated missing asset: $key');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    CardSpriteAtlas.instance.clearCache();
  });

  test(
    'all 52 (Suit, Rank) mappings are valid, non-overlapping, and in-bounds',
    () {
      for (final suit in Suit.values) {
        final path = CardSpriteAtlas.assetPathForSuit(suit);
        expect(path, startsWith('assets/cards/'));
        expect(path, endsWith('.png'));
      }

      double? prevRight;
      for (final rank in Rank.values) {
        final rect = CardSpriteAtlas.sourceRectForRank(rank);
        expect(rect.top, equals(7.0));
        expect(rect.bottom, equals(298.0));
        expect(rect.width, greaterThan(150.0));
        expect(rect.width, lessThan(170.0));
        expect(rect.left, greaterThanOrEqualTo(23.5));
        expect(rect.right, lessThanOrEqualTo(2151.5));

        final ratio = rect.width / rect.height;
        expect(ratio, closeTo(CardSpriteAtlas.cardAspectRatio, 0.03));

        if (prevRight != null) {
          expect(rect.left, greaterThan(prevRight));
        }
        prevRight = rect.right;
      }

      // Verify Ace & King outer boundaries explicitly
      expect(CardSpriteAtlas.sourceRectForRank(Rank.ace).left, equals(23.5));
      expect(
        CardSpriteAtlas.sourceRectForRank(Rank.king).right,
        equals(2151.5),
      );
    },
  );

  testWidgets('CardSpriteAtlas loads, caches, and decodes 2172x304 sheets', (
    WidgetTester tester,
  ) async {
    await tester.runAsync(() async {
      await CardSpriteAtlas.instance.preloadAll();

      for (final suit in Suit.values) {
        final first = CardSpriteAtlas.instance.getCached(suit);
        final second = await CardSpriteAtlas.instance.loadSheet(suit);
        expect(first, isNotNull);
        expect(identical(first, second), isTrue);
        expect(first!.width, equals(2172));
        expect(first.height, equals(304));
      }
    });
  });

  test('CardSpriteAtlas handles missing asset gracefully', () async {
    final img = await CardSpriteAtlas.instance.loadSheet(
      Suit.spades,
      bundle: _FailingAssetBundle(),
    );
    expect(img, isNull);
  });

  testWidgets(
    'PlayingCardWidget renders sprite painter, selection overlay, and scrolls on small screen',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.runAsync(() async {
        await CardSpriteAtlas.instance.preloadAll();
      });

      final hand = Rank.values.reversed
          .map(
            (r) => PlayingCard(
              cardId: 'd0_hearts_${r.name}',
              suit: Suit.hearts,
              rank: r,
            ),
          )
          .toList(growable: false);

      final publicView = BluffPublicView(
        playerIds: const <String>['A', 'B', 'C'],
        direction: TurnDirection.clockwise,
        players: <BluffPlayerSummary>[
          BluffPlayerSummary(playerId: 'A', cardCount: hand.length),
          const BluffPlayerSummary(playerId: 'B', cardCount: 13),
          const BluffPlayerSummary(playerId: 'C', cardCount: 13),
        ],
        currentTurnPlayerId: 'A',
        isOpeningPlay: true,
        pileCount: 0,
        declaredRank: null,
        requiredCardCount: null,
        lastPlayedByPlayerId: null,
        lastPlayCount: 0,
        firstPasserId: null,
        consecutivePasses: 0,
        pendingWinnerPlayerId: null,
        winnerPlayerId: null,
        lastChallengeSummary: null,
      );

      final playerView = BluffPlayerView(
        playerId: 'A',
        publicView: publicView,
        hand: hand,
        lastChallengeReveal: null,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: HandView(
              playerView: playerView,
              onPlay: (_, _) {},
              onPass: () {},
              onChallenge: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(CustomPaint), findsWidgets);
      // At 360 logical pixels all 13 ranks fit in two rows, regardless of deal order.
      final picker = find.byKey(const ValueKey('declarationRanks'));
      final labels = find.descendant(of: picker, matching: find.byType(Text));
      expect(
        tester.widgetList<Text>(labels).map((label) => label.data),
        'A 2 3 4 5 6 7 8 9 10 J Q K'.split(' '),
      );
      expect(tester.getSize(picker).height, lessThanOrEqualTo(96));

      // New deals start at the middle rank. Scroll back to the ace.
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(400, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pump();
      expect(find.textContaining('Playing as 1 '), findsOneWidget);

      // Horizontal scroll in curved hand works cleanly without overflow
      await tester.drag(
        find.byType(SingleChildScrollView).last,
        const Offset(-400, 0),
      );
      await tester.pump();
    },
  );
}
