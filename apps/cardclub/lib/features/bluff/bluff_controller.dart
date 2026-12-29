import 'dart:math';

import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:shared_models/shared_models.dart';

/// Presentation/hosting mode for the Bluff session.
enum HostingMode {
  /// Mode 1: Host is authority + player; expandable Table (top) + Hand (bottom).
  mode1HostPlays,

  /// Mode 2: Dedicated full-screen Master Table (host is authority only).
  mode2DedicatedTable,

  /// Mode 3: Player device; primary Hand + compact status bar + expandable Table.
  mode3PlayerDevice,
}

/// State held by [BluffGameController].
///
/// The authoritative [BluffState] is kept private to this library so UI widgets
/// can only consume [publicView] and [viewFor].
class BluffControllerState {
  /// Creates an empty controller state.
  const BluffControllerState({
    this.hostingMode = HostingMode.mode1HostPlays,
    this.activeViewerId = '',
    this.matchNumber = 0,
    this.gameLog = const <String>[],
    this.errorMessage,
  }) : _engineState = null;

  const BluffControllerState._withEngine(
    this._engineState, {
    required this.hostingMode,
    required this.activeViewerId,
    required this.matchNumber,
    required this.gameLog,
    this.errorMessage,
  });

  final BluffState? _engineState;

  /// Selected hosting mode.
  final HostingMode hostingMode;

  /// Active player ID for the local hand view (dev-only seat switcher in Phase 3).
  final String activeViewerId;

  /// Monotonically incremented match number for offline local matches.
  final int matchNumber;

  /// Human-readable game log entries (newest first).
  final List<String> gameLog;

  /// Latest action error message, if any.
  final String? errorMessage;

  /// Whether a game is currently active.
  bool get hasGame => _engineState != null;

  /// Public table projection (`publicView()`).
  BluffPublicView? get publicView => _engineState?.publicView();

  /// Private player projection (`viewFor(playerId)`).
  BluffPlayerView? viewFor(String playerId) => _engineState?.viewFor(playerId);

  /// Returns a copy with updated fields.
  BluffControllerState copyWith({
    BluffState? engineState,
    HostingMode? hostingMode,
    String? activeViewerId,
    int? matchNumber,
    List<String>? gameLog,
    String? errorMessage,
    bool clearError = false,
  }) {
    return BluffControllerState._withEngine(
      engineState ?? _engineState,
      hostingMode: hostingMode ?? this.hostingMode,
      activeViewerId: activeViewerId ?? this.activeViewerId,
      matchNumber: matchNumber ?? this.matchNumber,
      gameLog: gameLog ?? this.gameLog,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Riverpod provider for [BluffGameController].
final bluffControllerProvider =
    NotifierProvider<BluffGameController, BluffControllerState>(
      BluffGameController.new,
    );

/// Bridges the pure-Dart [BluffEngine] to the Flutter UI via projections.
class BluffGameController extends Notifier<BluffControllerState> {
  final _clock = Stopwatch();
  int get elapsedMs => _clock.elapsedMilliseconds;
  @override
  BluffControllerState build() => const BluffControllerState();

  /// Starts a new Bluff game with [config] and [hostingMode].
  void startNewGame({
    required BluffConfig config,
    required HostingMode hostingMode,
    String? localViewerId,
    int? seed,
  }) {
    final rng = seed != null ? Random(seed) : Random();
    final engineState = BluffEngine.newGame(config, random: rng);
    startFromState(
      state: engineState,
      hostingMode: hostingMode,
      localViewerId: localViewerId,
    );
  }

  /// Initializes the controller from an existing [BluffState] (helpful for tests).
  void startFromState({
    required BluffState state,
    required HostingMode hostingMode,
    String? localViewerId,
  }) {
    this.state = BluffControllerState._withEngine(
      state,
      hostingMode: hostingMode,
      activeViewerId: localViewerId ?? state.playerIds.first,
      matchNumber: this.state.matchNumber + 1,
      gameLog: const <String>['Game started — any player may lead'],
    );
    _clock
      ..reset()
      ..start();
  }

  /// Switches the active local viewer (dev/test-only seat switcher).
  void setActiveViewer(String playerId) {
    final engine = state._engineState;
    if (engine == null || !engine.playerIds.contains(playerId)) return;
    state = state.copyWith(activeViewerId: playerId, clearError: true);
  }

  /// Clears any displayed action error.
  void clearError() {
    state = state.copyWith(clearError: true);
  }

  /// Dispatches [PlayCardsAction] to [BluffEngine.apply].
  void playCards({
    required String playerId,
    required List<String> cardIds,
    Rank? declaredRank,
  }) {
    _applyAction(
      PlayCardsAction(
        playerId: playerId,
        cardIds: cardIds,
        declaredRank: declaredRank,
      ),
    );
  }

  /// Dispatches [PassAction] to [BluffEngine.apply].
  void pass(String playerId) {
    _applyAction(PassAction(playerId: playerId));
  }

  /// Dispatches [ChallengeAction] to [BluffEngine.apply].
  void challenge(String playerId) {
    _applyAction(ChallengeAction(playerId: playerId));
  }

  void _applyAction(BluffAction action) {
    final current = state._engineState;
    if (current == null) return;

    try {
      final result = BluffEngine.apply(current, action);
      if (result.state.winnerPlayerId != null) _clock.stop();
      final newEntries = result.events
          .map(_formatEvent)
          .where((msg) => msg.isNotEmpty)
          .toList();
      final updatedLog = <String>[...newEntries.reversed, ...state.gameLog];
      state = state.copyWith(
        engineState: result.state,
        gameLog: updatedLog.take(30).toList(growable: false),
        clearError: true,
      );
    } on BluffInvalidActionException catch (e) {
      state = state.copyWith(errorMessage: e.message);
    }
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
