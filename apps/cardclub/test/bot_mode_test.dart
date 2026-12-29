import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/lobby/bot_setup_screen.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:cardclub/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  test(
    'spectator replay is deterministic, public only and ignores human input',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final runner = container.read(botMatchProvider.notifier);
      BotMatchState read() => container.read(botMatchProvider);
      final names = BotMatchRunner.buildPlayerNames(7, spectator: true);
      expect(names, isNot(contains('You')));
      runner.startMatch(
        config: BluffConfig(playerIds: names, deckCount: 1),
        seed: 321,
        speed: BotSpeed.fast,
        spectator: true,
        startPaused: true,
        difficulty: BotDifficulty.hard,
      );
      List<String> run() {
        final log = <String>[];
        while (read().publicView!.winnerPlayerId == null && log.length < 1500) {
          expect(read().humanView, isNull);
          expect(read().isHumanTurn, isFalse);
          final previous = read();
          runner.humanPass();
          runner.humanPlay(['fake'], Rank.king);
          runner.humanChallenge();
          expect(read(), same(previous));
          runner.stepOneBotTurn();
          expect(read().errorMessage, isNull);
          log.add(read().gameLog.first);
        }
        expect(read().publicView!.winnerPlayerId, isNotNull);
        return log;
      }

      final first = run();
      runner.setSpeed(BotSpeed.normal);
      runner.restartSameSeed();
      expect(run(), first);
      runner.rematch();
      expect(read().spectator, isTrue);
      expect(read().seed, 322);
      expect(read().publicView!.stats.turns, 0);
      expect(read().publicView!.winnerPlayerId, isNull);
      runner.stopMatch();
    },
  );

  testWidgets(
    'spectator controls start, pause, step, resume and restart with no hand',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: BotSetupScreen())),
      );
      await tester.tap(find.text('Spectator Mode'));
      await tester.pumpAndSettle();
      expect(find.text('You'), findsNothing);
      await tester.ensureVisible(find.text('Fast'));
      await tester.tap(find.text('Fast'));
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Watch Game'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Watch Game'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.byType(MasterTableView), findsOneWidget);
      expect(find.byType(HandView), findsNothing);
      expect(find.byTooltip('Hide hand'), findsNothing);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(BluffGameScreen)),
        listen: false,
      );
      BotMatchState read() => container.read(botMatchProvider);
      expect(read().publicView!.isOpeningPlay, isFalse);
      await tester.tap(find.text('Pause'));
      await tester.pump();
      final paused = read();
      await tester.pump(const Duration(seconds: 1));
      expect(read(), same(paused));
      await tester.tap(find.text('Step Bot'));
      await tester.pump();
      expect(read(), isNot(same(paused)));
      expect(read().paused, isTrue);
      await tester.tap(find.text('Restart Seed'));
      await tester.pump();
      expect(read().publicView!.isOpeningPlay, isTrue);
      await tester.tap(find.text('Resume'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(read().publicView!.isOpeningPlay, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  group('BotMatchRunner unit tests', () {
    test(
      '2-player bot match runs human action and scheduled bot turn',
      () async {
        final container = ProviderContainer();
        addTearDown(() {
          container.read(botMatchProvider.notifier).stopMatch();
          container.dispose();
        });

        final runner = container.read(botMatchProvider.notifier);
        runner.startMatch(
          config: const BluffConfig(
            playerIds: <String>['You', 'Bot Alex'],
            deckCount: 1,
            distribution: EqualAllDistribution(),
            direction: TurnDirection.clockwise,
          ),
          speed: BotSpeed.fast,
          seed: 7,
        );

        final initial = container.read(botMatchProvider);
        expect(initial.hasGame, isTrue);
        expect(initial.publicView!.players.length, 2);
        expect(initial.isHumanTurn, isTrue);
        expect(initial.humanView!.hand.length, 26);

        // Human plays 1 card with its actual rank.
        final firstCard = initial.humanView!.hand.first;
        runner.humanPlay(<String>[firstCard.cardId], firstCard.rank);

        final afterHuman = container.read(botMatchProvider);
        expect(afterHuman.publicView!.currentTurnPlayerId, 'Bot Alex');
        expect(afterHuman.isHumanTurn, isFalse);

        // Wait for Fast Test Mode bot delay (150ms) + margin.
        await Future<void>.delayed(const Duration(milliseconds: 220));

        final afterBot = container.read(botMatchProvider);
        expect(afterBot.publicView!.currentTurnPlayerId, 'You');
        expect(afterBot.isHumanTurn, isTrue);
      },
    );

    test('4-player bot match executes consecutive bot turns', () async {
      final container = ProviderContainer();
      addTearDown(() {
        container.read(botMatchProvider.notifier).stopMatch();
        container.dispose();
      });

      final runner = container.read(botMatchProvider.notifier);
      runner.startMatch(
        config: const BluffConfig(
          playerIds: <String>['You', 'Bot Alex', 'Bot Sam', 'Bot Max'],
          deckCount: 1,
          distribution: EqualAllDistribution(),
          direction: TurnDirection.clockwise,
        ),
        speed: BotSpeed.fast,
        seed: 42,
      );

      final initial = container.read(botMatchProvider);
      final card = initial.humanView!.hand.first;
      runner.humanPlay(<String>[card.cardId], card.rank);

      // 3 bots * 150ms = 450ms -> allow generous margin.
      await Future<void>.delayed(const Duration(milliseconds: 650));

      final afterBots = container.read(botMatchProvider);
      expect(afterBots.publicView!.currentTurnPlayerId, 'You');
      expect(afterBots.gameLog.length, greaterThanOrEqualTo(4));
    });

    test(
      'restartSameSeed reproduces initial hand and cancels pending timer',
      () async {
        final container = ProviderContainer();
        addTearDown(() {
          container.read(botMatchProvider.notifier).stopMatch();
          container.dispose();
        });

        final runner = container.read(botMatchProvider.notifier);
        runner.startMatch(
          config: const BluffConfig(
            playerIds: <String>['You', 'Bot Alex'],
            deckCount: 1,
            distribution: FixedCountDistribution(cardsPerPlayer: 5),
            direction: TurnDirection.clockwise,
          ),
          speed: BotSpeed.fast,
          seed: 99,
        );

        final firstHand = container
            .read(botMatchProvider)
            .humanView!
            .hand
            .map((c) => c.cardId)
            .toList(growable: false);

        // Trigger a bot turn timer, then immediately restart before it fires.
        runner.humanPlay(<String>[firstHand.first], Rank.ace);
        expect(
          container.read(botMatchProvider).publicView!.currentTurnPlayerId,
          'Bot Alex',
        );

        runner.restartSameSeed();
        await Future<void>.delayed(const Duration(milliseconds: 220));

        final restarted = container.read(botMatchProvider);
        expect(restarted.isHumanTurn, isTrue);
        expect(restarted.publicView!.currentTurnPlayerId, isNull);
        expect(restarted.publicView!.pileCount, 0);
        expect(
          restarted.humanView!.hand
              .map((c) => c.cardId)
              .toList(growable: false),
          firstHand,
        );
      },
    );

    test(
      'pause, stepOneBotTurn, resume, and animationBusy gate bot turns',
      () async {
        final container = ProviderContainer();
        addTearDown(() {
          container.read(botMatchProvider.notifier).stopMatch();
          container.dispose();
        });

        final runner = container.read(botMatchProvider.notifier);
        runner.startMatch(
          config: const BluffConfig(
            playerIds: <String>['You', 'Bot Alex', 'Bot Sam'],
            deckCount: 1,
            distribution: FixedCountDistribution(cardsPerPlayer: 5),
            direction: TurnDirection.clockwise,
          ),
          speed: BotSpeed.fast,
          seed: 12,
          startPaused: true,
        );

        final card = container.read(botMatchProvider).humanView!.hand.first;
        runner.humanPlay(<String>[card.cardId], card.rank);

        // Paused: bot must not act automatically.
        await Future<void>.delayed(const Duration(milliseconds: 220));
        expect(
          container.read(botMatchProvider).publicView!.currentTurnPlayerId,
          'Bot Alex',
        );

        // Step one bot turn manually.
        runner.stepOneBotTurn();
        expect(
          container.read(botMatchProvider).publicView!.currentTurnPlayerId,
          'Bot Sam',
        );

        // Lock animationBusy and resume: bot must wait until animationBusy is false.
        runner.setAnimationBusy(true);
        runner.resume();
        await Future<void>.delayed(const Duration(milliseconds: 220));
        expect(
          container.read(botMatchProvider).publicView!.currentTurnPlayerId,
          'Bot Sam',
        );

        // Unlock animationBusy: bot completes turn.
        runner.setAnimationBusy(false);
        await Future<void>.delayed(const Duration(milliseconds: 220));
        expect(
          container.read(botMatchProvider).publicView!.currentTurnPlayerId,
          'You',
        );
      },
    );

    test(
      'debug scenarios load cleanly and winnerDeclared stops bots',
      () async {
        final container = ProviderContainer();
        addTearDown(() {
          container.read(botMatchProvider.notifier).stopMatch();
          container.dispose();
        });

        final runner = container.read(botMatchProvider.notifier);

        for (final scenario in BotDebugScenario.values) {
          runner.loadDebugScenario(scenario);
          final state = container.read(botMatchProvider);
          expect(state.hasGame, isTrue, reason: 'Scenario $scenario has game');
          expect(
            state.publicView,
            isNotNull,
            reason: 'Scenario $scenario has publicView',
          );
          expect(
            state.humanView,
            isNotNull,
            reason: 'Scenario $scenario has humanView',
          );
        }

        runner.loadDebugScenario(BotDebugScenario.allRanks);
        expect(
          container
              .read(botMatchProvider)
              .humanView!
              .hand
              .map((c) => c.rank)
              .toSet()
              .length,
          13,
        );
        runner.loadDebugScenario(BotDebugScenario.collectThirty);
        expect(container.read(botMatchProvider).publicView!.pileCount, 30);
        runner.humanChallenge();
        expect(container.read(botMatchProvider).humanView!.hand.length, 43);
        // After winnerDeclared, waiting past bot delay must not mutate state.
        runner.loadDebugScenario(BotDebugScenario.winnerDeclared);
        final winnerState = container.read(botMatchProvider);
        expect(winnerState.publicView!.winnerPlayerId, isNotNull);
        final logLen = winnerState.gameLog.length;

        await Future<void>.delayed(const Duration(milliseconds: 220));
        expect(container.read(botMatchProvider).gameLog.length, logLen);
      },
    );
  });

  group('Bot Mode UI widget tests', () {
    testWidgets('Home screen navigates to BotSetupScreen', (tester) async {
      await tester.pumpWidget(const ProviderScope(child: CardClubApp()));

      expect(find.text('Explore Games'), findsOneWidget);
      await tester.tap(find.text('Explore Games'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Bluff'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Play with Bots'));
      await tester.pumpAndSettle();

      expect(find.text('Play with Bots'), findsOneWidget);
      expect(find.text('You'), findsOneWidget);
      expect(find.text('Bot Alex'), findsOneWidget);
      expect(find.text('Bot Sam'), findsOneWidget);
      expect(find.text('Bot Max'), findsOneWidget);
      expect(find.text('Trickster'), findsOneWidget);
      expect(find.text('Detective'), findsOneWidget);
      expect(find.text('Gambler'), findsOneWidget);
      expect(find.text('Expert'), findsOneWidget);
      expect(find.text('4'), findsOneWidget);
    });

    testWidgets(
      'BotSetupScreen supports min 2 players, >6 players, speed toggle, and launches BluffGameScreen',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2280);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          const ProviderScope(child: MaterialApp(home: BotSetupScreen())),
        );

        // Decrement from 4 to 2 (cannot go to 1).
        final removeIcons = find.byIcon(Icons.remove_circle_outline);
        await tester.tap(removeIcons.first);
        await tester.pump();
        await tester.tap(removeIcons.first);
        await tester.pump();
        expect(find.text('2'), findsOneWidget);
        expect(find.text('Bot Alex'), findsOneWidget);
        expect(find.text('Bot Sam'), findsNothing);

        // Attempt extra decrement stays at 2.
        await tester.tap(removeIcons.first);
        await tester.pump();
        expect(find.text('2'), findsOneWidget);

        // Increment up to 7 (no 6-player cap).
        final addIcons = find.byIcon(Icons.add_circle_outline);
        for (var i = 0; i < 5; i++) {
          await tester.tap(addIcons.first);
          await tester.pump();
        }
        expect(find.text('7'), findsOneWidget);

        // Switch speed to Fast.
        await tester.ensureVisible(find.text('Expert'));
        await tester.tap(find.text('Expert'));
        await tester.ensureVisible(find.text('Fast'));
        await tester.tap(find.text('Fast'));
        await tester.pump();

        // Start Game -> navigates to BluffGameScreen(isBotMode: true).
        await tester.scrollUntilVisible(
          find.text('Start Game'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Start Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.byType(BluffGameScreen), findsOneWidget);
        expect(find.text('Bluff'), findsOneWidget);
        expect(find.text('Play'), findsOneWidget);
        expect(find.text('Restart Seed'), findsNothing);
        await tester.tap(find.byTooltip('Show bot tools'));
        await tester.pump();
        expect(find.text('Restart Seed'), findsOneWidget);
        expect(find.text('Speed: Fast'), findsOneWidget);
        await tester.tap(find.byTooltip('Hide bot tools'));
        await tester.pump();
        expect(find.text('Restart Seed'), findsNothing);

        // Clean up by popping back cleanly.
        Navigator.of(tester.element(find.byType(BluffGameScreen))).pop();
        await tester.pump();
      },
    );
  });
}
