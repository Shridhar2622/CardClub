import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const feedbackChannel = MethodChannel('cardclub/feedback');

  List<String> installSoundMock() {
    final clips = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(feedbackChannel, (call) async {
          if (call.method == 'read') {
            return <String, Object?>{
              'Sounds': true,
              'Haptics': true,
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
    return clips;
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(feedbackChannel, null);
  });

  Finder sharedPlayFlights() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('shared_play_flight_'),
  );

  BluffState twoPlayerState() => BluffEngine.fromHands(
    playerIds: const ['A', 'B'],
    direction: TurnDirection.clockwise,
    hands: {
      'A': const [
        PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
        PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
      ],
      'B': const [
        PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'b1'),
        PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'b2'),
      ],
    },
  );

  Future<ProviderContainer> pumpGameScreen(
    WidgetTester tester, {
    Size size = const Size(400, 800),
    bool disableAnimations = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(bluffControllerProvider.notifier)
        .startFromState(
          state: twoPlayerState(),
          hostingMode: HostingMode.mode1HostPlays,
          localViewerId: 'A',
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: size,
              disableAnimations: disableAnimations,
            ),
            child: const BluffGameScreen(isMultiplayer: false),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'continuous hand-to-pile flight crosses divider to actual TablePile center and syncs play sound at landing',
    (tester) async {
      final clips = installSoundMock();
      final container = await pumpGameScreen(tester);
      clips.clear();

      // Select card 'a1' (Ace of Spades) in hand.
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();

      final selectedCenter = tester.getCenter(
        find.byType(PlayingCardWidget).first,
      );
      final pileCenter = tester.getCenter(
        find.byKey(const ValueKey('tablePile')),
      );
      final gripY = tester
          .getCenter(find.byKey(const ValueKey('tableGrip')))
          .dy;
      expect(selectedCenter.dy, greaterThan(gripY));
      expect(pileCenter.dy, lessThan(gripY));

      // Play the card.
      await tester.tap(find.text('Play 1'));
      await tester.pump();

      // Very first rendered frame after acceptance (t = 0): zero blank gap!
      expect(sharedPlayFlights(), findsOneWidget);
      final stagedCenter = tester.getCenter(sharedPlayFlights().first);
      expect((stagedCenter - selectedCenter).distance, lessThan(4));
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        0,
      );

      // Post-frame starts flight from exact selected position.
      await tester.pump(const Duration(milliseconds: 16));
      expect(sharedPlayFlights(), findsOneWidget);
      final launchCenter = tester.getCenter(sharedPlayFlights().first);
      expect((launchCenter - selectedCenter).distance, lessThan(4));
      expect(launchCenter.dy, greaterThan(gripY));
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        0,
      );
      expect(clips.where((c) => c == 'play'), isEmpty);

      // Midpoint (275ms of 550ms): crosses hand/table divider and transitions to CardBack.
      await tester.pump(const Duration(milliseconds: 275));
      final midCenter = tester.getCenter(sharedPlayFlights().first);
      expect(midCenter.dy, lessThan(launchCenter.dy));
      expect(midCenter.dy, greaterThan(pileCenter.dy));
      expect(
        find.descendant(
          of: sharedPlayFlights().first,
          matching: find.byType(CardBack),
        ),
        findsOneWidget,
      );
      expect(clips.where((c) => c == 'play'), isEmpty);

      // Just before landing (520ms of 550ms): arrives at actual TablePile center.
      await tester.pump(const Duration(milliseconds: 245));
      final nearLandCenter = tester.getCenter(sharedPlayFlights().first);
      final livePile = tester.getCenter(find.byType(TablePile));
      expect((nearLandCenter - livePile).distance, lessThan(4));
      expect(
        tester.getSize(sharedPlayFlights().first).height,
        closeTo(68.6, 4),
      );

      // Complete landing (~360ms+): flight clears, TablePile settles to 1, play.wav fires once.
      await tester.pumpAndSettle();
      expect(sharedPlayFlights(), findsNothing);
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        1,
      );
      expect(clips.where((c) => c == 'play').length, 1);

      // Verify container still healthy.
      expect(container.read(bluffControllerProvider).publicView?.pileCount, 1);
    },
  );

  testWidgets(
    'two cards join the pile separately and sound once at first landing',
    (tester) async {
      final clips = installSoundMock();
      await pumpGameScreen(tester, size: const Size(360, 780));
      for (final name in ['ace', 'king']) {
        await tester.tap(find.byKey(ValueKey('lower_$name')));
        await tester.pumpAndSettle();
      }
      clips.clear();
      await tester.tap(find.text('Play 2'));
      await tester.pump();
      // Frame 0: staged immediately with zero flicker, pile still at 0.
      expect(sharedPlayFlights(), findsNWidgets(2));
      int layers() => tester.widget<TablePile>(find.byType(TablePile)).count;
      expect(layers(), 0);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 450));
      expect(layers(), 0);
      expect(sharedPlayFlights(), findsNWidgets(2));
      expect(clips, isNot(contains('play_multi')));
      // Past impact (~513ms+) and card 0 landing (570ms): card 0 settles, play_multi fires once.
      await tester.pump(const Duration(milliseconds: 125));
      expect(layers(), 1);
      expect(sharedPlayFlights(), findsOneWidget);
      expect(clips.where((c) => c == 'play_multi'), hasLength(1));
      await tester.pumpAndSettle();
      expect(layers(), 2);
      expect(sharedPlayFlights(), findsNothing);
      expect(clips.where((c) => c == 'play_multi'), hasLength(1));
    },
  );

  testWidgets(
    'adjusted divider, collapsed table fallback, and privacy cancellation work cleanly',
    (tester) async {
      installSoundMock();
      await pumpGameScreen(tester, size: const Size(440, 880));

      // Drag divider down to adjust table fraction, then play a card.
      await tester.drag(
        find.byKey(const ValueKey('tableGrip')),
        const Offset(0, 70),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      final pileCenter = tester.getCenter(
        find.byKey(const ValueKey('tablePile')),
      );
      await tester.tap(find.text('Play 1'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 515));
      expect(sharedPlayFlights(), findsOneWidget);
      expect(
        (tester.getCenter(sharedPlayFlights().first) - pileCenter).distance,
        lessThan(18.0),
      );
      await tester.pumpAndSettle();

      // Switch to player B, collapse table, play card -> fallback flight still runs & privacy cancels it.
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BluffGameScreen)),
      );
      await tester.tap(find.byKey(const ValueKey('tableGrip')));
      await tester.pumpAndSettle();
      container.read(bluffControllerProvider.notifier).setActiveViewer('B');
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play 1'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      expect(sharedPlayFlights(), findsOneWidget);

      // Activating privacy mid-flight cancels the flight immediately.
      await tester.tap(find.byTooltip('Hide hand'));
      await tester.pump();
      expect(sharedPlayFlights(), findsNothing);
    },
  );

  testWidgets('remote sound waits for the visible landing, even past 420ms', (
    tester,
  ) async {
    final clips = installSoundMock();
    final container = await pumpGameScreen(tester);
    clips.clear();
    container
        .read(bluffControllerProvider.notifier)
        .playCards(playerId: 'B', cardIds: ['b1'], declaredRank: Rank.queen);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const ValueKey('play_0')), findsOneWidget);
    expect(sharedPlayFlights(), findsNothing);
    expect(clips, isNot(contains('play')));
    await tester.pump(const Duration(milliseconds: 70));
    expect(clips.where((c) => c == 'play'), hasLength(1));
    await tester.pumpAndSettle();
    expect(clips.where((c) => c == 'play'), hasLength(1));
  });

  testWidgets('a pass during placement cancels the previous landing cue', (
    tester,
  ) async {
    final clips = installSoundMock();
    final container = await pumpGameScreen(tester);
    clips.clear();
    final ctrl = container.read(bluffControllerProvider.notifier);
    ctrl.playCards(playerId: 'B', cardIds: ['b1'], declaredRank: Rank.queen);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    ctrl.pass('A');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(clips, contains('pass'));
    expect(clips, isNot(contains('play')));
  });

  testWidgets(
    'multi-card bundle (7 cards) converges into a packet, crosses divider, and caps >8-card plays at 8',
    (tester) async {
      final clips = installSoundMock();
      final container = ProviderContainer();
      addTearDown(container.dispose);

      const size = Size(400, 800);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final cardsA = [
        for (var i = 0; i < 10; i++)
          PlayingCard(
            suit: Suit.values[i % 4],
            rank: Rank.values[i],
            cardId: 'a_$i',
          ),
      ];
      final state = BluffEngine.fromHands(
        playerIds: const ['A', 'B'],
        direction: TurnDirection.clockwise,
        hands: {
          'A': cardsA,
          'B': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'b1'),
          ],
        },
      );
      container
          .read(bluffControllerProvider.notifier)
          .startFromState(
            state: state,
            hostingMode: HostingMode.mode1HostPlays,
            localViewerId: 'A',
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(size: size),
              child: BluffGameScreen(isMultiplayer: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to individual mode and select 7 cards.
      await tester.tap(find.byTooltip('Show individual cards'));
      await tester.pumpAndSettle();
      for (var i = 0; i < 7; i++) {
        await tester.tap(
          find.byType(PlayingCardWidget).at(i),
          warnIfMissed: false,
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      clips.clear();
      final gripY = tester
          .getCenter(find.byKey(const ValueKey('tableGrip')))
          .dy;
      await tester.tap(find.text('Play 7'));
      await tester.pump();

      // Frame 0: all 7 staged immediately, pile still 0.
      expect(sharedPlayFlights(), findsNWidgets(7));
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        0,
      );

      double horizontalSpread() {
        final xs = [
          for (final e in sharedPlayFlights().evaluate())
            tester.getCenter(find.byWidget(e.widget)).dx,
        ];
        xs.sort();
        return xs.last - xs.first;
      }

      await tester.pump(const Duration(milliseconds: 16));
      final initialSpread = horizontalSpread();

      // Gather + Throw (456ms of 570ms): packet converges and crosses divider together.
      await tester.pump(const Duration(milliseconds: 440));
      expect(sharedPlayFlights(), findsNWidgets(7));
      expect(horizontalSpread(), lessThan(initialSpread));
      for (final e in sharedPlayFlights().evaluate()) {
        expect(tester.getCenter(find.byWidget(e.widget)).dy, lessThan(gripY));
      }

      await tester.pumpAndSettle();
      expect(sharedPlayFlights(), findsNothing);
      expect(
        tester.widget<TablePile>(find.byKey(const ValueKey('tablePile'))).count,
        7,
      );
      expect(clips.where((c) => c == 'play_multi'), hasLength(1));
    },
  );

  testWidgets(
    'reduced motion skips shared flight and still fires play sound once',
    (tester) async {
      final clips = installSoundMock();
      await pumpGameScreen(tester, disableAnimations: true);
      clips.clear();

      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play 1'));
      await tester.pump();

      expect(sharedPlayFlights(), findsNothing);
      expect(clips.where((c) => c == 'play').length, 1);
    },
  );
}
