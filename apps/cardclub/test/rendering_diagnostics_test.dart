import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/bluff/latency_diagnostics_screen.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';

FrameTiming _frame({required int buildUs, required int rasterUs}) {
  return FrameTiming(
    vsyncStart: 0,
    buildStart: 0,
    buildFinish: buildUs,
    rasterStart: buildUs,
    rasterFinish: buildUs + rasterUs,
    rasterFinishWallTime: buildUs + rasterUs,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('rendering diagnostics are off by default, separate from network stats, respect 60/90/120 Hz budgets, and do not notify listeners per frame', () {
    final store = LatencyDiagnosticsStore();
    expect(store.renderingEnabled, isFalse);

    // Disabled store ignores timings.
    store.recordRenderTimings([_frame(buildUs: 5000, rasterUs: 4000)]);
    expect(store.renderFrameCount, 0);

    var listenerCalls = 0;
    store.addListener(() => listenerCalls++);

    store.setRenderingEnabled(true);
    expect(listenerCalls, 1);

    // 120 Hz -> 8.33 ms budget (8333 us).
    store.setRefreshRateForTesting(120.0);
    expect(store.frameBudgetMs, closeTo(8.33, 0.01));

    store.recordRenderTimings([
      _frame(buildUs: 4000, rasterUs: 3000), // within 8.33 ms
      _frame(buildUs: 10000, rasterUs: 2000), // build > 8.33 ms (over)
      _frame(buildUs: 2000, rasterUs: 9000), // raster > 8.33 ms (over)
      _frame(buildUs: 6000, rasterUs: 6000), // both <= 8.33 ms (within)
    ]);

    // Zero per-frame listener notifications.
    expect(listenerCalls, 1);
    expect(store.renderFrameCount, 4);
    expect(store.overBudgetFrameCount, 2);
    expect(store.overBudgetPercent, closeTo(50.0, 0.01));
    // Separated from network metrics.
    expect(store.playConfirmMs.totalCount, 0);
    expect(store.appPingRttMs.totalCount, 0);

    final report = store.buildSanitizedReport(
      role: 'Offline Bots',
      playerCount: 4,
    );
    expect(report, contains('[Rendering Performance (Separated)]'));
    expect(report, contains('Refresh Rate: 120 Hz | Frame Budget: 8.33 ms'));
    expect(report, contains('Full Recording: 4 frames'));
    expect(report, contains('Over Budget: 2/4 (50.0%)'));
    expect(report, contains('Rolling Window (last 512 frames):'));
    expect(report, contains('Render Build (<=512): n=4'));
    expect(report, contains('Render Raster (<=512): n=4'));
    expect(report, isNot(contains('cardId')));

    // Exceeding 512 frames: rolling window evicts old samples while full-recording counters stay exact.
    store.reset();
    store.recordRenderTimings([
      for (var i = 0; i < 600; i++)
        _frame(buildUs: i < 50 ? 10000 : 4000, rasterUs: 3000),
    ]);
    expect(store.renderFrameCount, 600);
    expect(store.overBudgetFrameCount, 50);
    expect(store.renderBuildMs.capacity, 512);
    // All 50 slow frames (indices 0..49) were evicted from the 512-frame window.
    expect(store.renderBuildMs.summarize().max, closeTo(4.0, 0.01));

    // Lifecycle callback suspension when leaving gameplay or entering diagnostics.
    store.setInActiveGameplay(true);
    store.setInDiagnosticsScreen(false);
    expect(store.timingsRegistered, isTrue);
    store.setInDiagnosticsScreen(true);
    expect(store.timingsRegistered, isFalse);
    store.setInDiagnosticsScreen(false);
    expect(store.timingsRegistered, isTrue);
    store.setInActiveGameplay(false);
    expect(store.timingsRegistered, isFalse);
    // Completed report is preserved after exiting gameplay.
    expect(store.renderFrameCount, 600);

    // Switching offline/multiplayer match contexts isolates measurements.
    store.onRenderSessionContext('offline:1');
    expect(store.renderFrameCount, 0);
    store.recordRenderTimings([_frame(buildUs: 4000, rasterUs: 3000)]);
    expect(store.renderFrameCount, 1);
    store.onRenderSessionContext('offline:2');
    expect(store.renderFrameCount, 0);

    // Same frames at 60 Hz (16.67 ms budget) -> 0 over budget.
    store.reset();
    store.setRefreshRateForTesting(60.0);
    store.recordRenderTimings([
      _frame(buildUs: 10000, rasterUs: 2000),
      _frame(buildUs: 2000, rasterUs: 9000),
    ]);
    expect(store.overBudgetFrameCount, 0);
    expect(store.overBudgetPercent, 0.0);

    store.setRenderingEnabled(false);
    expect(store.timingsRegistered, isFalse);
  });

  testWidgets(
    'LatencyDiagnosticsScreen Start/Stop/Reset works and is accessible in offline bot mode',
    (tester) async {
      latencyDiagnostics.setEnabled(false);
      latencyDiagnostics.setRenderingEnabled(false);
      latencyDiagnostics.reset();
      addTearDown(() {
        latencyDiagnostics.setEnabled(false);
        latencyDiagnostics.setRenderingEnabled(false);
        latencyDiagnostics.reset();
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(botMatchProvider.notifier)
          .startMatch(
            config: const BluffConfig(playerIds: ['you', 'bot_1']),
            seed: 1,
            speed: BotSpeed.normal,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BluffGameScreen(isBotMode: true)),
        ),
      );
      await tester.pump();

      // Diagnostics button is visible in offline bot mode.
      final diagButton = find.byTooltip('Latency diagnostics');
      expect(diagButton, findsOneWidget);
      await tester.tap(diagButton);
      await tester.pumpAndSettle();

      expect(find.byType(LatencyDiagnosticsScreen), findsOneWidget);
      expect(find.text('Rendering Performance'), findsOneWidget);
      expect(find.text('Start'), findsOneWidget);

      await tester.tap(find.text('Start'));
      await tester.pump();
      expect(latencyDiagnostics.renderingEnabled, isTrue);
      expect(find.text('Stop'), findsOneWidget);

      await tester.tap(find.text('Stop'));
      await tester.pump();
      expect(latencyDiagnostics.renderingEnabled, isFalse);
      expect(find.text('Start'), findsOneWidget);

      // Cleanly stop bot match before teardown.
      container.read(botMatchProvider.notifier).stopMatch();
    },
  );
}
