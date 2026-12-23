import 'dart:async';
import 'dart:developer' show Timeline;
import 'dart:ui' show FramePhase;

import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/lobby/bot_setup_screen.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/main.dart' show CardClubHomeScreen;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

// Standalone Android profile target. Keep timing batches until all runs end.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  displayName.value = 'Benchmark';
  final key = GlobalKey<NavigatorState>();
  final frames = <FrameTiming>[];
  SchedulerBinding.instance.addTimingsCallback(frames.addAll);
  runApp(
    ProviderScope(
      child: MaterialApp(
        navigatorKey: key,
        theme: ThemeData.dark(),
        home: const CardClubHomeScreen(),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(
      run(key.currentState!, frames).whenComplete(
        () => SchedulerBinding.instance.removeTimingsCallback(frames.addAll),
      ),
    );
  });
}

Future<void> run(NavigatorState nav, List<FrameTiming> frames) async {
  final container = ProviderScope.containerOf(nav.context, listen: false);
  final windows = <(String, int, int)>[];
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  await wait(1100);
  for (final decks in [1, 2, 1, 2, 1, 2]) {
    final immediate = windows.length == 2;
    final label = immediate ? 'direct104' : 'setup${52 * decks}';
    if (!immediate) {
      nav.push(BluffRoute(builder: (_) => const BotSetupScreen())).ignore();
      await wait(1200);
    }
    final start = Timeline.now;
    final runner = container.read(botMatchProvider.notifier);
    runner.startMatch(
      config: BluffConfig(
        playerIds: BotMatchRunner.buildPlayerNames(4, spectator: false),
        deckCount: decks,
        direction: TurnDirection.clockwise,
      ),
      speed: BotSpeed.normal,
      seed: 321,
      startPaused: true,
    );
    final route = BluffRoute(
      builder: (_) => const BluffGameScreen(isBotMode: true),
    );
    if (immediate) {
      nav.push(route).ignore();
    } else {
      nav.pushReplacement(route).ignore();
    }
    await wait(1800);
    windows.add((label, start, Timeline.now));
    final hand = container.read(botMatchProvider).humanView?.hand;
    if (hand == null || !route.isCurrent) {
      debugPrint('CCBench interrupted at $label');
      return;
    }
    final count = windows.length % 4 == 1 ? 1 : 4;
    final play = Timeline.now;
    runner.humanPlay(
      hand.take(count).map((c) => c.cardId).toList(),
      hand.first.rank,
    );
    await wait(820);
    if (!route.isCurrent ||
        container.read(botMatchProvider).publicView?.pileCount != count) {
      throw StateError('Play rejected');
    }
    windows.add(('pile$count', play, Timeline.now));
    nav.pop();
    await wait(600);
  }
  await wait(1200);

  for (final (name, start, end) in windows) {
    final sample = frames.where((frame) {
      final time = frame.timestampInMicroseconds(FramePhase.buildStart);
      return time >= start && time < end;
    }).toList();
    if (sample.isEmpty) throw StateError('Missing frames for $name');
    String stats(int Function(FrameTiming) read) {
      final times = sample.map(read).toList()..sort();
      return [50, 95]
          .map(
            (p) => (times[(times.length * p / 100).ceil() - 1] / 1000)
                .toStringAsFixed(2),
          )
          .join('/');
    }

    final slow = sample
        .where(
          (f) =>
              f.buildDuration.inMicroseconds > 16667 ||
              f.rasterDuration.inMicroseconds > 16667,
        )
        .length;
    debugPrint(
      'CCBench $name ui=${stats((f) => f.buildDuration.inMicroseconds)} raster=${stats((f) => f.rasterDuration.inMicroseconds)} over=$slow/${sample.length}',
    );
  }
  debugPrint('CCBench done');
}
