import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const feedbackChannel = MethodChannel('cardclub/feedback');

  ({List<String> clips, List<String> haptics}) installMockChannels({
    bool sounds = true,
    bool hapticsEnabled = true,
  }) {
    final clips = <String>[];
    final haptics = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(feedbackChannel, (call) async {
          if (call.method == 'read') {
            return <String, Object?>{
              'Sounds': sounds,
              'Haptics': hapticsEnabled,
              'Bot reactions': false,
            };
          }
          if (call.method == 'play') {
            final args = call.arguments;
            if (args is Map && args['clip'] is String) {
              clips.add(args['clip'] as String);
            }
          }
          return null;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add('${call.arguments}');
          }
          return null;
        });
    return (clips: clips, haptics: haptics);
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(feedbackChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Widget buildHandHarness({
    required ProviderContainer container,
    required BluffState state,
    required String localId,
    bool disableAnimations = false,
    String sessionId = 'sess_feel3',
    int matchNumber = 1,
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
            body: GameFeedback(
              view: view.publicView,
              foreground: true,
              bots: false,
              fast: false,
              localPlayerId: localId,
              sessionId: sessionId,
              matchNumber: matchNumber,
              child: SizedBox(
                height: 360,
                child: CurvedHandSurface(
                  hand: view.hand,
                  playerView: view,
                  selectedCardIds: const <String>{},
                  grouped: true,
                  onSelectionChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double penaltyTranslateX(WidgetTester tester) {
    final transforms = tester.widgetList<Transform>(
      find.descendant(
        of: find.byType(CurvedHandSurface),
        matching: find.byType(Transform),
      ),
    );
    for (final t in transforms) {
      final tx = t.transform.getTranslation().x;
      if (tx.abs() > 0.01) return tx;
    }
    return 0.0;
  }

  testWidgets(
    'truthful challenge penalizes challenger: shakes only penalized hand at first landing and fires double medium haptic',
    (tester) async {
      final mocks = installMockChannels();
      final container = ProviderContainer();
      addTearDown(container.dispose);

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

      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'a',
          cardIds: ['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();
      mocks.haptics.clear();

      // 'b' truthfully challenges 'a' -> 'b' loses and receives the pile.
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'b'),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();

      // Before first card lands (at revealMs + flightMs = 2260ms), hand is not shaking.
      await tester.pump(const Duration(milliseconds: 1900));
      expect(penaltyTranslateX(tester), 0.0);

      // Advance past first card landing (1900 + 380 = 2280ms) -> shake + double haptic.
      await tester.pump(const Duration(milliseconds: 380));
      await tester.pump(const Duration(milliseconds: 35));
      final dx = penaltyTranslateX(tester);
      expect(dx.abs(), inInclusiveRange(0.1, 6.5));
      expect(
        mocks.haptics
            .where((h) => h == 'HapticFeedbackType.mediumImpact')
            .length,
        2, // challenge mediumImpact + first pulse of doublePulse
      );

      // 90ms later -> second pulse of doublePulse fires.
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        mocks.haptics
            .where((h) => h == 'HapticFeedbackType.mediumImpact')
            .length,
        3,
      );

      // After shake completes (280ms), translation settles cleanly back to 0.
      await tester.pumpAndSettle();
      expect(penaltyTranslateX(tester), 0.0);
    },
  );

  testWidgets(
    'caught bluff penalizes challenged player and does not shake challenger hand',
    (tester) async {
      installMockChannels();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      var state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': const [
            PlayingCard(suit: Suit.spades, rank: Rank.queen, cardId: 'a1'),
            PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
          ],
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.two, cardId: 'b1'),
            PlayingCard(suit: Suit.diamonds, rank: Rank.three, cardId: 'b2'),
          ],
        },
      );

      // View as challenger 'b' (who wins the challenge).
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'a',
          cardIds: ['a1'],
          declaredRank: Rank.ace, // Bluff!
        ),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'b'),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump(
        const Duration(
          milliseconds:
              CollectionMotion.revealMs + CollectionMotion.flightMs + 40,
        ),
      );
      expect(penaltyTranslateX(tester), 0.0);
    },
  );

  testWidgets(
    'reduced motion skips shake while disabled haptics suppresses vibration',
    (tester) async {
      final mocks = installMockChannels(hapticsEnabled: false);
      final container = ProviderContainer();
      addTearDown(container.dispose);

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

      await tester.pumpWidget(
        buildHandHarness(
          container: container,
          state: state,
          localId: 'b',
          disableAnimations: true,
        ),
      );
      await tester.pump();
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'a',
          cardIds: ['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(
          container: container,
          state: state,
          localId: 'b',
          disableAnimations: true,
        ),
      );
      await tester.pump();
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'b'),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(
          container: container,
          state: state,
          localId: 'b',
          disableAnimations: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(penaltyTranslateX(tester), 0.0);
      expect(mocks.haptics, isEmpty);
    },
  );

  testWidgets(
    'large pile throttles synchronized collection ticks and cancels on disposal',
    (tester) async {
      final mocks = installMockChannels();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Build a 16-card pile before challenge.
      final aCards = [
        for (var i = 0; i < 18; i++)
          PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a$i'),
      ];
      final bCards = [
        for (var i = 0; i < 4; i++)
          PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'b$i'),
      ];
      var state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {'a': aCards, 'b': bCards},
      );
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();

      state = BluffEngine.apply(
        state,
        PlayCardsAction(
          playerId: 'a',
          cardIds: [for (var i = 0; i < 16; i++) 'a$i'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump();
      mocks.clips.clear();

      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'b'),
      ).state;
      await tester.pumpWidget(
        buildHandHarness(container: container, state: state, localId: 'b'),
      );
      await tester.pump(const Duration(seconds: 5));

      final collectCount = mocks.clips.where((c) => c == 'collect').length;
      final slideCount = mocks.clips.where((c) => c == 'card_slide').length;
      expect(collectCount, 1);
      expect(slideCount, inInclusiveRange(1, 7));

      // Unmount during another challenge cancels pending ticks cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
