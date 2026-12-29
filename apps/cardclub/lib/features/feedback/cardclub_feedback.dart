import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_models/shared_models.dart';

/// Game-agnostic physical card and room feedback cues.
enum FeedbackCue {
  deal,
  cardPick,
  cardDeselect,
  cardSlide,
  play,
  playMulti,
  pass,
  challenge,
  reveal,
  collect,
  turnStart,
  win,
  loss,
  lobbyJoin,
  lobbyDisconnect,
}

/// Supported haptic feedback patterns.
enum HapticPattern { none, selection, light, medium, heavy, doublePulse }

/// Optional observer hook for future Voice Dealer integration.
typedef VoiceDealerObserver = void Function(
  FeedbackCue cue, {
  String? sessionId,
  int? matchNumber,
  int? stateVersion,
});

/// Reactive user preferences for CardClub audio, haptics, and bot reactions.
@immutable
class FeedbackPreferences {
  const FeedbackPreferences({
    this.sounds = true,
    this.haptics = true,
    this.botReactions = true,
    this.loaded = false,
  });

  final bool sounds;
  final bool haptics;
  final bool botReactions;
  final bool loaded;

  FeedbackPreferences copyWith({
    bool? sounds,
    bool? haptics,
    bool? botReactions,
    bool? loaded,
  }) {
    return FeedbackPreferences(
      sounds: sounds ?? this.sounds,
      haptics: haptics ?? this.haptics,
      botReactions: botReactions ?? this.botReactions,
      loaded: loaded ?? this.loaded,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FeedbackPreferences &&
          sounds == other.sounds &&
          haptics == other.haptics &&
          botReactions == other.botReactions &&
          loaded == other.loaded;

  @override
  int get hashCode => Object.hash(sounds, haptics, botReactions, loaded);
}

/// Shared Riverpod provider for [CardClubFeedbackService].
final cardClubFeedbackProvider =
    NotifierProvider<CardClubFeedbackService, FeedbackPreferences>(
      CardClubFeedbackService.new,
    );

/// Lightweight, game-agnostic audio and haptic feedback coordinator.
class CardClubFeedbackService extends Notifier<FeedbackPreferences> {
  static const MethodChannel _channel = MethodChannel('cardclub/feedback');
  static const int maxDedupeEntries = 64;

  /// Maps cues to bundled native SoundPool clip names.
  ///
  /// Unmapped cues silently no-op until their audio assets are added.
  static const Map<FeedbackCue, String> _clipNames = <FeedbackCue, String>{
    FeedbackCue.deal: 'deal',
    FeedbackCue.cardPick: 'card_pick',
    FeedbackCue.cardDeselect: 'card_deselect',
    FeedbackCue.cardSlide: 'card_slide',
    FeedbackCue.play: 'play',
    FeedbackCue.playMulti: 'play_multi',
    FeedbackCue.pass: 'pass',
    FeedbackCue.challenge: 'challenge',
    FeedbackCue.reveal: 'reveal',
    FeedbackCue.collect: 'collect',
    FeedbackCue.turnStart: 'turn_start',
    FeedbackCue.win: 'win',
    FeedbackCue.loss: 'loss',
    FeedbackCue.lobbyJoin: 'lobby_join',
    FeedbackCue.lobbyDisconnect: 'lobby_disconnect',
  };

  final LinkedHashSet<String> _seenAuthoritative = LinkedHashSet<String>();
  final LinkedHashSet<String> _animatedDeals = LinkedHashSet<String>();
  final Map<FeedbackCue, Stopwatch> _cooldowns = <FeedbackCue, Stopwatch>{};
  final Set<Timer> _pendingTimers = <Timer>{};

  Future<void>? _loadFuture;
  VoiceDealerObserver? voiceDealerObserver;

  @override
  FeedbackPreferences build() {
    ref.onDispose(cancelPending);
    unawaited(Future<void>.microtask(ensureLoaded));
    return const FeedbackPreferences();
  }

  /// Loads persisted feedback toggles once from the native platform channel.
  Future<void> ensureLoaded() {
    if (state.loaded) return Future<void>.value();
    return _loadFuture ??= _loadFromPlatform();
  }

  Future<void> _loadFromPlatform() async {
    var sounds = true;
    var haptics = true;
    var botReactions = true;
    try {
      final saved = await _channel.invokeMethod<Object?>('read');
      if (saved is Map) {
        if (saved['Sounds'] is bool) sounds = saved['Sounds'] as bool;
        if (saved['Haptics'] is bool) haptics = saved['Haptics'] as bool;
        if (saved['Bot reactions'] is bool) {
          botReactions = saved['Bot reactions'] as bool;
        }
      }
    } on MissingPluginException {
      // Outside Android platform channel (unit/widget tests).
    } on PlatformException {
      // Keep defaults on channel failure.
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      sounds: sounds,
      haptics: haptics,
      botReactions: botReactions,
      loaded: true,
    );
  }

  /// Updates the `Sounds` preference and persists it without touching other keys.
  Future<void> setSounds(bool enabled) async {
    state = state.copyWith(sounds: enabled, loaded: true);
    if (!enabled) cancelPending();
    await _saveKeys(<String, Object>{'Sounds': enabled});
  }

  /// Updates the `Haptics` preference and persists it without touching other keys.
  Future<void> setHaptics(bool enabled) async {
    state = state.copyWith(haptics: enabled, loaded: true);
    if (!enabled) cancelPending();
    await _saveKeys(<String, Object>{'Haptics': enabled});
  }

  /// Updates the `Bot reactions` preference and persists it.
  Future<void> setBotReactions(bool enabled) async {
    state = state.copyWith(botReactions: enabled, loaded: true);
    await _saveKeys(<String, Object>{'Bot reactions': enabled});
  }

  Future<void> _saveKeys(Map<String, Object> values) async {
    try {
      await _channel.invokeMethod<Object?>('save', values);
    } on MissingPluginException {
      // Outside Android platform channel.
    } on PlatformException {
      // Ignore channel write failure.
    }
  }

  /// Emits an authoritative game/room feedback cue, deduplicated by
  /// `(sessionId, matchNumber, stateVersion, cue)`.
  ///
  /// Returns `true` if the cue was accepted (not a duplicate), `false` otherwise.
  bool emitAuthoritative({
    required FeedbackCue cue,
    required String sessionId,
    required int matchNumber,
    required int stateVersion,
    String? dedupeSuffix,
    bool foreground = true,
    bool suppressed = false,
    double volume = 0.7,
    double rate = 1.0,
    HapticPattern haptic = HapticPattern.none,
  }) {
    final key =
        '$sessionId|$matchNumber|$stateVersion|${cue.name}${dedupeSuffix ?? ''}';
    if (_seenAuthoritative.contains(key)) {
      return false;
    }
    _seenAuthoritative.add(key);
    while (_seenAuthoritative.length > maxDedupeEntries) {
      _seenAuthoritative.remove(_seenAuthoritative.first);
    }
    if (suppressed || !foreground) {
      return false;
    }
    _dispatch(
      cue: cue,
      volume: volume,
      rate: rate,
      haptic: haptic,
      sessionId: sessionId,
      matchNumber: matchNumber,
      stateVersion: stateVersion,
    );
    return true;
  }

  /// Emits a local UI interaction cue gated by [cooldown] (independent of
  /// authoritative state deduplication).
  bool emitLocal(
    FeedbackCue cue, {
    bool foreground = true,
    bool suppressed = false,
    Duration cooldown = const Duration(milliseconds: 45),
    double volume = 0.7,
    double rate = 1.0,
    bool playAudio = true,
    HapticPattern haptic = HapticPattern.selection,
  }) {
    if (suppressed || !foreground) return false;
    if (cooldown > Duration.zero) {
      final watch = _cooldowns.putIfAbsent(cue, Stopwatch.new);
      if (watch.isRunning && watch.elapsed < cooldown) {
        return false;
      }
      watch
        ..reset()
        ..start();
    }
    _dispatch(
      cue: cue,
      volume: volume,
      rate: rate,
      playAudio: playAudio,
      haptic: haptic,
    );
    return true;
  }

  /// Schedules a delayed authoritative cue that is cancelled automatically by
  /// [cancelPending] or provider disposal.
  void scheduleDelayed({
    required Duration delay,
    required FeedbackCue cue,
    required String sessionId,
    required int matchNumber,
    required int stateVersion,
    String? dedupeSuffix,
    bool foreground = true,
    bool suppressed = false,
    double volume = 0.7,
    double rate = 1.0,
    HapticPattern haptic = HapticPattern.none,
  }) {
    if (suppressed || !foreground) return;
    late final Timer timer;
    timer = Timer(delay, () {
      _pendingTimers.remove(timer);
      emitAuthoritative(
        cue: cue,
        sessionId: sessionId,
        matchNumber: matchNumber,
        stateVersion: stateVersion,
        dedupeSuffix: dedupeSuffix,
        foreground: foreground,
        suppressed: suppressed,
        volume: volume,
        rate: rate,
        haptic: haptic,
      );
    });
    _pendingTimers.add(timer);
  }

  /// Cancels any pending delayed audio or multi-pulse haptic timers.
  void cancelPending() {
    for (final timer in _pendingTimers) {
      timer.cancel();
    }
    _pendingTimers.clear();
  }

  /// Marks `(sessionId, matchNumber, playerId)` as having played its opening
  /// deal animation. Returns `true` only on the first call for that key.
  bool markDealAnimated({
    required String sessionId,
    required int matchNumber,
    required String playerId,
  }) {
    final key = '$sessionId|$matchNumber|$playerId';
    if (_animatedDeals.contains(key)) return false;
    _animatedDeals.add(key);
    while (_animatedDeals.length > 32) {
      _animatedDeals.remove(_animatedDeals.first);
    }
    return true;
  }

  /// Clears pending timers and optionally resets deduplication history.
  void resetSession({bool clearHistory = false}) {
    cancelPending();
    if (clearHistory) {
      _seenAuthoritative.clear();
    }
  }

  /// Emits deduplicated lobby join/disconnect cues for [prev] -> [next].
  void emitLobbyTransition(
    LobbySnapshot? prev,
    LobbySnapshot? next, {
    bool foreground = true,
  }) {
    if (prev == null ||
        next == null ||
        prev.sessionId != next.sessionId ||
        next.version <= prev.version) {
      return;
    }
    final prevConnected = <String, bool>{
      for (final p in prev.players) p.playerId: p.connected,
    };
    final joined = next.players.any(
      (p) => !prevConnected.containsKey(p.playerId) && p.connected,
    );
    final disconnected = prev.players.any((p) {
      if (!p.connected) return false;
      final match = next.players.where((n) => n.playerId == p.playerId);
      return match.isEmpty || !match.first.connected;
    });
    if (joined) {
      emitAuthoritative(
        cue: FeedbackCue.lobbyJoin,
        sessionId: next.sessionId,
        matchNumber: 0,
        stateVersion: next.version,
        foreground: foreground,
        volume: 0.55,
        haptic: HapticPattern.light,
      );
    }
    if (disconnected) {
      emitAuthoritative(
        cue: FeedbackCue.lobbyDisconnect,
        sessionId: next.sessionId,
        matchNumber: 0,
        stateVersion: next.version,
        foreground: foreground,
        volume: 0.55,
        haptic: HapticPattern.light,
      );
    }
  }

  void _dispatch({
    required FeedbackCue cue,
    double volume = 0.7,
    double rate = 1.0,
    bool playAudio = true,
    HapticPattern haptic = HapticPattern.none,
    String? sessionId,
    int? matchNumber,
    int? stateVersion,
  }) {
    if (playAudio && state.sounds) {
      final clip = _clipNames[cue];
      if (clip != null) {
        unawaited(_playNativeClip(clip, volume: volume, rate: rate));
      }
    }
    if (haptic != HapticPattern.none && state.haptics) {
      _triggerHaptic(haptic);
    }
    voiceDealerObserver?.call(
      cue,
      sessionId: sessionId,
      matchNumber: matchNumber,
      stateVersion: stateVersion,
    );
  }

  Future<void> _playNativeClip(
    String clip, {
    required double volume,
    required double rate,
  }) async {
    try {
      await _channel.invokeMethod<Object?>('play', <String, Object>{
        'clip': clip,
        'volume': volume.clamp(0.0, 1.0),
        'rate': rate.clamp(0.5, 2.0),
      });
    } on MissingPluginException {
      // Outside Android platform channel.
    } on PlatformException {
      // Ignore audio failures; never interrupt gameplay.
    }
  }

  void _triggerHaptic(HapticPattern pattern) {
    switch (pattern) {
      case HapticPattern.none:
        return;
      case HapticPattern.selection:
        unawaited(HapticFeedback.selectionClick());
      case HapticPattern.light:
        unawaited(HapticFeedback.lightImpact());
      case HapticPattern.medium:
        unawaited(HapticFeedback.mediumImpact());
      case HapticPattern.heavy:
        unawaited(HapticFeedback.heavyImpact());
      case HapticPattern.doublePulse:
        unawaited(HapticFeedback.mediumImpact());
        late final Timer secondPulse;
        secondPulse = Timer(const Duration(milliseconds: 90), () {
          _pendingTimers.remove(secondPulse);
          if (state.haptics) {
            unawaited(HapticFeedback.mediumImpact());
          }
        });
        _pendingTimers.add(secondPulse);
    }
  }
}
