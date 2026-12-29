import 'dart:async';
import 'dart:math';

import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:shared_models/shared_models.dart';

/// Bot turn pacing modes.
enum BotSpeed {
  /// Comfortable human-readable pacing (~1000 ms per bot turn).
  normal(Duration(milliseconds: 1000)),

  /// Fast Test Mode pacing (~150 ms per bot turn).
  fast(Duration(milliseconds: 150));

  const BotSpeed(this.delay);

  /// Delay before each scheduled bot turn.
  final Duration delay;
}

/// Deterministic debug scenarios for Fast Test Mode (dev-only).
enum BotDebugScenario {
  bluffChallenge,
  truthfulChallenge,
  largePile,
  consecutivePasses,
  finalCardWindow,
  winnerDeclared,
  allRanks,
  collectThirty,
}

/// Immutable state exposed by [BotMatchRunner].
///
/// The authoritative [_engineState] is private so UI widgets can only consume
/// [publicView] and [humanView].
class BotMatchState {
  /// Creates an empty bot match state.
  const BotMatchState({
    this.humanPlayerId = 'You',
    this.speed = BotSpeed.normal,
    this.seed = 42,
    this.deckCount = 1,
    this.matchNumber = 0,
    this.paused = false,
    this.animationBusy = false,
    this.gameLog = const <String>[],
    this.errorMessage,
  }) : _engineState = null,
       _lastConfig = null;

  const BotMatchState._withEngine(
    this._engineState, {
    required this._lastConfig,
    required this.humanPlayerId,
    required this.speed,
    required this.seed,
    required this.deckCount,
    required this.matchNumber,
    required this.paused,
    required this.animationBusy,
    required this.gameLog,
    this.errorMessage,
  });

  final BluffState? _engineState;
  final BluffConfig? _lastConfig;

  /// Human player's seat ID.
  final String? humanPlayerId;
  bool get spectator => humanPlayerId == null;

  /// Current bot turn speed.
  final BotSpeed speed;

  /// Seed used to initialize the current match.
  final int seed;

  /// Number of decks in the current match.
  final int deckCount;

  /// Monotonically incremented match number for offline bot matches.
  final int matchNumber;

  /// Whether automatic bot turns are paused.
  final bool paused;

  /// Hook for future animation coordination; pauses bot scheduling while true.
  final bool animationBusy;

  /// Human-readable game log (newest first).
  final List<String> gameLog;

  /// Latest action error, if any.
  final String? errorMessage;

  /// Whether a bot match is active.
  bool get hasGame => _engineState != null;

  /// Public table projection (`publicView()`).
  BluffPublicView? get publicView => _engineState?.publicView();

  /// Human player's private projection (`viewFor(humanPlayerId)`).
  BluffPlayerView? get humanView =>
      spectator ? null : _engineState?.viewFor(humanPlayerId!);

  /// Whether it is currently the human player's turn to act.
  bool get isHumanTurn {
    final s = _engineState;
    if (spectator || s == null || s.winnerPlayerId != null) return false;
    return s.isOpeningPlay || s.currentTurnPlayerId == humanPlayerId;
  }

