import 'dart:async';

import 'package:cardclub/features/lobby/display_name.dart';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/bluff/match_results.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/hand_privacy.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Responsive Bluff game screen supporting all 3 presentation modes:
/// - Mode 1: Host Plays (Option 1: Switchable Table/Hand, Option 2: Half/Half split)
/// - Mode 2: Dedicated Master Table (full-screen public Table)
/// - Mode 3: Player Device (primary Hand + compact status bar + expandable Table)
class BluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff game screen.
  const BluffGameScreen({
    super.key,
    this.isMultiplayer = false,
    this.isBotMode = false,
  });

  /// Whether backed by live [sessionControllerProvider] (`true`).
  final bool isMultiplayer;

  /// Whether backed by offline [botMatchProvider] (`true`).
  final bool isBotMode;

  @override
  ConsumerState<BluffGameScreen> createState() => _BluffGameScreenState();
}

class _BluffGameScreenState extends ConsumerState<BluffGameScreen>
    with WidgetsBindingObserver {
  bool _hidden = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _hidden = !_foreground;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      if (!_foreground) _hidden = true;
    });
  }

  @override
  void dispose() {
    _tableFraction.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final _tableFraction = ValueNotifier<double>(0.32);
  bool? _showBotTools;
  bool _mode1TableCollapsed = false;
  bool _mode1Switchable = false;
  bool _mode1ShowingHand = false;
  bool _mode3TableExpanded = false;
  bool _showDevSeatSwitcher = false;
  bool _leavingSession = false;

  Future<void> _leaveSession() async {
    if (_leavingSession) return;
    _leavingSession = true;
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isMultiplayer) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_leaveSession());
        },
        child: _buildMultiplayerScreen(),
      );
    }
    if (widget.isBotMode) {
      return ValueListenableBuilder<String>(
        valueListenable: displayName,
        builder: (_, _, _) => _buildBotModeScreen(),
      );
    }
    return _buildLocalDevScreen();
  }

  Widget _buildBotModeScreen() {
    final botState = ref.watch(botMatchProvider);
    final botRunner = ref.read(botMatchProvider.notifier);
    final publicView = botState.publicView;
    if (publicView == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            'No active bot match.',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
    }

    return PopScope(
      onPopInvokedWithResult: (popped, _) {
        if (popped && botState.hasGame) botRunner.stopMatch();
      },
      child: _buildScaffold(
        mode: botState.spectator
            ? HostingMode.mode2DedicatedTable
            : HostingMode.mode1HostPlays,
        publicView: publicView,
        playerView: botState.humanView,
        durationMs: botRunner.finalDurationMs,
        rematch: botRunner.finalDurationMs == null ? null : botRunner.rematch,
        gameLog: botState.gameLog,
        playerNames: {
          if (displayName.value.isNotEmpty && botState.humanPlayerId != null)
            botState.humanPlayerId!: displayName.value,
        },
        connected: true,
        errorMessage: botState.errorMessage,
        onClearError: botRunner.clearError,
        onReconnect: () {},
        onLeaveOrNewGame: () {
          botRunner.stopMatch();
          Navigator.of(context).popUntil((route) => route.isFirst);
        },
        onPlay: (_, cardIds, declaredRank) {
          botRunner.humanPlay(cardIds, declaredRank);
        },
        onPass: (_) => botRunner.humanPass(),
        onChallenge: (_) => botRunner.humanChallenge(),
        devSeatHeader:
            (kDebugMode || botState.spectator) &&
                (_showBotTools ?? botState.spectator)
            ? _buildBotFastTestBar(botState, botRunner)
            : null,
      ),
    );
  }

  Widget _buildBotFastTestBar(BotMatchState botState, BotMatchRunner runner) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF0B0B0B),
        border: Border(bottom: BorderSide(color: Color(0xFF1F1F1F))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            Text(
              'SEED:${botState.seed}',
              style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
            ),
            const SizedBox(width: 8),
            _miniDevBtn(
              botState.paused ? 'Resume' : 'Pause',
              botState.paused ? runner.resume : runner.pause,
            ),
            const SizedBox(width: 6),
            _miniDevBtn('Step Bot', runner.stepOneBotTurn),
            const SizedBox(width: 6),
            _miniDevBtn('Restart Seed', runner.restartSameSeed),
            const SizedBox(width: 6),
            _miniDevBtn(
              botState.speed == BotSpeed.fast ? 'Speed: Fast' : 'Speed: Normal',
              () => runner.setSpeed(
                botState.speed == BotSpeed.fast
                    ? BotSpeed.normal
                    : BotSpeed.fast,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniDevBtn(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF161616),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF333333)),
        ),
        child: Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ),
    );
  }

  Widget _buildMultiplayerScreen() {
    final session = ref.watch(sessionControllerProvider);
    final sessionCtrl = ref.read(sessionControllerProvider.notifier);
    final snapshot = session.snapshot;
    final publicView = snapshot?.publicView;

    if (snapshot == null || publicView == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Bluff'),
        ),
        body: const Center(
          child: CircularProgressIndicator(color: kCardClubGreen),
        ),
      );
    }

    final hostPlays = snapshot.config?.hostPlays ?? true;
    final HostingMode mode;
    if (session.isHost && hostPlays) {
      mode = HostingMode.mode1HostPlays;
    } else if (session.isHost || snapshot.privateView == null) {
      // A returning player may have missed the deal for this rematch.
      // Show only the public table until the authority deals them in.
      mode = HostingMode.mode2DedicatedTable;
    } else {
      mode = HostingMode.mode3PlayerDevice;
    }

    final playerNames = <String, String>{
      for (final p in snapshot.lobby?.players ?? const <LobbyPlayer>[])
        p.playerId: p.isHost ? '${p.name} (Host)' : p.name,
    };

    final errorMsg = session.localError ?? snapshot.errorMessage;

    return _buildScaffold(
      mode: mode,
      publicView: publicView,
      playerView: snapshot.privateView,
      durationMs: publicView.durationMs,
      rematch: session.isHost && snapshot.connected && snapshot.config != null
          ? () => sessionCtrl.startGame(snapshot.config!)
          : null,
      gameLog: snapshot.gameLog,
      playerNames: playerNames,
      connected: snapshot.connected,
      errorMessage: errorMsg,
      onClearError: sessionCtrl.clearError,
      onReconnect: sessionCtrl.reconnect,
      onLeaveOrNewGame: _leaveSession,
      onPlay: (playerId, cardIds, declaredRank) {
        unawaited(
          sessionCtrl.sendAction(
            PlayCardsAction(
              playerId: playerId,
              cardIds: cardIds,
              declaredRank: declaredRank,
            ),
          ),
        );
      },
      onPass: (playerId) {
        unawaited(sessionCtrl.sendAction(PassAction(playerId: playerId)));
      },
      onChallenge: (playerId) {
        unawaited(sessionCtrl.sendAction(ChallengeAction(playerId: playerId)));
      },
    );
  }

  Widget _buildLocalDevScreen() {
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

    return _buildScaffold(
      mode: controllerState.hostingMode,
      durationMs: controller.elapsedMs,
      publicView: publicView,
      playerView: playerView,
      gameLog: controllerState.gameLog,
      playerNames: const <String, String>{},
      connected: true,
      errorMessage: controllerState.errorMessage,
      onClearError: controller.clearError,
      onReconnect: () {},
      onLeaveOrNewGame: () {
        unawaited(
          Navigator.of(context).pushReplacement(
            BluffRoute(
              builder: (_) => const CreateBluffGameScreen(isMultiplayer: false),
            ),
          ),
        );
      },
      onPlay: (playerId, cardIds, declaredRank) {
        controller.playCards(
          playerId: playerId,
          cardIds: cardIds,
          declaredRank: declaredRank,
        );
      },
      onPass: controller.pass,
      onChallenge: controller.challenge,
      devSeatHeader:
          (kDebugMode &&
              _showDevSeatSwitcher &&
              controllerState.hostingMode != HostingMode.mode2DedicatedTable)
          ? _buildDevSeatSwitcher(publicView, viewerId, controller)
          : null,
      devSeatToggleAction:
          (kDebugMode &&
              controllerState.hostingMode != HostingMode.mode2DedicatedTable)
          ? IconButton(
              tooltip: 'Dev Seat Switcher',
              onPressed: () {
                setState(() => _showDevSeatSwitcher = !_showDevSeatSwitcher);
              },
              icon: Icon(
                Icons.switch_account_outlined,
                color: _showDevSeatSwitcher ? kCardClubGreen : Colors.white54,
              ),
            )
          : null,
    );
  }

  Widget _buildScaffold({
    required int? durationMs,
    VoidCallback? rematch,
    required HostingMode mode,
    required BluffPublicView publicView,
    required BluffPlayerView? playerView,
    required List<String> gameLog,
    required Map<String, String> playerNames,
    required bool connected,
    required String? errorMessage,
    required VoidCallback onClearError,
    required VoidCallback onReconnect,
    required VoidCallback onLeaveOrNewGame,
    required void Function(String playerId, List<String> cardIds, Rank? rank)
    onPlay,
    required void Function(String playerId) onPass,
    required void Function(String playerId) onChallenge,
    Widget? devSeatHeader,
    Widget? devSeatToggleAction,
  }) {
    final spectator =
        widget.isBotMode && mode == HostingMode.mode2DedicatedTable;
    final showTools = _showBotTools ?? spectator;
    final title = mode == HostingMode.mode2DedicatedTable
        ? 'Bluff • Master Table'
        : 'Bluff';
    return GameFeedback(
      view: publicView,
      foreground: _foreground,
      bots: widget.isBotMode,
      spectator: spectator,
      fast:
          widget.isBotMode &&
          ref.watch(botMatchProvider).speed == BotSpeed.fast,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          titleSpacing: 4,
          titleTextStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
          title: widget.isBotMode && (kDebugMode || spectator)
              ? Tooltip(
                  message: showTools ? 'Hide bot tools' : 'Show bot tools',
                  child: InkWell(
                    onTap: () => setState(() => _showBotTools = !showTools),
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Icon(
                            showTools ? Icons.expand_less : Icons.expand_more,
                            size: 18,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: <Widget>[
            if (widget.isMultiplayer || (widget.isBotMode && !spectator))
              NameButton(inRoom: widget.isMultiplayer),
            Builder(
              builder: (context) => IconButton(
                tooltip: 'Game feedback',
                icon: const Icon(Icons.tune),
                onPressed: () => GameFeedback.settings(context),
              ),
            ),
            if (mode != HostingMode.mode2DedicatedTable && playerView != null)
              IconButton(
                tooltip: _hidden ? 'Show hand' : 'Hide hand',
                icon: Icon(
                  _hidden ? Icons.visibility_off : Icons.visibility,
                  color: _hidden ? kCardClubGreen : Colors.white,
                ),
                onPressed: _foreground
                    ? () => setState(() => _hidden = !_hidden)
                    : null,
              ),
            if (mode == HostingMode.mode1HostPlays)
              IconButton(
                tooltip: _mode1Switchable
                    ? 'Switch to Half Table / Half Hand'
                    : 'Switch to Table / Card Tabs',
                onPressed: () {
                  setState(() => _mode1Switchable = !_mode1Switchable);
                },
                icon: Icon(
                  _mode1Switchable
                      ? Icons.splitscreen_outlined
                      : Icons.tab_outlined,
                  color: kCardClubGreen,
                ),
              ),
            ?devSeatToggleAction,
            IconButton(
              tooltip: widget.isMultiplayer ? 'Exit Game' : 'New Game',
              onPressed: onLeaveOrNewGame,
              icon: Icon(
                widget.isMultiplayer ? Icons.exit_to_app : Icons.refresh,
              ),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            ?devSeatHeader,
            if (!connected)
              Container(
                width: double.infinity,
                color: const Color(0xFF3A2408),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: <Widget>[
                    const Expanded(
                      child: Text(
                        'Disconnected from host.',
                        style: TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: onReconnect,
                      child: const Text(
                        'Reconnect',
                        style: TextStyle(color: kCardClubGreen, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            if (errorMessage != null)
              _buildErrorBanner(errorMessage, onClearError),
            Expanded(
              child: MatchResults(
                view: publicView,
                names: playerNames,
                durationMs: durationMs,
                rematch: rematch,
                leave: onLeaveOrNewGame,
                network: widget.isMultiplayer,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return switch (mode) {
                      HostingMode.mode2DedicatedTable => MasterTableView(
                        publicView: publicView,
                        gameLog: gameLog,
                        playerNames: playerNames,
                        compact: false,
                      ),
                      HostingMode.mode3PlayerDevice =>
                        playerView == null
                            ? const SizedBox.shrink()
                            : _buildMode3PlayerLayout(
                                publicView: publicView,
                                playerView: playerView,
                                gameLog: gameLog,
                                playerNames: playerNames,
                                constraints: constraints,
                                onPlay: onPlay,
                                onPass: onPass,
                                onChallenge: onChallenge,
                              ),
                      HostingMode.mode1HostPlays =>
                        playerView == null
                            ? MasterTableView(
                                publicView: publicView,
                                gameLog: gameLog,
                                playerNames: playerNames,
                              )
                            : _buildMode1HostPlaysLayout(
                                publicView: publicView,
                                playerView: playerView,
                                gameLog: gameLog,
                                playerNames: playerNames,
                                constraints: constraints,
                                onPlay: onPlay,
                                onPass: onPass,
                                onChallenge: onChallenge,
                              ),
                    };
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMode1HostPlaysLayout({
    required BluffPublicView publicView,
    required BluffPlayerView playerView,
    required List<String> gameLog,
    required Map<String, String> playerNames,
    required BoxConstraints constraints,
    required void Function(String, List<String>, Rank?) onPlay,
    required void Function(String) onPass,
    required void Function(String) onChallenge,
  }) {
    // Option 1: Switchable Table / Card View (preserves host identity & hand)
    if (_mode1Switchable) {
      final isMyTurn =
          publicView.winnerPlayerId == null &&
          (publicView.isOpeningPlay ||
              publicView.currentTurnPlayerId == playerView.playerId);
      return Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: _mode1TabButton(
                    label: 'Master Table',
                    selected: !_mode1ShowingHand,
                    onTap: () => setState(() => _mode1ShowingHand = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _mode1TabButton(
                    label: isMyTurn ? 'My Hand • Your Turn' : 'My Hand',
                    selected: _mode1ShowingHand,
                    highlightDot: isMyTurn && !_mode1ShowingHand,
                    onTap: () => setState(() => _mode1ShowingHand = true),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _mode1ShowingHand
                ? _buildHand(
                    playerView,
                    playerNames,
                    onPlay: onPlay,
                    onPass: onPass,
                    onChallenge: onChallenge,
                  )
                : MasterTableView(
                    publicView: publicView,
                    gameLog: gameLog,
                    playerNames: playerNames,
                    compact: false,
                  ),
          ),
        ],
      );
    }

    // Option 2: Half Table / Half Hand (wide side-by-side or phone vertical split)
    if (constraints.maxWidth >= 700) {
      return Row(
        children: <Widget>[
          if (!_mode1TableCollapsed)
            Expanded(
              flex: 4,
              child: MasterTableView(
                publicView: publicView,
                gameLog: gameLog,
                playerNames: playerNames,
                compact: false,
                showTurn: _hidden,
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
          Expanded(
            flex: 6,
            child: _buildHand(
              playerView,
              playerNames,
              onPlay: onPlay,
              onPass: onPass,
              onChallenge: onChallenge,
            ),
          ),
        ],
      );
    }

    final totalHeight = constraints.maxHeight;
    // A resize changes constraints, but the hand and table data stay the same.
    MasterTableView table(bool compact) => MasterTableView(
      publicView: publicView,
      gameLog: gameLog,
      playerNames: playerNames,
      compact: compact,
      showTurn: _hidden,
    );
    final small = table(true);
    final large = table(false);
    return ValueListenableBuilder<double>(
      valueListenable: _tableFraction,
      child: _buildHand(
        playerView,
        playerNames,
        onPlay: onPlay,
        onPass: onPass,
        onChallenge: onChallenge,
      ),
      builder: (context, fraction, hand) {
        final tableHeight = _mode1TableCollapsed
            ? 0.0
            : (totalHeight * fraction).clamp(
                0.0,
                (totalHeight - 154).clamp(0.0, totalHeight),
              );
        return Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              height: tableHeight,
              child: _mode1TableCollapsed
                  ? const SizedBox.shrink()
                  : (fraction < 0.5 ? small : large),
            ),
            _buildMode1Handle(totalHeight, publicView),
            Expanded(child: hand!),
          ],
        );
      },
    );
  }

  Widget _mode1TabButton({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool highlightDot = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0A2414) : const Color(0xFF121212),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? kCardClubGreen : const Color(0xFF2A2A2A),
          ),
        ),
        alignment: Alignment.center,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (highlightDot) ...<Widget>[
              const Icon(Icons.circle, size: 8, color: kCardClubGreen),
              const SizedBox(width: 6),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? kCardClubGreen : Colors.white70,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMode1Handle(double totalHeight, BluffPublicView publicView) {
    final declared = publicView.declaredRank;
    final summary =
        'Pile: ${publicView.pileCount} • ${declared == null ? "No Rank" : "Declared: ${rankShortLabel(declared)}"}';
    return Semantics(
      key: const ValueKey('tableGrip'),
      button: true,
      label: _mode1TableCollapsed ? 'Expand table' : 'Collapse table',
      hint: 'Drag vertically to resize',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onVerticalDragUpdate: (details) {
          if (totalHeight <= 0) return;
          if (_mode1TableCollapsed) {
            setState(() => _mode1TableCollapsed = false);
          }
          _tableFraction.value =
              (_tableFraction.value + details.delta.dy / totalHeight).clamp(
                0.22,
                0.65,
              );
        },
        onTap: () {
          setState(() {
            _mode1TableCollapsed = !_mode1TableCollapsed;
          });
        },
        child: SizedBox(
          width: double.infinity,
          height: 32,
          child: Center(
            child: _mode1TableCollapsed
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.keyboard_arrow_down,
                        color: Colors.white54,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        summary,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  )
                : Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white38,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildMode3PlayerLayout({
    required BluffPublicView publicView,
    required BluffPlayerView playerView,
    required List<String> gameLog,
    required Map<String, String> playerNames,
    required BoxConstraints constraints,
    required void Function(String, List<String>, Rank?) onPlay,
    required void Function(String) onPass,
    required void Function(String) onChallenge,
  }) {
    String nameOf(String id) => playerNames[id] ?? id;
    final declared = publicView.declaredRank;
    final turnText = publicView.winnerPlayerId != null
        ? '${nameOf(publicView.winnerPlayerId!)} Wins'
        : publicView.isOpeningPlay
        ? 'Any Player'
        : "${nameOf(publicView.currentTurnPlayerId!)}'s Turn";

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
              ? (constraints.maxHeight * 0.42).clamp(0.0, 300.0)
              : 0.0,
          child: _mode3TableExpanded
              ? MasterTableView(
                  publicView: publicView,
                  gameLog: gameLog,
                  playerNames: playerNames,
                  compact: true,
                )
              : const SizedBox.shrink(),
        ),
        Expanded(
          child: _buildHand(
            playerView,
            playerNames,
            onPlay: onPlay,
            onPass: onPass,
            onChallenge: onChallenge,
          ),
        ),
      ],
    );
  }

  Widget _buildErrorBanner(String message, VoidCallback onClear) {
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
            onTap: onClear,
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
    Map<String, String> playerNames, {
    required void Function(String, List<String>, Rank?) onPlay,
    required void Function(String) onPass,
    required void Function(String) onChallenge,
  }) {
    return HandPrivacy(
      key: ValueKey(playerView.playerId),
      hidden: _hidden,
      foreground: _foreground,
      myTurn:
          playerView.publicView.winnerPlayerId == null &&
          (playerView.publicView.isOpeningPlay ||
              playerView.publicView.currentTurnPlayerId == playerView.playerId),
      child: HandView(
        pendingMove: widget.isMultiplayer
            ? ref.read(sessionControllerProvider.notifier).pendingMove
            : null,
        connected:
            !widget.isMultiplayer ||
            ref.read(sessionControllerProvider).snapshot?.connected == true,
        playerView: playerView,
        playerNames: playerNames,
        onPlay: (cardIds, declaredRank) {
          onPlay(playerView.playerId, cardIds, declaredRank);
        },
        onPass: () => onPass(playerView.playerId),
        onChallenge: () => onChallenge(playerView.playerId),
      ),
    );
  }
}
