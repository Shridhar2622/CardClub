import 'dart:async';

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Responsive Bluff game screen supporting Mode 1 (split) and Mode 2 (dedicated).
class BluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff game screen.
  const BluffGameScreen({super.key});

  @override
  ConsumerState<BluffGameScreen> createState() => _BluffGameScreenState();
}

class _BluffGameScreenState extends ConsumerState<BluffGameScreen> {
  bool _tableExpanded = false;
  bool _mode2ShowHandPreview = false;

  @override
  Widget build(BuildContext context) {
    final controllerState = ref.watch(bluffControllerProvider);
    final publicView = controllerState.publicView;
    if (publicView == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text('No active game.', style: TextStyle(color: Colors.white)),
        ),
      );
    }

    final viewerId = controllerState.activeViewerId;
    final playerView = controllerState.viewFor(viewerId);
    final controller = ref.read(bluffControllerProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          controllerState.hostingMode == HostingMode.mode2DedicatedTable
              ? 'Bluff • Master Table'
              : 'Bluff',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: <Widget>[
          if (controllerState.hostingMode == HostingMode.mode2DedicatedTable)
            TextButton(
              onPressed: () {
                setState(() {
                  _mode2ShowHandPreview = !_mode2ShowHandPreview;
                });
              },
              child: Text(
                _mode2ShowHandPreview ? 'Table' : 'Dev Hand',
                style: const TextStyle(color: kCardClubGreen),
              ),
            ),
          IconButton(
            tooltip: 'New Game',
            onPressed: () {
              unawaited(
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute<void>(
                    builder: (_) => const CreateBluffGameScreen(),
                  ),
                ),
              );
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          _buildDevSeatSwitcher(publicView, viewerId, controller),
          if (controllerState.errorMessage != null)
            Container(
              width: double.infinity,
              color: const Color(0xFF3A0D0D),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      controllerState.errorMessage!,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                  GestureDetector(
                    onTap: controller.clearError,
                    child: const Icon(
                      Icons.close,
                      color: Colors.white70,
                      size: 16,
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (controllerState.hostingMode ==
                    HostingMode.mode2DedicatedTable) {
                  if (_mode2ShowHandPreview && playerView != null) {
                    return _buildHand(playerView, controller);
                  }
                  return MasterTableView(
                    publicView: publicView,
                    gameLog: controllerState.gameLog,
                    compact: false,
                  );
                }

                // Mode 1: Host also plays (shared Table + Hand)
                if (playerView == null) {
                  return MasterTableView(
                    publicView: publicView,
                    gameLog: controllerState.gameLog,
                  );
                }

                final isWide = constraints.maxWidth >= 700;
                if (isWide) {
                  return Row(
                    children: <Widget>[
                      Expanded(
                        flex: 4,
                        child: MasterTableView(
                          publicView: publicView,
                          gameLog: controllerState.gameLog,
                          compact: false,
                        ),
                      ),
                      Container(width: 1, color: const Color(0xFF262626)),
                      Expanded(
                        flex: 6,
                        child: _buildHand(playerView, controller),
                      ),
                    ],
                  );
                }

                final tableFlex = _tableExpanded ? 65 : 35;
                final handFlex = 100 - tableFlex;

                return Column(
                  children: <Widget>[
                    Expanded(
                      flex: tableFlex,
                      child: MasterTableView(
                        publicView: publicView,
                        gameLog: controllerState.gameLog,
                        compact: !_tableExpanded,
                      ),
                    ),
                    _buildSplitDivider(),
                    Expanded(
                      flex: handFlex,
                      child: _buildHand(playerView, controller),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDevSeatSwitcher(
    BluffPublicView publicView,
    String viewerId,
    BluffGameController controller,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF0B0B0B),
        border: Border(bottom: BorderSide(color: Color(0xFF1F1F1F))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            const Text(
              'DEV SEAT: ',
              style: TextStyle(
                color: Colors.white38,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            ...publicView.playerIds.map((id) {
              final selected = id == viewerId;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () => controller.setActiveViewer(id),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xFF0A2414)
                          : const Color(0xFF141414),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: selected
                            ? kCardClubGreen
                            : const Color(0xFF2A2A2A),
                      ),
                    ),
                    child: Text(
                      id,
                      style: TextStyle(
                        color: selected ? kCardClubGreen : Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildSplitDivider() {
    return GestureDetector(
      onTap: () {
        setState(() {
          _tableExpanded = !_tableExpanded;
        });
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 4),
        decoration: const BoxDecoration(
          color: Color(0xFF0E0E0E),
          border: Border.symmetric(
            horizontal: BorderSide(color: Color(0xFF262626)),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              _tableExpanded
                  ? Icons.keyboard_arrow_up
                  : Icons.keyboard_arrow_down,
              color: Colors.white54,
              size: 16,
            ),
            const SizedBox(width: 4),
            Text(
              _tableExpanded ? 'Collapse Table' : 'Expand Table',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHand(
    BluffPlayerView playerView,
    BluffGameController controller,
  ) {
    return HandView(
      playerView: playerView,
      onPlay: (cardIds, declaredRank) {
        controller.playCards(
          playerId: playerView.playerId,
          cardIds: cardIds,
          declaredRank: declaredRank,
        );
      },
      onPass: () => controller.pass(playerView.playerId),
      onChallenge: () => controller.challenge(playerView.playerId),
    );
  }
}