  /// Returns a copy with updated fields.
  BotMatchState copyWith({
    BluffState? engineState,
    BluffConfig? lastConfig,
    String? humanPlayerId,
    BotSpeed? speed,
    int? seed,
    int? deckCount,
    int? matchNumber,
    bool? paused,
    bool? animationBusy,
    List<String>? gameLog,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BotMatchState._withEngine(
      engineState ?? _engineState,
      lastConfig: lastConfig ?? _lastConfig,
      humanPlayerId: humanPlayerId ?? this.humanPlayerId,
      speed: speed ?? this.speed,
      seed: seed ?? this.seed,
      deckCount: deckCount ?? this.deckCount,
      matchNumber: matchNumber ?? this.matchNumber,
      paused: paused ?? this.paused,
      animationBusy: animationBusy ?? this.animationBusy,
      gameLog: gameLog ?? this.gameLog,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Riverpod provider for [BotMatchRunner].
final botMatchProvider = NotifierProvider<BotMatchRunner, BotMatchState>(
  BotMatchRunner.new,
);

/// Dedicated runner managing offline bot scheduling, generation-guarded
/// timers, and deterministic Fast Test Mode scenarios.
class BotMatchRunner extends Notifier<BotMatchState> {
  static const List<String> _defaultBotNames = <String>[
    'Bot Alex',
    'Bot Sam',
    'Bot Max',
    'Bot Leo',
    'Bot Nina',
    'Bot Kai',
    'Bot Zara',
  ];

  BotDifficulty _difficulty = BotDifficulty.normal;
  final _history = <String, double>{};
  int _turn = 0;
  BotDebugScenario? _scenario;
  final _clock = Stopwatch();
  int? get finalDurationMs =>
      _scenario == null && state.publicView?.winnerPlayerId != null
      ? _clock.elapsedMilliseconds
      : null;
  Timer? _botTimer;
  int _generation = 0;
  late Random _botRandom;

  /// Builds player IDs (`You`, `Bot Alex`, ...) for [totalPlayers] (`>= 2`).
  static List<String> buildPlayerNames(
    int totalPlayers, {
    bool spectator = false,
  }) {
    final count = totalPlayers < 2 ? 2 : totalPlayers;
    return List<String>.generate(count, (i) {
      if (!spectator && i == 0) return 'You';
      final botIndex = spectator ? i : i - 1;
      if (botIndex < _defaultBotNames.length) {
        return _defaultBotNames[botIndex];
      }
      return 'Bot ${botIndex + 1}';
    }, growable: false);
  }

  @override
  BotMatchState build() {
    _botRandom = Random(42);
    ref.onDispose(_cancelTimerAndBumpGeneration);
    return const BotMatchState();
  }

  int _offlineMatchSeq = 0;

  void _cancelTimerAndBumpGeneration() {
    _generation++;
    _botTimer?.cancel();
    _botTimer = null;
  }

  /// Starts a new offline bot match.
  void startMatch({
    required BluffConfig config,
    required BotSpeed speed,
    required int seed,
    BotDifficulty difficulty = BotDifficulty.normal,
    bool spectator = false,
    bool startPaused = false,
  }) {
    _cancelTimerAndBumpGeneration();
    latencyDiagnostics.onRenderSessionContext('offline:${++_offlineMatchSeq}');
    _botRandom = Random(seed);
    _scenario = null;
    _difficulty = difficulty;
    _history.clear();
    _turn = 0;
    final engineState = BluffEngine.newGame(config, random: Random(seed));
    _clock
      ..reset()
      ..stop();
    if (!startPaused) _clock.start();
    state = BotMatchState._withEngine(
      engineState,
      lastConfig: config,
      humanPlayerId: spectator ? null : config.playerIds.first,
      speed: speed,
      seed: seed,
      deckCount: config.deckCount,
      matchNumber: state.matchNumber + 1,
      paused: startPaused,
      animationBusy: false,
      gameLog: spectator
          ? const ['Spectating • all seats controlled by bots']
          : const ['Bot match started — you may lead first'],
    );
    _scheduleNextBotIfNeeded();
  }

  /// Restarts the current match using the exact same initial [seed] & config.
  void restartSameSeed() {
    final scenario = _scenario;
    if (scenario != null && state.hasGame) {
      loadDebugScenario(scenario);
      return;
    }
    final cfg = state._lastConfig;
    if (cfg == null) return;
    startMatch(
      config: cfg,
      speed: state.speed,
      seed: state.seed,
      difficulty: _difficulty,
      spectator: state.spectator,
      startPaused: state.paused,
    );
  }

  /// Fresh deal with the same seats, difficulty, pacing and spectator role.
  void rematch() {
    final config = state._lastConfig;
    if (config == null || state.publicView?.winnerPlayerId == null) return;
    startMatch(
      config: config,
      speed: state.speed,
      seed: state.seed + 1,
      difficulty: _difficulty,
      spectator: state.spectator,
    );
  }

  /// Stops the match and cancels any pending bot timer.
  void stopMatch() {
    _cancelTimerAndBumpGeneration();
    state = const BotMatchState();
  }

  /// Pauses automatic bot execution.
  void pause() {
    _clock.stop();
    _botTimer?.cancel();
    _botTimer = null;
    state = state.copyWith(paused: true);
  }

  /// Resumes automatic bot execution and schedules the next bot turn if active.
  void resume() {
    if (state.publicView?.winnerPlayerId == null) _clock.start();
    state = state.copyWith(paused: false);
    _scheduleNextBotIfNeeded();
  }

  /// Updates bot speed (`normal` / `fast`).
  void setSpeed(BotSpeed speed) {
    state = state.copyWith(speed: speed);
    if (!state.paused) {
      _botTimer?.cancel();
      _botTimer = null;
      _scheduleNextBotIfNeeded();
    }
  }

  /// Coordinates future animations so bots never act mid-animation.
  void setAnimationBusy(bool busy) {
    state = state.copyWith(animationBusy: busy);
    if (busy) {
      _botTimer?.cancel();
      _botTimer = null;
    } else {
      _scheduleNextBotIfNeeded();
    }
  }

  /// Manually advances exactly one bot turn (for Fast Test Mode stepping).
  void stepOneBotTurn() {
    if (state.isHumanTurn || !state.hasGame) return;
    if (state.animationBusy || state.publicView?.winnerPlayerId != null) return;
    if (!state.paused) pause();
    _botTimer?.cancel();
    _botTimer = null;
    _executeBotTurn(expectedGeneration: _generation, ignorePause: true);
  }

  /// Human player dispatches Play.
  void humanPlay(List<String> cardIds, Rank? declaredRank) {
    if (state.spectator) return;
    _applyAndAdvance(
      PlayCardsAction(
        playerId: state.humanPlayerId!,
        cardIds: cardIds,
        declaredRank: declaredRank,
      ),
    );
  }

  /// Human player dispatches Pass.
  void humanPass() {
    if (state.spectator) return;
    _applyAndAdvance(PassAction(playerId: state.humanPlayerId!));
  }

  /// Human player dispatches Challenge.
  void humanChallenge() {
    if (state.spectator) return;
    _applyAndAdvance(ChallengeAction(playerId: state.humanPlayerId!));
  }

  /// Clears displayed error message.
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// Loads a deterministic [BotDebugScenario] using valid [BluffEngine] states.
  void loadDebugScenario(BotDebugScenario scenario) {
    _scenario = scenario;
    _cancelTimerAndBumpGeneration();
    _botRandom = Random(777);
    _difficulty = BotDifficulty.normal;
    _history.clear();
    _turn = 0;

    PlayingCard c(String id, Suit s, Rank r) =>
        PlayingCard(cardId: id, suit: s, rank: r);

    var s = BluffEngine.fromHands(
      playerIds: const <String>['You', 'Bot Alex', 'Bot Sam', 'Bot Max'],
      direction: TurnDirection.clockwise,
      hands: <String, List<PlayingCard>>{
        'You': <PlayingCard>[
          c('y1', Suit.spades, Rank.ace),
          c('y2', Suit.hearts, Rank.king),
          c('y3', Suit.clubs, Rank.five),
        ],
        'Bot Alex': <PlayingCard>[
          c('a1', Suit.diamonds, Rank.two),
          c('a2', Suit.clubs, Rank.three),
          c('a3', Suit.spades, Rank.four),
        ],
        'Bot Sam': <PlayingCard>[
          c('s1', Suit.hearts, Rank.ace),
          c('s2', Suit.spades, Rank.queen),
          c('s3', Suit.diamonds, Rank.six),
        ],
        'Bot Max': <PlayingCard>[
          c('m1', Suit.clubs, Rank.ace),
          c('m2', Suit.diamonds, Rank.seven),
          c('m3', Suit.hearts, Rank.eight),
        ],
      },
    );

    final log = <String>[];
    switch (scenario) {
      case BotDebugScenario.allRanks:
      case BotDebugScenario.collectThirty:
        final deck = [
          for (final suit in Suit.values)
            for (final rank in Rank.values)
              c('${suit.name}_${rank.name}', suit, rank),
        ];
        s = BluffEngine.fromHands(
          playerIds: const ['You', 'Bot Alex', 'Bot Sam'],
          direction: TurnDirection.clockwise,
          hands: {
            'You': deck.take(13).toList(),
            'Bot Alex': deck.sublist(13, 43),
            'Bot Sam': deck.sublist(43),
          },
        );
        if (scenario == BotDebugScenario.allRanks) {
          log.add('All ranks • test scrolling and hiding your hand');
        } else {
          // Only the last play is challenged. Make it a truthful singleton.
          s = BluffEngine.apply(
            s,
            PlayCardsAction(
              playerId: 'Bot Alex',
              cardIds: deck.sublist(13, 42).map((c) => c.cardId).toList(),
              declaredRank: deck[44].rank,
            ),
          ).state;
          s = BluffEngine.apply(
            s,
            PlayCardsAction(
              playerId: 'Bot Sam',
              cardIds: [deck[44].cardId],
              declaredRank: deck[44].rank,
            ),
          ).state;
          log.add('Challenge to collect 30 cards and test grouped highlights');
        }
      case BotDebugScenario.bluffChallenge:
        // Bot Alex bluffs 2 as Ace; You can Challenge on your turn!
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Alex',
            cardIds: <String>['a1'],
            declaredRank: Rank.ace,
          ),
        ).state;
        s = BluffEngine.apply(s, const PassAction(playerId: 'Bot Sam')).state;
        s = BluffEngine.apply(s, const PassAction(playerId: 'Bot Max')).state;
        log.add('Scenario: Bot Alex bluffed Ace — tap Challenge!');
      case BotDebugScenario.truthfulChallenge:
        // Bot Sam plays Ace truthfully; You can Challenge on your turn!
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Sam',
            cardIds: <String>['s1'],
            declaredRank: Rank.ace,
          ),
        ).state;
        s = BluffEngine.apply(s, const PassAction(playerId: 'Bot Max')).state;
        log.add('Scenario: Bot Sam played Ace truthfully — tap Challenge!');
      case BotDebugScenario.largePile:
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Alex',
            cardIds: <String>['a1', 'a2'],
            declaredRank: Rank.ace,
          ),
        ).state;
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Sam',
            cardIds: <String>['s1', 's2'],
            declaredRank: Rank.ace,
          ),
        ).state;
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Max',
            cardIds: <String>['m1', 'm2'],
            declaredRank: Rank.ace,
          ),
        ).state;
        log.add('Scenario: 6-card pile accumulated — your turn!');
      case BotDebugScenario.consecutivePasses:
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Alex',
            cardIds: <String>['a1'],
            declaredRank: Rank.two,
          ),
        ).state;
        s = BluffEngine.apply(s, const PassAction(playerId: 'Bot Sam')).state;
        s = BluffEngine.apply(s, const PassAction(playerId: 'Bot Max')).state;
        log.add('Scenario: 2 passes — Pass now so Bot Alex gets final pass!');
      case BotDebugScenario.finalCardWindow:
        s = BluffEngine.fromHands(
          playerIds: const <String>['You', 'Bot Alex', 'Bot Sam'],
          direction: TurnDirection.clockwise,
          hands: <String, List<PlayingCard>>{
            'You': <PlayingCard>[c('y1', Suit.spades, Rank.ace)],
            'Bot Alex': <PlayingCard>[
              c('a1', Suit.diamonds, Rank.king),
              c('a2', Suit.clubs, Rank.four),
            ],
            'Bot Sam': <PlayingCard>[c('s1', Suit.hearts, Rank.seven)],
          },
        );
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'Bot Sam',
            cardIds: <String>['s1'],
            declaredRank: Rank.seven,
          ),
        ).state;
        log.add('Scenario: Bot Sam played final card — Challenge or Pass!');
      case BotDebugScenario.winnerDeclared:
        s = BluffEngine.fromHands(
          playerIds: const <String>['You', 'Bot Alex', 'Bot Sam'],
          direction: TurnDirection.clockwise,
          hands: <String, List<PlayingCard>>{
            'You': <PlayingCard>[c('y1', Suit.spades, Rank.ace)],
            'Bot Alex': <PlayingCard>[c('a1', Suit.diamonds, Rank.king)],
            'Bot Sam': <PlayingCard>[c('s1', Suit.hearts, Rank.seven)],
          },
        );
        s = BluffEngine.apply(
          s,
          const PlayCardsAction(
            playerId: 'You',
            cardIds: <String>['y1'],
            declaredRank: Rank.ace,
          ),
        ).state;
        s = BluffEngine.apply(
          s,
          const ChallengeAction(playerId: 'Bot Alex'),
        ).state;
        log.add('Scenario: You won after truthful final play!');
    }

    state = BotMatchState._withEngine(
      s,
      lastConfig: null,
      humanPlayerId: 'You',
      speed: BotSpeed.fast,
      seed: 777,
      deckCount: 1,
      matchNumber: state.matchNumber + 1,
      paused: true,
      animationBusy: false,
      gameLog: log,
    );
  }

  void _applyAndAdvance(BluffAction action) {
    final current = state._engineState;
    if (current == null) return;

    try {
      final result = BluffEngine.apply(current, action);
      if (result.state.winnerPlayerId != null) _clock.stop();
      _turn++;
      if (action is ChallengeAction) {
        final summary = result.state.publicView().lastChallengeSummary!;
        final id = summary.challengedPlayerId;
        // Discount older public outcomes. Unchallenged plays reveal nothing.
        _history[id] =
            (_history[id] ?? 0) * .65 + (summary.wasBluff ? .35 : -.35);
      }
      final entries = result.events.map(_formatEvent).toList();
      final updatedLog = <String>[...entries.reversed, ...state.gameLog];
      state = state.copyWith(
        engineState: result.state,
        gameLog: updatedLog.take(30).toList(growable: false),
        clearError: true,
      );
      if (result.state.winnerPlayerId != null) {
        _botTimer?.cancel();
        _botTimer = null;
        return;
      }
      _scheduleNextBotIfNeeded();
    } on BluffInvalidActionException catch (e) {
      state = state.copyWith(errorMessage: e.message);
    }
  }

  String? _actor(BluffState current) => current.isOpeningPlay && state.spectator
      ? current.playerIds.first
      : current.currentTurnPlayerId;

  void _scheduleNextBotIfNeeded() {
    final current = state._engineState;
    if (current == null ||
        current.winnerPlayerId != null ||
        state.paused ||
        state.animationBusy) {
      return;
    }

    final actor = _actor(current);
    if (actor == null || actor == state.humanPlayerId) {
      return;
    }

    // Only one bot action can be scheduled at a time.
    _botTimer?.cancel();
    final expectedGen = _generation;
    final challenge = current.publicView().lastChallengeSummary;
    final delay = state.speed == BotSpeed.fast
        ? state.speed.delay
        : challenge != null
        ? CollectionMotion.totalTime(challenge.pileSizeCollected)
        : Duration(milliseconds: 750 + Random(state.seed + _turn).nextInt(601));
    _botTimer = Timer(delay, () {
      _executeBotTurn(expectedGeneration: expectedGen);
    });
  }

  void _executeBotTurn({
    required int expectedGeneration,
    bool ignorePause = false,
  }) {
    if (expectedGeneration != _generation) return;
    final current = state._engineState;
    if (current == null || current.winnerPlayerId != null) return;
    if (!ignorePause && (state.paused || state.animationBusy)) return;

    final actor = _actor(current);
    if (actor == null || actor == state.humanPlayerId) return;

    // Bot sees ONLY its own BluffPlayerView (never BluffState or other hands).
    final botView = current.viewFor(actor);
    final strategy = BalancedBluffBot(
      personality: BotPersonality.forSeat(
        botView.publicView.playerIds.indexOf(actor) - (state.spectator ? 0 : 1),
      ),
      difficulty: _difficulty,
    );
    final action = strategy.decide(
      botView,
      opponentHistory: _history,
      random: _botRandom,
      deckCount: state.deckCount,
    );
    _applyAndAdvance(action);
  }

  String _formatEvent(BluffEvent event) {
    return switch (event) {
      CardsPlayedEvent(:final playerId, :final count, :final declaredRank) =>
        '$playerId played $count card(s) — Declared: ${rankShortLabel(declaredRank)}',
      PlayerPassedEvent(:final playerId) => '$playerId passed',
      PileDiscardedEvent(:final discardedCount, :final nextStarterPlayerId) =>
        'Pile ($discardedCount) discarded — $nextStarterPlayerId starts next round',
      ChallengeResolvedEvent(
        :final challengerId,
        :final challengedPlayerId,
        :final wasBluff,
        :final pileSizeCollected,
      ) =>
        wasBluff
            ? '$challengerId caught $challengedPlayerId bluffing! ($challengedPlayerId took $pileSizeCollected)'
            : '$challengerId challenged $challengedPlayerId — truthful! ($challengerId took $pileSizeCollected)',
      GameWonEvent(:final winnerPlayerId) => '$winnerPlayerId wins the game!',
    };
  }
}
