import 'dart:async';

import 'package:cardclub/features/lobby/display_name.dart';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/card_back.dart' show CardBackTheme;
import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/bluff/card_flight_overlay.dart';
import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/bluff/latency_diagnostics_screen.dart';
import 'package:cardclub/features/bluff/match_results.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/hand_privacy.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/game_catalog.dart';
import 'package:cardclub/features/lobby/game_library_screen.dart';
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
    latencyDiagnostics.setInActiveGameplay(true);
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
    latencyDiagnostics.setInActiveGameplay(false);
    _tableFraction.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final _tableFraction = ValueNotifier<double>(0.32);
  bool? _showBotTools;
  bool _mode1TableCollapsed = false;
  bool _mode1Switchable = false;
  bool _mode1ShowingHand = false;
  LobbySnapshot? _cachedLobby;
  Map<String, String> _cachedPlayerNames = const <String, String>{};
  String? _cachedBotHumanId;
  String _cachedBotDisplayName = '';
  Map<String, String> _cachedBotNames = const <String, String>{};

  Map<String, String> _multiplayerNames(LobbySnapshot? lobby) {
    if (identical(lobby, _cachedLobby)) return _cachedPlayerNames;
    _cachedLobby = lobby;
    if (lobby == null) {
      return _cachedPlayerNames = const <String, String>{};
    }
    return _cachedPlayerNames = Map<String, String>.unmodifiable(
      <String, String>{
        for (final p in lobby.players)
          p.playerId: p.isHost ? '${p.name} (Host)' : p.name,
      },
    );
  }

  Map<String, String> _botNames(String? humanId) {
    final name = displayName.value;
    if (humanId == _cachedBotHumanId && name == _cachedBotDisplayName) {
      return _cachedBotNames;
    }
    _cachedBotHumanId = humanId;
    _cachedBotDisplayName = name;
    if (name.isEmpty || humanId == null) {
      return _cachedBotNames = const <String, String>{};
    }
    return _cachedBotNames = Map<String, String>.unmodifiable(<String, String>{
      humanId: name,
    });
  }

  bool _showDevSeatSwitcher = false;
  bool _leavingSession = false;
  bool _returningToLobby = false;
  int? _activeMatchNumber;
  final GlobalKey<CardFlightOverlayState> _flightOverlayKey =
      GlobalKey<CardFlightOverlayState>();

  Future<void> _leaveSession() async {
    if (_leavingSession) return;
    _leavingSession = true;
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _confirmEndRoom() async {
    if (_leavingSession) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121212),
        title: const Text('End Room?'),
        content: const Text(
          'All connected players will be disconnected and returned to the home screen.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFF87171),
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('End Room'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _leavingSession) return;
    _leavingSession = true;
    await ref.read(sessionControllerProvider.notifier).endRoom();
    if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _handleMultiplayerBack() async {
    if (_leavingSession || _returningToLobby) return;
    final isHost = ref.read(sessionControllerProvider).isHost;
    if (isHost) {
      await _confirmEndRoom();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121212),
        title: const Text('Leave Room?'),
        content: const Text('You will disconnect from the current room.'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Stay'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _leaveSession();
    }
  }

  void _hostChangeSettings() {
    if (_returningToLobby || _leavingSession) return;
    _returningToLobby = true;
    ref.read(sessionControllerProvider.notifier).returnToLobby();
    unawaited(
      Navigator.of(context).pushReplacement(
        BluffRoute(
          builder: (_) => const CreateBluffGameScreen(isMultiplayer: true),
        ),
      ),
    );
  }

  void _hostChooseAnotherGame() {
    if (_returningToLobby || _leavingSession) return;
    _returningToLobby = true;
    ref.read(sessionControllerProvider.notifier).returnToLobby();
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const GameLibraryScreen(
            entryContext: GameLibraryContext.multiplayer,
          ),
        ),
      ),
    );
  }

  Future<void> _handleGuestRoomClosed(String? message) async {
    if (_leavingSession) return;
    _leavingSession = true;
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(message ?? 'Host ended the room.')),
    );
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isMultiplayer) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_handleMultiplayerBack());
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
    final botState = ref.watch(
      botMatchProvider.select(
        (b) => (
          publicView: b.publicView,
          humanView: b.humanView,
          gameLog: b.gameLog,
          spectator: b.spectator,
          hasGame: b.hasGame,
          humanPlayerId: b.humanPlayerId,
          matchNumber: b.matchNumber,
          errorMessage: b.errorMessage,
          speed: b.speed,
        ),
      ),
    );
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
        sessionId: 'bot',
        matchNumber: botState.matchNumber,
        durationMs: botRunner.finalDurationMs,
        rematch: botRunner.finalDurationMs == null ? null : botRunner.rematch,
        gameLog: botState.gameLog,
        playerNames: _botNames(botState.humanPlayerId),
        connected: true,
        fastBotSpeed: botState.speed == BotSpeed.fast,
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
            ? Consumer(
                builder: (_, ref, _) => _buildBotFastTestBar(
                  ref.watch(botMatchProvider),
                  botRunner,
                ),
              )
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
    final session = ref.watch(
      sessionControllerProvider.select(
        (s) => (
          isHost: s.isHost,
          localError: s.localError,
          reconnectPhase: s.reconnectPhase,
          connected: s.snapshot?.connected ?? false,
          gameStarted: s.snapshot?.gameStarted ?? false,
          roomClosed: s.snapshot?.roomClosed ?? false,
          matchNumber: s.snapshot?.matchNumber,
          publicView: s.snapshot?.publicView,
          privateView: s.snapshot?.privateView,
          gameLog: s.snapshot?.gameLog ?? const <String>[],
          lobby: s.snapshot?.lobby,
          config: s.snapshot?.config,
          errorMessage: s.snapshot?.errorMessage,
        ),
      ),
    );
    final sessionCtrl = ref.read(sessionControllerProvider.notifier);
    final publicView = session.publicView;

    if (!session.isHost && session.roomClosed && !_leavingSession) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_leavingSession) {
          unawaited(_handleGuestRoomClosed(session.errorMessage));
        }
      });
    } else if (!session.isHost &&
        !session.gameStarted &&
        publicView == null &&
        !session.roomClosed &&
        !_returningToLobby &&
        !_leavingSession) {
      _returningToLobby = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }

    if (publicView == null) {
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

    final hostPlays = session.config?.hostPlays ?? true;
    final HostingMode mode;
    if (session.isHost && hostPlays) {
      mode = HostingMode.mode1HostPlays;
    } else if (session.isHost || session.privateView == null) {
      // A returning player may have missed the deal for this rematch.
      // Show only the public table until the authority deals them in.
      mode = HostingMode.mode2DedicatedTable;
    } else {
      mode = HostingMode.mode3PlayerDevice;
    }

    final playerNames = _multiplayerNames(session.lobby);

    final errorMsg = session.localError ?? session.errorMessage;
    if (latencyDiagnostics.enabled) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => latencyDiagnostics.markUiPostFrame(),
      );
    }

    _activeMatchNumber = session.matchNumber;
    final hostName = session.lobby?.players
        .where((p) => p.isHost)
        .firstOrNull
        ?.name;
    final eligibleCount =
        session.lobby?.eligiblePlayers(hostPlays: hostPlays).length ?? 0;

    return _buildScaffold(
      mode: mode,
      publicView: publicView,
      playerView: session.privateView,
      durationMs: publicView.durationMs,
      isHost: session.isHost,
      hostName: hostName,
      eligiblePlayerCount: eligibleCount,
      sessionId: session.lobby?.sessionId ?? 'multiplayer',
      matchNumber: session.matchNumber ?? 1,
      rematch:
          session.isHost &&
              session.connected &&
              session.config != null &&
              eligibleCount >= 2
          ? () => sessionCtrl.startGame(session.config!)
          : null,
      onChangeSettings: session.isHost ? _hostChangeSettings : null,
      onChooseAnotherGame: session.isHost ? _hostChooseAnotherGame : null,
      onEndRoom: session.isHost ? () => unawaited(_confirmEndRoom()) : null,
      gameLog: session.gameLog,
      playerNames: playerNames,
      connected: session.connected,
      reconnectPhase: session.reconnectPhase,
      lockedCardBackDesign: CardBackTheme.indexForId(
        session.config?.cardBackId,
      ),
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
      sessionId: 'local_dev',
      matchNumber: controllerState.matchNumber,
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
    bool isHost = false,
    String? hostName,
    int eligiblePlayerCount = 2,
    String sessionId = 'local',
    int matchNumber = 1,
    VoidCallback? onChangeSettings,
    VoidCallback? onChooseAnotherGame,
    VoidCallback? onEndRoom,
    required HostingMode mode,
    required BluffPublicView publicView,
    required BluffPlayerView? playerView,
    required List<String> gameLog,
    required Map<String, String> playerNames,
    required bool connected,
    ReconnectPhase reconnectPhase = ReconnectPhase.idle,
    bool fastBotSpeed = false,
    int? lockedCardBackDesign,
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
      foreground: _foreground && connected,
      bots: widget.isBotMode,
      spectator: spectator,
      fast: fastBotSpeed,
      lockedCardBackDesign: lockedCardBackDesign,
      localPlayerId: playerView?.playerId,
      sessionId: sessionId,
      matchNumber: matchNumber,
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
            if (widget.isMultiplayer || widget.isBotMode)
              IconButton(
                tooltip: 'Latency diagnostics',
                icon: const Icon(Icons.speed),
                onPressed: () {
                  unawaited(
                    Navigator.of(context).push(
                      BluffRoute(
                        builder: (_) => LatencyDiagnosticsScreen(
                          roleOverride: widget.isBotMode
                              ? 'Offline Bots'
                              : null,
                          playerCountOverride: widget.isBotMode
                              ? publicView.playerIds.length
                              : null,
                        ),
                      ),
                    ),
                  );
                },
              ),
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
                    ? () {
                        setState(() => _hidden = !_hidden);
                        if (_hidden) _flightOverlayKey.currentState?.cancel();
                      }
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
                    if (reconnectPhase ==
                        ReconnectPhase.reconnecting) ...<Widget>[
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.amberAccent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Reconnecting…',
                          style: TextStyle(
                            color: Colors.amberAccent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onLeaveOrNewGame,
                        child: const Text(
                          'Leave',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ),
                    ] else ...<Widget>[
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
                          'Retry',
                          style: TextStyle(color: kCardClubGreen, fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: onLeaveOrNewGame,
                        child: const Text(
                          'Leave',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                      ),
                    ],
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
                isHost: isHost,
                hostName: hostName,
                eligiblePlayerCount: eligiblePlayerCount,
                onChangeSettings: onChangeSettings,
                onChooseAnotherGame: onChooseAnotherGame,
                onEndRoom: onEndRoom,
                child: LayoutBuilder(
                  builder: (context, constraints) => Builder(
                    builder: (overlayCtx) {
                      final animCfg = ref.watch(animationLabProvider);
                      return CardFlightOverlay(
                        key: _flightOverlayKey,
                        playIdentity: (
                          sessionId,
                          matchNumber,
                          playerView?.playerId,
                        ),
                        suppressed: _hidden || !connected || fastBotSpeed,
                        config: animCfg,
                        onFirstCardLanded: () =>
                            GameFeedback.playLanded(overlayCtx),
                        child: switch (mode) {
                          HostingMode.mode2DedicatedTable => MasterTableView(
                            publicView: publicView,
                            gameLog: gameLog,
                            playerNames: playerNames,
                            compact: false,
                            placementConfig: animCfg,
                            onRemotePlayLanded: () =>
                                GameFeedback.playLanded(overlayCtx),
                          ),
                          HostingMode.mode3PlayerDevice ||
                          HostingMode.mode1HostPlays =>
                            playerView == null
                                ? MasterTableView(
                                    publicView: publicView,
                                    gameLog: gameLog,
                                    playerNames: playerNames,
                                    placementConfig: animCfg,
                                    onRemotePlayLanded: () =>
                                        GameFeedback.playLanded(overlayCtx),
                                  )
                                : _buildMode1HostPlaysLayout(
                                    overlayCtx: overlayCtx,
                                    publicView: publicView,
                                    playerView: playerView,
                                    gameLog: gameLog,
                                    playerNames: playerNames,
                                    constraints: constraints,
                                    onPlay: onPlay,
                                    onPass: onPass,
                                    onChallenge: onChallenge,
                                  ),
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMode1HostPlaysLayout({
    required BuildContext overlayCtx,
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
                    localPlayerId: playerView.playerId,
                    compact: false,
                    placementConfig: ref.watch(animationLabProvider),
                    onRemotePlayLanded: () =>
                        GameFeedback.playLanded(overlayCtx),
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
                localPlayerId: playerView.playerId,
                compact: false,
                placementConfig: ref.watch(animationLabProvider),
                onRemotePlayLanded: () => GameFeedback.playLanded(overlayCtx),
                showTurn: _hidden,
                showChallengeBanner:
                    !(playerView.lastChallengeReveal != null &&
                        publicView.pileCount == 0),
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
      localPlayerId: playerView.playerId,
      compact: compact,
      placementConfig: ref.watch(animationLabProvider),
      onRemotePlayLanded: () => GameFeedback.playLanded(overlayCtx),
      showTurn: _hidden,
      showChallengeBanner:
          !(playerView.lastChallengeReveal != null &&
              publicView.pileCount == 0),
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
            _buildMode1Handle(
              totalHeight,
              publicView,
              playerNames: playerNames,
              localPlayerId: playerView.playerId,
            ),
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

  Widget _buildMode1Handle(
    double totalHeight,
    BluffPublicView publicView, {
    required Map<String, String> playerNames,
    required String localPlayerId,
  }) {
    final declared = publicView.declaredRank;
    final lastId = publicView.lastPlayedByPlayerId;
    final actor = lastId == null
        ? null
        : lastId == localPlayerId
        ? 'You'
        : (playerNames[lastId] ?? lastId);
    final summary =
        (publicView.pileCount > 0 &&
            declared != null &&
            actor != null &&
            publicView.lastPlayCount > 0)
        ? 'Pile: ${publicView.pileCount} • $actor: ${publicView.lastPlayCount} × ${rankShortLabel(declared)}'
        : 'Pile: ${publicView.pileCount} • Opening play';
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
    final resolvedMatchNumber = widget.isMultiplayer
        ? (_activeMatchNumber ?? 1)
        : (widget.isBotMode
              ? ref.read(botMatchProvider).matchNumber
              : ref.read(bluffControllerProvider).matchNumber);
    return HandPrivacy(
      key: ValueKey(playerView.playerId),
      hidden: _hidden,
      foreground: _foreground,
      myTurn:
          playerView.publicView.winnerPlayerId == null &&
          (playerView.publicView.isOpeningPlay ||
              playerView.publicView.currentTurnPlayerId == playerView.playerId),
      child: HandView(
        key: ValueKey('hand_match_$resolvedMatchNumber'),
        sessionId: widget.isMultiplayer
            ? (ref.read(sessionControllerProvider).snapshot?.sessionId ??
                  'multiplayer')
            : (widget.isBotMode ? 'bot' : 'local_dev'),
        matchNumber: resolvedMatchNumber,
        pendingMove: widget.isMultiplayer
            ? ref.read(sessionControllerProvider.notifier).pendingMove
            : null,
        connected:
            !widget.isMultiplayer ||
            ref.read(sessionControllerProvider).snapshot?.connected == true,
        showLatestClaim: _mode1Switchable && _mode1ShowingHand,
        playerView: playerView,
        playerNames: playerNames,
        handSettleMs: ref.watch(
          animationLabProvider.select((c) => c.handSettleMs),
        ),
        onPlay: (cardIds, declaredRank) {
          onPlay(playerView.playerId, cardIds, declaredRank);
        },
        onPass: () => onPass(playerView.playerId),
        onChallenge: () => onChallenge(playerView.playerId),
      ),
    );
  }
}
