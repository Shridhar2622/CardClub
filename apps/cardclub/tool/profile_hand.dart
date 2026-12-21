import 'dart:async';
import 'dart:math';

import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/curved_hand_surface.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:cardclub/main.dart' as app;
import 'package:flutter/scheduler.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

// Standalone profile entry point. Never runs in the regular app.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(CardSpriteAtlas.instance.preloadAll());
  runApp(
    const MaterialApp(
      home: Scaffold(body: SafeArea(child: _Run())),
    ),
  );
}

class _Run extends StatefulWidget {
  const _Run();
  @override
  State<_Run> createState() => _RunState();
}

class _RunState extends State<_Run> {
  BluffState deal() => BluffEngine.newGame(
    BluffConfig(
      playerIds: const ['A', 'B', 'C', 'D'],
      deckCount: 2,
      direction: TurnDirection.clockwise,
    ),
    random: Random(321),
  );
  late BluffState game = deal();
  int pass = 0;
  Set<String> selected = {};
  final fan = GlobalKey();
  final frames = <FrameTiming>[];
  void record(List<FrameTiming> data) => frames.addAll(data);
  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addTimingsCallback(record);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(run());
    });
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(record);
    super.dispose();
  }

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  void report(String phase) {
    if (frames.isEmpty) {
      debugPrint('CCBench empty $phase');
      return;
    }
    String stats(Duration Function(FrameTiming) read) {
      final values = frames.map((f) => read(f).inMicroseconds).toList()..sort();
      return [50, 95]
          .map(
            (p) => (values[(p * values.length / 100).ceil() - 1] / 1000)
                .toStringAsFixed(2),
          )
          .join('/');
    }

    final slow = frames
        .where(
          (f) =>
              max(
                f.buildDuration.inMicroseconds,
                f.rasterDuration.inMicroseconds,
              ) >
              16667,
        )
        .length;
    debugPrint(
      'CCBench $pass $phase ui=${stats((f) => f.buildDuration)} raster=${stats((f) => f.rasterDuration)} over=$slow/${frames.length}',
    );
    frames.clear();
  }

  Future<void> run() async {
    for (var round = 0; round < 4; round++) {
      if (round > 0) {
        setState(() {
          pass = round;
          game = deal();
          selected = {};
        });
      }
      await wait(2050);
      report('deal');
      ScrollPosition? scroll;
      VoidCallback? tap;
      void find(Element e) {
        if (e is StatefulElement && e.state is ScrollableState) {
          scroll = (e.state as ScrollableState).position;
        }
        final w = e.widget;
        if (w is PlayingCardWidget) tap ??= w.onTap;
        e.visitChildren(find);
      }

      fan.currentContext!.visitChildElements(find);
      for (final dest in [scroll!.maxScrollExtent, 0.0]) {
        await scroll!.animateTo(
          dest,
          duration: const Duration(milliseconds: 1100),
          curve: Curves.linear,
        );
      }
      await wait(250);
      report('scroll');
      tap!();
      await wait(600);
      setState(() => selected = {});
      await wait(550);
      report('select');
      for (final id in ['A', 'B', 'C']) {
        final ids = game.viewFor(id).hand.take(4).map((c) => c.cardId).toList();
        setState(
          () => game = BluffEngine.apply(
            game,
            PlayCardsAction(playerId: id, cardIds: ids, declaredRank: Rank.ace),
          ).state,
        );
        await wait(800);
      }
      report('pile');
      setState(
        () => game = BluffEngine.apply(
          game,
          const ChallengeAction(playerId: 'D'),
        ).state,
      );
      await wait(4250);
      report('collect');
    }
    debugPrint('CCBench done');
    app.main();
  }

  @override
  Widget build(BuildContext context) {
    final view = game.viewFor('C');
    return Column(
      children: [
        SizedBox(
          height: 215,
          child: MasterTableView(
            key: ValueKey(pass),
            publicView: view.publicView,
            gameLog: const [],
            compact: true,
          ),
        ),
        Text(
          'CardClub performance test · ${pass + 1}/4',
          style: const TextStyle(color: Colors.white),
        ),
        Expanded(
          child: SingleChildScrollView(
            child: CurvedHandSurface(
              key: fan,
              hand: view.hand,
              playerView: view,
              grouped: false,
              selectedCardIds: selected,
              onSelectionChanged: (ids) => setState(() => selected = ids),
            ),
          ),
        ),
      ],
    );
  }
}
