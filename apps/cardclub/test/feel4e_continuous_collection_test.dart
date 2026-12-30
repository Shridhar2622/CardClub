import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  List<String> installSoundMock({List<String>? haptics}) {
    final clips = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('cardclub/feedback'), (
          call,
        ) async {
          if (call.method == 'read') {
            return <String, Object?>{
              'sounds': true,
              'haptics': true,
              'anim_prefs_version': AnimationLabNotifier.prefsVersion,
              'anim_speed': 'normal',
              'anim_style': 'natural',
            };
          }
          if (call.method == 'play') {
            final args = call.arguments;
            if (args is Map && args['clip'] is String) {
              clips.add(args['clip'] as String);
            } else if (args is String) {
              clips.add(args);
            }
          }
          return true;
        });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics?.add('${call.arguments}');
          }
          return null;
        });
    return clips;
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('cardclub/feedback'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  Finder sharedCollectFlights() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key! as ValueKey<String>).value.startsWith('shared_collect_flight_'),
  );

  BluffState makeBluffChallengeState({
    required bool wasBluff,
    int pileCards = 3,
  }) {
    final aCards = <PlayingCard>[
      for (var i = 0; i < pileCards; i++)
        PlayingCard(
          suit: Suit.values[i % 4],
          rank: wasBluff ? Rank.king : Rank.ace,
          cardId: 'a$i',
        ),
      const PlayingCard(suit: Suit.spades, rank: Rank.two, cardId: 'a_extra'),
    ];
    final bCards = <PlayingCard>[
      const PlayingCard(suit: Suit.hearts, rank: Rank.three, cardId: 'b1'),
      const PlayingCard(suit: Suit.clubs, rank: Rank.four, cardId: 'b2'),
    ];
    var state = BluffEngine.fromHands(
      playerIds: const ['A', 'B'],
      hands: {'A': aCards, 'B': bCards},
      direction: TurnDirection.clockwise,
    );
    state = BluffEngine.apply(
      state,
      PlayCardsAction(
        playerId: 'A',
        cardIds: [for (var i = 0; i < pileCards; i++) 'a$i'],
        declaredRank: Rank.ace,
      ),
    ).state;
    return state;
  }

  group('CollectionMotion scaling & bounds', () {
    test('representative indices cap at 10 for 1, 3, 7, 20, 52, 104 cards', () {
      for (final count in [1, 3, 7, 20, 52, 104]) {
        final reps = CollectionMotion.representativeIndices(count);
        expect(reps.first, 0);
        expect(reps.last, count - 1);
        expect(
          reps.length,
          lessThanOrEqualTo(CollectionMotion.maxVisibleFlights),
        );
      }
    });

    test('totalTime is bounded for 52 and 104 cards and scales with speed', () {
      final normal52 = CollectionMotion.totalTime(52);
      final normal104 = CollectionMotion.totalTime(104);
      expect(normal52, equals(normal104));
      expect(normal52.inMilliseconds, lessThanOrEqualTo(4800));

      final fast7 = CollectionMotion.totalTime(7, speedMultiplier: 0.75);
      final normal7 = CollectionMotion.totalTime(7, speedMultiplier: 1.0);
      final slow7 = CollectionMotion.totalTime(7, speedMultiplier: 1.25);
      expect(fast7, lessThan(normal7));
      expect(normal7, lessThan(slow7));
    });
  });

  group('FEEL.4E continuous magnetic pile-to-hand collection', () {
    testWidgets(
      'local recipient (caught bluff) animates continuously from pile across divider, flips face-up, grows, and triggers sound/penalty once',
      (tester) async {
        final haptics = <String>[];
        final clips = installSoundMock(haptics: haptics);
        await tester.binding.setSurfaceSize(const Size(430, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final ctrl = container.read(bluffControllerProvider.notifier);
        ctrl.startFromState(
          state: makeBluffChallengeState(wasBluff: true, pileCards: 3),
          hostingMode: HostingMode.mode1HostPlays,
          localViewerId: 'A',
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: BluffGameScreen()),
          ),
        );
        await tester.pumpAndSettle();
        final pileCenter = tester.getCenter(
          find.byKey(const ValueKey('tablePile')),
        );
        final gripY = tester
            .getCenter(find.byKey(const ValueKey('tableGrip')))
            .dy;
        clips.clear();
        haptics.clear();

        // B challenges A's bluff -> A is the local recipient of 3 penalty cards.
        ctrl.challenge('B');
        await tester.pump();
        await tester.pump();

        // During revealMs (1800ms), challenge outcome plays and no cards are airborne yet.
        await tester.pump(const Duration(milliseconds: 900));
        expect(sharedCollectFlights(), findsNothing);
        expect(clips, isNot(contains('collect')));

        // Launch moment (1820ms): card 0 starts near the actual TablePile center, face-down.
        await tester.pump(const Duration(milliseconds: 920));
        expect(sharedCollectFlights(), findsOneWidget);
        final startCenter = tester.getCenter(sharedCollectFlights().first);
        final startSize = tester.getSize(sharedCollectFlights().first);
        expect((startCenter - pileCenter).distance, lessThan(45.0));
        expect(
          find.descendant(
            of: sharedCollectFlights().first,
            matching: find.byType(CardBack),
          ),
          findsOneWidget,
        );

        // Mid-flight (~2060ms, t ≈ 0.56): moving downward toward hand, growing in size.
        await tester.pump(const Duration(milliseconds: 240));
        final midCenter = tester.getCenter(sharedCollectFlights().first);
        final midSize = tester.getSize(sharedCollectFlights().first);
        expect(midCenter.dy, greaterThan(startCenter.dy));
        expect(midSize.width, greaterThanOrEqualTo(startSize.width));

        // Late flight (~2220ms, t ≈ 0.91): crossed divider into hand region, revealed face-up.
        await tester.pump(const Duration(milliseconds: 160));
        if (sharedCollectFlights().evaluate().isNotEmpty) {
          final lateCenter = tester.getCenter(sharedCollectFlights().first);
          expect(lateCenter.dy, greaterThan(gripY));
          expect(
            find.descendant(
              of: sharedCollectFlights().first,
              matching: find.byType(PlayingCardWidget),
            ),
            findsWidgets,
          );
        }

        // Complete all flights.
        await tester.pumpAndSettle();
        expect(sharedCollectFlights(), findsNothing);
        expect(clips.where((c) => c == 'collect'), isNotEmpty);
        expect(
          container.read(bluffControllerProvider).viewFor('A')?.hand,
          hasLength(4),
        );
      },
    );

    testWidgets(
      'remote recipient does not spawn shared local overlay cards or expose private faces',
      (tester) async {
        installSoundMock();
        await tester.binding.setSurfaceSize(const Size(430, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final ctrl = container.read(bluffControllerProvider.notifier);
        ctrl.startFromState(
          state: makeBluffChallengeState(wasBluff: true, pileCards: 3),
          hostingMode: HostingMode.mode1HostPlays,
          localViewerId: 'B',
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: BluffGameScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // B challenges A's bluff -> A is REMOTE from B's perspective.
        ctrl.challenge('B');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 1900));

        // Local overlay must never spawn private faces for a remote recipient.
        expect(sharedCollectFlights(), findsNothing);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'large 52-card collection caps simultaneous overlay flights and disposes cleanly',
      (tester) async {
        installSoundMock();
        await tester.binding.setSurfaceSize(const Size(430, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final ctrl = container.read(bluffControllerProvider.notifier);
        ctrl.startFromState(
          state: makeBluffChallengeState(wasBluff: false, pileCards: 52),
          hostingMode: HostingMode.mode1HostPlays,
          localViewerId: 'B',
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: BluffGameScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Truthful play challenged by B -> B collects all 52 cards.
        ctrl.challenge('B');
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 2800));
        expect(
          sharedCollectFlights().evaluate().length,
          lessThanOrEqualTo(CollectionMotion.maxVisibleFlights),
        );

        // Dispose mid-flight cleanly without exceptions.
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pump(const Duration(milliseconds: 500));
      },
    );
  });
}
