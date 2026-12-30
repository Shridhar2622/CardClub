import 'dart:math';

import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/feedback/animations_settings_screen.dart';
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

  void installMockChannel() {
    savedPrefs.clear();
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
          if (call.method == 'preload' ||
              call.method == 'play' ||
              call.method == 'dispose') {
            return true;
          }
          return null;
        });
  }

  void clearMockChannel() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('cardclub/feedback'),
          null,
        );
  }

  setUp(installMockChannel);
  tearDown(clearMockChannel);

  group('FEEL.4D.3 defaults, presets & migration', () {
    test('production defaults match exact developer-selected values', () {
      const cfg = AnimationLabConfig();
      expect(cfg.preset, MotionPreset.naturalThrow);
      expect(cfg.singleDurationMs, 550);
      expect(cfg.multiDurationMs, 570);
      expect(cfg.staggerMs, 10);
      expect(cfg.bundleTightness, 80);
      expect(cfg.gatherPct, 20);
      expect(cfg.curvature, 40);
      expect(cfg.flipStartPct, 22);
      expect(cfg.flipDurationPct, 28);
      expect(cfg.rotationIntensity, 50);
      expect(cfg.landingSettle, 25);
      expect(cfg.bundleSpread, 35);
      expect(cfg.handSettleMs, 180);
    });

    test('all 9 speed/style combinations compute expected configs', () {
      for (final speed in AnimationSpeed.values) {
        for (final style in ThrowStyle.values) {
          final cfg = AnimationLabConfig.fromPreferences(
            speed: speed,
            style: style,
          );
          expect(cfg.preset, style.preset);
          expect(cfg.singleDurationMs, (550 * speed.multiplier).round());
          expect(cfg.multiDurationMs, (570 * speed.multiplier).round());
          expect(cfg.staggerMs, (10 * speed.multiplier).round());
          expect(cfg.handSettleMs, (180 * speed.multiplier).round());
          // Physical tuning values remain constant across speed/style choices.
          expect(cfg.bundleTightness, 80);
          expect(cfg.gatherPct, 20);
          expect(cfg.curvature, 40);
          expect(cfg.flipStartPct, 22);
          expect(cfg.flipDurationPct, 28);
          expect(cfg.rotationIntensity, 50);
          expect(cfg.landingSettle, 25);
          expect(cfg.bundleSpread, 35);
        }
      }
    });

    test('one-time migration discards legacy experimental values and preserves unrelated prefs', () async {
      savedPrefs.addAll(<String, Object?>{
        'sounds': false,
        'haptics': true,
        'cardBack': 7,
        'setupDeckCount': 2,
        // Legacy temporary Animation Lab overrides (no anim_prefs_version):
        'anim_preset': 'weightedThrow',
        'anim_singleMs': 980,
        'anim_multiMs': 1100,
        'anim_curvature': 90,
      });

      final c = ProviderContainer();
      addTearDown(c.dispose);
      final notifier = c.read(animationLabProvider.notifier);
      await notifier.ensureLoaded();

      expect(notifier.speed, AnimationSpeed.normal);
      expect(notifier.style, ThrowStyle.natural);
      expect(c.read(animationLabProvider), const AnimationLabConfig());

      // Migration wrote v2 schema without touching unrelated preferences.
      expect(
        savedPrefs['anim_prefs_version'],
        AnimationLabNotifier.prefsVersion,
      );
      expect(savedPrefs['anim_speed'], 'normal');
      expect(savedPrefs['anim_style'], 'natural');
      expect(savedPrefs['sounds'], false);
      expect(savedPrefs['haptics'], true);
      expect(savedPrefs['cardBack'], 7);
      expect(savedPrefs['setupDeckCount'], 2);
    });

    test(
      'user-selected speed and style persist across restarts and reset cleanly',
      () async {
        final c1 = ProviderContainer();
        addTearDown(c1.dispose);
        final n1 = c1.read(animationLabProvider.notifier);
        await n1.ensureLoaded();
        await n1.setPreferences(
          speed: AnimationSpeed.fast,
          style: ThrowStyle.snappy,
        );

        final c2 = ProviderContainer();
        addTearDown(c2.dispose);
        final n2 = c2.read(animationLabProvider.notifier);
        await n2.ensureLoaded();
        expect(n2.speed, AnimationSpeed.fast);
        expect(n2.style, ThrowStyle.snappy);
        expect(
          c2.read(animationLabProvider).singleDurationMs,
          (550 * 0.75).round(),
        );
        expect(c2.read(animationLabProvider).preset, MotionPreset.snappy);

        await n2.resetDefaults();
        expect(n2.speed, AnimationSpeed.normal);
        expect(n2.style, ThrowStyle.natural);
        expect(c2.read(animationLabProvider), const AnimationLabConfig());
      },
    );

    test('unknown stored speed/style safely falls back to defaults', () async {
      savedPrefs.addAll(<String, Object?>{
        'anim_prefs_version': AnimationLabNotifier.prefsVersion,
        'anim_speed': 'turbo_unknown',
        'anim_style': 'wobbly_unknown',
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final n = c.read(animationLabProvider.notifier);
      await n.ensureLoaded();
      expect(n.speed, AnimationSpeed.normal);
      expect(n.style, ThrowStyle.natural);
      expect(c.read(animationLabProvider), const AnimationLabConfig());
    });
  });

  group('FEEL.4D.3 AnimationsSettingsScreen & access points', () {
    testWidgets(
      'exposes only Speed, Style, Preview Animation, and Reset to Defaults; handles narrow screen',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 640));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: AnimationsSettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Animations'), findsOneWidget);
        expect(find.text('Animation Speed'), findsOneWidget);
        expect(find.text('Throw Style'), findsOneWidget);
        expect(find.text('Preview Animation'), findsOneWidget);
        expect(find.text('Reset to Defaults'), findsOneWidget);

        // No advanced sliders or technical controls shown to regular users.
        expect(find.byType(Slider), findsNothing);
        expect(find.text('Copy Settings'), findsNothing);
        expect(find.textContaining('ms'), findsNothing);
        expect(find.textContaining('%'), findsNothing);

        // Select Slow + Smooth and preview.
        await tester.tap(find.text('Slow'));
        await tester.pump();
        await tester.tap(find.text('Smooth'));
        await tester.pump();
        final notifier = container.read(animationLabProvider.notifier);
        expect(notifier.speed, AnimationSpeed.slow);
        expect(notifier.style, ThrowStyle.smooth);

        await tester.tap(find.text('Preview Animation'));
        await tester.pump(const Duration(milliseconds: 120));
        await tester.pump(const Duration(milliseconds: 900));

        // Reset to Defaults restores Normal + Natural.
        await tester.ensureVisible(find.text('Reset to Defaults'));
        await tester.tap(find.text('Reset to Defaults'));
        await tester.pump();
        expect(notifier.speed, AnimationSpeed.normal);
        expect(notifier.style, ThrowStyle.natural);
      },
    );

    testWidgets('accessible from Homepage Settings outside Advanced', (
      tester,
    ) async {
      displayName.value = 'Host';
      addTearDown(CardSpriteAtlas.instance.clearCache);
      addTearDown(HomeCardFan.clearCache);

      await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      // Visible directly alongside Sounds and Haptics without expanding Advanced.
      expect(find.text('Sounds'), findsOneWidget);
      expect(find.text('Haptics'), findsOneWidget);
      expect(find.text('Animations'), findsOneWidget);

      await tester.tap(find.text('Animations'));
      await tester.pumpAndSettle();
      expect(find.byType(AnimationsSettingsScreen), findsOneWidget);
    });

    testWidgets(
      'in-game Settings -> Animations shares preferences with same container',
      (tester) async {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        final view = BluffEngine.newGame(
          const BluffConfig(playerIds: ['p1', 'p2']),
          random: Random(1),
        ).publicView();

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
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
        expect(find.text('Animations'), findsOneWidget);

        await tester.tap(find.text('Animations'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Fast'));
        await tester.pump();
        await tester.tap(find.text('Snappy'));
        await tester.pump();

        expect(
          container.read(animationLabProvider.notifier).speed,
          AnimationSpeed.fast,
        );
        expect(
          container.read(animationLabProvider.notifier).style,
          ThrowStyle.snappy,
        );
      },
    );
  });
}
