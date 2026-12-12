import 'dart:async';

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Responsive Bluff game screen supporting all 3 presentation modes:
/// - Mode 1: Host Plays (collapsible/draggable Table + Hand)
/// - Mode 2: Dedicated Master Table (full-screen public Table)
/// - Mode 3: Player Device (primary Hand + compact status bar + expandable Table)
class BluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff game screen.
  const BluffGameScreen({super.key});

  @override
  ConsumerState<BluffGameScreen> createState() => _BluffGameScreenState();
}

class _BluffGameScreenState extends ConsumerState<BluffGameScreen> {
  double _mode1TableFraction = 0.35;
  bool _mode1TableCollapsed = false;
  bool _mode3TableExpanded = false;
  bool _showDevSeatSwitcher = false;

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
    final mode = controllerState.hostingMode;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          mode == HostingMode.mode2DedicatedTable
              ? 'Bluff • Master Table'
              : 'Bluff',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        actions: <Widget>[
          if (kDebugMode && mode != HostingMode.mode2DedicatedTable)
            IconButton(
              tooltip: 'Dev Seat Switcher',
              onPressed: () {
                setState(() => _showDevSeatSwitcher = !_showDevSeatSwitcher);
              },
              icon: Icon(
                Icons.switch_account_outlined,
                color: _showDevSeatSwitcher ? kCardClubGreen : Colors.white54,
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
          if (kDebugMode &&
              _showDevSeatSwitcher &&
              mode != HostingMode.mode2DedicatedTable)
            _buildDevSeatSwitcher(publicView, viewerId, controller),
          if (controllerState.errorMessage != null)
            _buildErrorBanner(controllerState.errorMessage!, controller),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return switch (mode) {
                  HostingMode.mode2DedicatedTable => MasterTableView(
                    publicView: publicView,
                    gameLog: controllerState.gameLog,
                    compact: false,
                  ),
                  HostingMode.mode3PlayerDevice =>
                    playerView == null
                        ? const SizedBox.shrink()
                        : _buildMode3PlayerLayout(
                            publicView: publicView,
                            playerView: playerView,
                            gameLog: controllerState.gameLog,
                            controller: controller,
                            constraints: constraints,
                          ),
                  HostingMode.mode1HostPlays =>
                    playerView == null
                        ? MasterTableView(
                            publicView: publicView,
                            gameLog: controllerState.gameLog,
                          )
                        : _buildMode1HostPlaysLayout(
                            publicView: publicView,
                            playerView: playerView,
                            gameLog: controllerState.gameLog,
                            controller: controller,
                            constraints: constraints,
                          ),
                };
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMode1HostPlaysLayout({
    required BluffPublicView publicView,
    required BluffPlayerView playerView,
    required List<String> gameLog,
    required BluffGameController controller,
    required BoxConstraints constraints,
  }) {
    if (constraints.maxWidth >= 700) {
      return Row(
        children: <Widget>[
          if (!_mode1TableCollapsed)
            Expanded(
              flex: 4,
              child: MasterTableView(
                publicView: publicView,
                gameLog: gameLog,
                compact: false,
              ),
            ),
          GestureDetector(
            onTap: () =>
                setState(() => _mode1TableCollapsed = !_mode1TableCollapsed),
            child: Container(
              width: 22,
              color: const Color(0xFF0E0E0E),
              alignment: Alignment.center,
              child: Icon(
                _mode1TableCollapsed ? Icons.chevron_right : Icons.chevron_left,
                color: Colors.white54,
                size: 18,
              ),
            ),
          ),
          Expanded(flex: 6, child: _buildHand(playerView, controller)),
        ],
      );
    }

    final totalHeight = constraints.maxHeight;
    final tableHeight = _mode1TableCollapsed
        ? 0.0
        : (totalHeight * _mode1TableFraction).clamp(110.0, totalHeight * 0.65);

    return Column(
      children: <Widget>[
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          height: tableHeight,
          child: _mode1TableCollapsed
              ? const SizedBox.shrink()
              : MasterTableView(
                  publicView: publicView,
                  gameLog: gameLog,
                  compact: _mode1TableFraction < 0.5,
                ),
        ),
        _buildMode1Handle(totalHeight, publicView),
        Expanded(child: _buildHand(playerView, controller)),
      ],
    );
  }

  Widget _buildMode1Handle(double totalHeight, BluffPublicView publicView) {
    final declared = publicView.declaredRank;
    final compactSummary = _mode1TableCollapsed
        ? 'Pile: ${publicView.pileCount} • ${declared == null ? "No Rank" : "Declared: ${rankShortLabel(declared)}"}'
        : (_mode1TableFraction >= 0.5
              ? 'Collapse Table'
              : 'Expand / Drag Table');

    return GestureDetector(
      onVerticalDragUpdate: (details) {
        if (totalHeight <= 0) return;
        setState(() {
          _mode1TableCollapsed = false;
          _mode1TableFraction =
              (_mode1TableFraction + details.delta.dy / totalHeight).clamp(
                0.22,
                0.65,
              );
        });
      },
      onTap: () {
        setState(() {
          _mode1TableCollapsed = !_mode1TableCollapsed;
        });
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
              _mode1TableCollapsed
                  ? Icons.keyboard_arrow_down
                  : Icons.drag_handle,
              color: Colors.white54,
              size: 16,
            ),
            const SizedBox(width: 6),
            Text(
              compactSummary,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMode3PlayerLayout({
    required BluffPublicView publicView,
    required BluffPlayerView playerView,
    required List<String> gameLog,
    required BluffGameController controller,
    required BoxConstraints constraints,
  }) {
    final declared = publicView.declaredRank;
    final turnText = publicView.winnerPlayerId != null
        ? '${publicView.winnerPlayerId} Wins'
        : publicView.isOpeningPlay
        ? 'Any Player'
        : "${publicView.currentTurnPlayerId}'s Turn";

    return Column(
      children: <Widget>[
        GestureDetector(
          onTap: () =>
              setState(() => _mode3TableExpanded = !_mode3TableExpanded),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0E0E0E),
              border: Border(bottom: BorderSide(color: Color(0xFF262626))),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  'Pile: ${publicView.pileCount}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  declared == null
                      ? 'Rank: -'
                      : 'Rank: ${rankShortLabel(declared)}',
                  style: TextStyle(
                    color: declared != null ? kCardClubGreen : Colors.white54,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const Spacer(),
                Text(
                  turnText,
                  style: const TextStyle(
                    color: kCardClubGreen,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  _mode3TableExpanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down,
                  color: Colors.white60,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          height: _mode3TableExpanded
              ? (constraints.maxHeight * 0.42).clamp(150.0, 300.0)
              : 0.0,
          child: _mode3TableExpanded
              ? MasterTableView(
                  publicView: publicView,
                  gameLog: gameLog,
                  compact: true,
                )
              : const SizedBox.shrink(),
        ),
        Expanded(child: _buildHand(playerView, controller)),
      ],
    );
  }

  Widget _buildErrorBanner(String message, BluffGameController controller) {
    return Container(
      width: double.infinity,
      color: const Color(0xFF3A0D0D),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
          ),
          GestureDetector(
            onTap: controller.clearError,
            child: const Icon(Icons.close, color: Colors.white70, size: 16),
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
