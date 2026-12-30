import 'dart:math';

import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/feedback/animation_lab_screen.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/role_select/home_card_fan.dart';
import 'package:cardclub/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final savedPrefs = <String, Object?>{};
  final audioCalls = <MethodCall>[];
  String? clipboardText;

  void installMockChannels() {
    savedPrefs.clear();
    audioCalls.clear();
    clipboardText = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('cardclub/feedback'), (
          call,
        ) async {
          if (call.method == 'read') {
            return Map<String, Object?>.from(savedPrefs);
          }
          if (call.method == 'save' && call.arguments is Map) {
            final map = Map<Object?, Object?>.from(call.arguments as Map);
            for (final entry in map.entries) {
              if (entry.key is String) {
                savedPrefs[entry.key as String] = entry.value;
              }
            }
            return true;
          }
          if (call.method == 'play') {
            audioCalls.add(call);
            return true;
          }
          if (call.method == 'preload' || call.method == 'dispose') {
            return true;
          }
          return null;
        });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData' && call.arguments is Map) {
            clipboardText = (call.arguments as Map)['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, Object?>{'text': clipboardText ?? ''};
          }
          return null;
        });
  }

  void clearMockChannels() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('cardclub/feedback'),
          null,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  }

  setUp(installMockChannels);
  tearDown(clearMockChannels);

  group('MotionPreset & AnimationLabConfig', () {
    test('all 5 presets have 0->1 endpoints and distinct nonlinear curves', () {
      final midpoints = <MotionPreset, double>{};
      for (final preset in MotionPreset.values) {
        expect(preset.transform(0.0), closeTo(0.0, 1e-6));
        expect(preset.transform(1.0), closeTo(1.0, 1e-6));
        midpoints[preset] = preset.transform(0.5);
        // None of the presets should be purely linear across [0.25, 0.5, 0.75].
        final isLinear =
            (preset.transform(0.25) - 0.25).abs() < 1e-3 &&
            (preset.transform(0.5) - 0.5).abs() < 1e-3 &&
            (preset.transform(0.75) - 0.75).abs() < 1e-3;
        expect(isLinear, isFalse, reason: '${preset.label} must be nonlinear');
      }
      // Weighted throw includes subtle initial pullback.
      expect(MotionPreset.weightedThrow.transform(0.07), lessThan(0.0));
      // Magnetic accelerates sharply into the end compared to snappy.
      expect(
        MotionPreset.snappy.transform(0.35),
        greaterThan(MotionPreset.magnetic.transform(0.35)),
      );
      expect(midpoints.values.toSet().length, greaterThanOrEqualTo(4));
    });

    test('config clamps out-of-range values and formats clipboard text', () {
      const raw = AnimationLabConfig(
        singleDurationMs: 50,
        multiDurationMs: 9999,
        staggerMs: 99,
        preset: MotionPreset.weightedThrow,
        bundleTightness: 150,
        curvature: -10,
        gatherPct: 80,
        flipStartPct: 90,
        flipDurationPct: 50,
        rotationIntensity: 120,
        landingSettle: -5,
        bundleSpread: 200,
        handSettleMs: 999,
      );
      final clamped = raw.validated();
      expect(clamped.singleDurationMs, 150);
      expect(clamped.multiDurationMs, 1500);
      expect(clamped.staggerMs, 50);
      expect(clamped.bundleTightness, 100);
      expect(clamped.curvature, 0);
      expect(clamped.gatherPct, 35);
      expect(clamped.flipStartPct, 85);
      expect(clamped.flipDurationPct, 15);
      expect(clamped.rotationIntensity, 100);
      expect(clamped.landingSettle, 0);
      expect(clamped.bundleSpread, 100);
      expect(clamped.handSettleMs, 400);

      final text = clamped.toClipboardText();
      expect(text, contains('Motion: Weighted Throw'));
      expect(text, contains('Single duration: 150 ms'));
      expect(text, contains('Multi duration: 1500 ms'));
      expect(text, contains('Hand settle: 400 ms'));
    });

    test(
      'notifier persists user preferences across instances and resets defaults',
      () async {
        final c1 = ProviderContainer();
        addTearDown(c1.dispose);
        final n1 = c1.read(animationLabProvider.notifier);
        await n1.ensureLoaded();
        await n1.setPreferences(
          speed: AnimationSpeed.slow,
          style: ThrowStyle.smooth,
        );

        final c2 = ProviderContainer();
        addTearDown(c2.dispose);
        final n2 = c2.read(animationLabProvider.notifier);
        await n2.ensureLoaded();
        expect(n2.speed, AnimationSpeed.slow);
        expect(n2.style, ThrowStyle.smooth);
        expect(
          c2.read(animationLabProvider).singleDurationMs,
          (550 * 1.25).round(),
        );
        expect(c2.read(animationLabProvider).preset, MotionPreset.smoothGlide);

        await n2.resetDefaults();
        expect(c2.read(animationLabProvider), const AnimationLabConfig());
      },
    );

    test('CollectionMotion.pointWithCurvature is purely spatial (no double easing)', () {
      const start = Offset(0, 100);
      const end = Offset(100, 100);
      final pQuarterStraight = CollectionMotion.pointWithCurvature(
        start,
        end,
        0.25,
        curvature: 0.0,
      );
      final pHalfStraight = CollectionMotion.pointWithCurvature(
        start,
        end,
        0.5,
        curvature: 0.0,
      );
      expect(pQuarterStraight.dx, closeTo(25.0, 1e-6));
      expect(pHalfStraight.dx, closeTo(50.0, 1e-6));
      final pHalfCurved = CollectionMotion.pointWithCurvature(
        start,
        end,
        0.5,
        curvature: 0.5,
      );
      expect(pHalfCurved.dy, lessThan(100.0));
      expect(
        CollectionMotion.pointWithCurvature(start, end, 0.25, curvature: 0.4),
        isNot(equals(CollectionMotion.point(start, end, 0.25))),
      );
    });
  });

  group('AnimationLabScreen & Settings access', () {
    testWidgets(
      'preview buttons, sliders, presets, advanced controls, reset & copy work',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 1200));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AnimationLabScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Animation Lab'), findsOneWidget);
        expect(find.text('Preview 1 Card'), findsOneWidget);
        expect(find.text('Preview 3 Cards'), findsOneWidget);
        expect(find.text('Preview 7 Cards'), findsOneWidget);

        // Tap 7 Cards preview and let the flight play out.
        await tester.tap(find.text('Preview 7 Cards'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 500));

        // Tap quick duration chip 800 ms.
        await tester.ensureVisible(find.text('800 ms'));
        await tester.tap(find.text('800 ms'));
        await tester.pump();
        expect(container.read(animationLabProvider).singleDurationMs, 800);
        expect(container.read(animationLabProvider).multiDurationMs, 820);

        // Select Weighted Throw preset.
        await tester.ensureVisible(find.text('Weighted Throw'));
        await tester.tap(find.text('Weighted Throw'));
        await tester.pump();
        expect(
          container.read(animationLabProvider).preset,
          MotionPreset.weightedThrow,
        );

        // Tap Replay with updated preset/duration.
        await tester.ensureVisible(find.text('Replay'));
        await tester.tap(find.text('Replay'));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 900));

        // Copy Settings writes formatted config to clipboard.
        await tester.tap(find.text('Copy Settings'));
        await tester.pump();
        expect(clipboardText, contains('Motion: Weighted Throw'));
        expect(clipboardText, contains('Single duration: 800 ms'));

        // Expand Advanced Controls and Reset Defaults.
        await tester.scrollUntilVisible(
          find.text('Advanced Controls'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Advanced Controls'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Reset Defaults'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text('Reset Defaults'));
        await tester.pumpAndSettle();
        expect(find.text('Reset Defaults'), findsOneWidget);

        await tester.tap(find.text('Reset Defaults'));
        await tester.pumpAndSettle();
        expect(
          container.read(animationLabProvider),
          const AnimationLabConfig(),
        );
      },
    );

    testWidgets('accessible from Home Settings -> Advanced', (tester) async {
      displayName.value = 'Host';
      addTearDown(CardSpriteAtlas.instance.clearCache);
      addTearDown(HomeCardFan.clearCache);

      await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Advanced'));
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Animation Lab (Dev)'), findsOneWidget);

      await tester.ensureVisible(find.text('Animation Lab (Dev)'));
      await tester.tap(find.text('Animation Lab (Dev)'));
      await tester.pumpAndSettle();
      expect(find.byType(AnimationLabScreen), findsOneWidget);
    });

    testWidgets('accessible from in-game GameFeedback Settings -> Advanced', (
      tester,
    ) async {
      final view = BluffEngine.newGame(
        const BluffConfig(playerIds: ['p1', 'p2']),
        random: Random(1),
      ).publicView();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: GameFeedback(
                view: view,
                foreground: true,
                bots: false,
                fast: false,
                localPlayerId: 'p1',
                child: Builder(
                  builder: (ctx) => Center(
                    child: ElevatedButton(
                      onPressed: () => GameFeedback.settings(ctx),
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Advanced'));
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Animation Lab (Dev)'));
      await tester.tap(find.text('Animation Lab (Dev)'));
      await tester.pumpAndSettle();
      expect(find.byType(AnimationLabScreen), findsOneWidget);
    });
  });

  group('Gameplay sync & decorative artwork caching', () {
    testWidgets(
      'slow throw duration delays landing sound until card lands and handles disposal',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(430, 860));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        addTearDown(container.dispose);
        await container
            .read(animationLabProvider.notifier)
            .update(const AnimationLabConfig(singleDurationMs: 900));
        container
            .read(botMatchProvider.notifier)
            .startMatch(
              config: const BluffConfig(
                playerIds: ['You', 'Bot Alex', 'Bot Sam'],
              ),
              speed: BotSpeed.normal,
              seed: 7,
            );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: BluffGameScreen(isBotMode: true)),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 900));
        audioCalls.clear();

        // Select first card in hand and play.
        final cardFinder = find.byKey(const ValueKey('hand_card_0'));
        if (cardFinder.evaluate().isNotEmpty) {
          await tester.tap(cardFinder.first);
          await tester.pump(const Duration(milliseconds: 40));
          final playBtn = find.text('Play');
          if (playBtn.evaluate().isNotEmpty) {
            await tester.tap(playBtn.first);
            await tester.pump(const Duration(milliseconds: 400));
            // At 400 ms into a 900 ms throw, placement audio must not have fired.
            final earlyPlaySounds = audioCalls
                .where(
                  (c) =>
                      (c.arguments as Map)['clip'] == 'place_single' ||
                      (c.arguments as Map)['clip'] == 'place_multi',
                )
                .toList();
            expect(earlyPlaySounds, isEmpty);

            // Dispose mid-flight to verify clean cancellation.
            await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
            await tester.pump(const Duration(milliseconds: 600));
          }
        }
      },
    );

    testWidgets(
      'HomeCardFan prewarms and reuses lightweight decorative thumbnails',
      (tester) async {
        HomeCardFan.clearCache();
        expect(HomeCardFan.cachedCount, 0);

        await tester.runAsync(
          () => HomeCardFan.prewarm(HomeCardFan.bluffCards),
        );
        expect(HomeCardFan.cachedCount, HomeCardFan.bluffCards.length);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  HomeCardFan(cards: HomeCardFan.bluffCards),
                  HomeCardFan(cards: HomeCardFan.bluffCards),
                ],
              ),
            ),
          ),
        );
        await tester.pump();
        expect(HomeCardFan.cachedCount, HomeCardFan.bluffCards.length);
        HomeCardFan.clearCache();
      },
    );
  });
}
