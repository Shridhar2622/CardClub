import 'dart:async';
import 'dart:math' as math;

import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/feedback/animation_lab_screen.dart';
import 'package:cardclub/features/feedback/animations_settings_screen.dart';
import 'package:cardclub/features/feedback/cardclub_feedback.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Feedback deliberately receives only the public projection.
class GameFeedback extends StatefulWidget {
  const GameFeedback({
    super.key,
    required this.view,
    required this.foreground,
    required this.bots,
    this.spectator = false,
    required this.fast,
    this.lockedCardBackDesign,
    this.localPlayerId,
    this.sessionId = 'local',
    this.matchNumber = 1,
    this.stateVersion,
    required this.child,
  });
  final BluffPublicView view;
  final bool foreground, bots, fast;
  final bool spectator;

  /// Non-null in multiplayer so every device renders the host-selected design
  /// without overwriting the player's locally saved offline preference.
  final int? lockedCardBackDesign;
  final String? localPlayerId;
  final String sessionId;
  final int matchNumber;
  final int? stateVersion;
  final Widget child;

  /// Loads persisted feedback toggles (`Sounds`, `Haptics`, `Bot reactions`).
  static Future<Map<String, bool>> loadPreferences() async {
    final defaults = <String, bool>{
      'Sounds': true,
      'Haptics': true,
      'Bot reactions': true,
    };
    try {
      final saved = await const MethodChannel('cardclub/feedback')
          .invokeMethod<Object?>('read');
      if (saved is Map) {
        for (final key in defaults.keys) {
          if (saved[key] is bool) defaults[key] = saved[key] as bool;
        }
      }
    } on MissingPluginException {
      // Outside Android platform channel.
    } on PlatformException {
      // Keep defaults on channel failure.
    }
    return defaults;
  }

  /// Persists feedback toggles (`Sounds`, `Haptics`, `Bot reactions`).
  static Future<void> savePreferences(Map<String, bool> values) async {
    try {
      await const MethodChannel('cardclub/feedback')
          .invokeMethod<Object?>('save', Map.of(values));
    } on MissingPluginException {
      // Outside Android platform channel.
    } on PlatformException {
      // Ignore channel write failure.
    }
  }

  static void select(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state != null) {
      state._emitSelect();
      return;
    }
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(cardClubFeedbackProvider.notifier)
          .emitLocal(
            FeedbackCue.cardPick,
            volume: 0.55,
            haptic: HapticPattern.selection,
          );
    } on Object {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  static void deselect(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state != null) {
      state._emitDeselect();
      return;
    }
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(cardClubFeedbackProvider.notifier)
          .emitLocal(
            FeedbackCue.cardDeselect,
            volume: 0.5,
            haptic: HapticPattern.light,
          );
    } on Object {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  static void slide(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state != null) {
      state._emitSlide();
      return;
    }
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(cardClubFeedbackProvider.notifier)
          .emitLocal(
            FeedbackCue.cardSlide,
            cooldown: const Duration(milliseconds: 55),
            volume: 0.45,
            haptic: HapticPattern.selection,
          );
    } on Object {
      unawaited(HapticFeedback.selectionClick());
    }
  }

  static void turn(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state != null) {
      state._emitTurn();
      return;
    }
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(cardClubFeedbackProvider.notifier)
          .emitLocal(
            FeedbackCue.turnStart,
            playAudio: false,
            haptic: HapticPattern.medium,
          );
    } on Object {
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  static void penalty(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state != null) {
      state._emitPenalty();
      return;
    }
    try {
      ProviderScope.containerOf(context, listen: false)
          .read(cardClubFeedbackProvider.notifier)
          .emitLocal(
            FeedbackCue.collect,
            cooldown: const Duration(milliseconds: 250),
            playAudio: false,
            haptic: HapticPattern.doublePulse,
          );
    } on Object {
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  /// Signals that a visual card-placement flight has landed on the pile.
  static void playLanded(BuildContext context) {
    context.findAncestorStateOfType<_FeedbackState>()?._notifyPlayLanded();
  }

  static void settings(BuildContext context) =>
      context.findAncestorStateOfType<_FeedbackState>()?._settings();

  @override
  State<GameFeedback> createState() => _FeedbackState();
}

class _FeedbackState extends State<GameFeedback> {
  static const _channel = MethodChannel('cardclub/feedback');
  ProviderContainer? _ownedContainer;
  late ProviderContainer _container;
  late CardClubFeedbackService _feedback;
  bool _initialized = false;
  bool get _canReact =>
      widget.bots &&
      !widget.fast &&
      widget.foreground &&
      _container.read(cardClubFeedbackProvider).botReactions;
  Timer? _dismiss;
  Timer? _playFallbackTimer;
  ({
    FeedbackCue cue,
    String sessionId,
    int matchNumber,
    int stateVersion,
    double rate,
  })?
  _pendingPlaySound;
  String? _line;
  int _variant = 0;
  int _design = CardBackTheme.defaultDesign;
  int _localVersion = 0;

  Future<Object?> _invoke(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<Object?>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    try {
      _container = ProviderScope.containerOf(context, listen: false);
    } on Object {
      _ownedContainer = ProviderContainer();
      _container = _ownedContainer!;
    }
    _feedback = _container.read(cardClubFeedbackProvider.notifier);
    unawaited(_load());
  }

  Future<void> _load() async {
    await _feedback.ensureLoaded();
    final saved = await _invoke('read');
    if (!mounted) return;
    if (saved is Map) {
      final design = saved['cardBack'];
      if (design is int && design >= 0 && design < CardBackTheme.count) {
        setState(() => _design = design);
      }
    }
    if (widget.view.isOpeningPlay && widget.view.stats.turns == 0) {
      _feedback.emitAuthoritative(
        cue: FeedbackCue.deal,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: 0,
        foreground: widget.foreground,
        suppressed: widget.fast,
      );
    }
  }

  void _emitSelect() {
    _feedback.emitLocal(
      FeedbackCue.cardPick,
      foreground: widget.foreground,
      suppressed: widget.fast,
      volume: 0.55,
      haptic: HapticPattern.selection,
    );
  }

  void _emitDeselect() {
    _feedback.emitLocal(
      FeedbackCue.cardDeselect,
      foreground: widget.foreground,
      suppressed: widget.fast,
      volume: 0.5,
      haptic: HapticPattern.light,
    );
  }

  void _emitSlide() {
    _feedback.emitLocal(
      FeedbackCue.cardSlide,
      foreground: widget.foreground,
      suppressed: widget.fast,
      cooldown: const Duration(milliseconds: 55),
      volume: 0.45,
      haptic: HapticPattern.selection,
    );
  }

  void _emitTurn() {
    _feedback.emitLocal(
      FeedbackCue.turnStart,
      foreground: widget.foreground,
      suppressed: widget.fast,
      volume: 0.55,
      haptic: HapticPattern.medium,
    );
  }

  void _notifyPlayLanded() {
    _playFallbackTimer?.cancel();
    _playFallbackTimer = null;
    final pending = _pendingPlaySound;
    _pendingPlaySound = null;
    if (pending == null || !mounted || !widget.foreground || widget.fast) {
      return;
    }
    _feedback.emitAuthoritative(
      cue: pending.cue,
      sessionId: pending.sessionId,
      matchNumber: pending.matchNumber,
      stateVersion: pending.stateVersion,
      foreground: widget.foreground,
      suppressed: widget.fast,
      rate: pending.rate,
    );
  }

  void _clearPendingPlaySound() {
    _playFallbackTimer?.cancel();
    _playFallbackTimer = null;
    _pendingPlaySound = null;
  }

  void _emitPenalty() {
    _feedback.emitLocal(
      FeedbackCue.collect,
      foreground: widget.foreground,
      suppressed: widget.fast,
      cooldown: const Duration(milliseconds: 250),
      playAudio: false,
      haptic: HapticPattern.doublePulse,
    );
  }

  void _settings() {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xff102620),
        isScrollControlled: true,
        builder: (sheetCtx) => UncontrolledProviderScope(
          container: _container,
          child: Consumer(
            builder: (sheetContext, sheetRef, _) {
              final prefs = sheetRef.watch(cardClubFeedbackProvider);
              final notifier = sheetRef.read(cardClubFeedbackProvider.notifier);
              return SafeArea(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SwitchListTile(
                        title: const Text(
                          'Sounds',
                          style: TextStyle(color: Colors.white),
                        ),
                        value: prefs.sounds,
                        onChanged: (value) =>
                            unawaited(notifier.setSounds(value)),
                      ),
                      SwitchListTile(
                        title: const Text(
                          'Haptics',
                          style: TextStyle(color: Colors.white),
                        ),
                        value: prefs.haptics,
                        onChanged: (value) =>
                            unawaited(notifier.setHaptics(value)),
                      ),
                      SwitchListTile(
                        title: const Text(
                          'Bot reactions',
                          style: TextStyle(color: Colors.white),
                        ),
                        value: prefs.botReactions,
                        onChanged: (value) {
                          unawaited(notifier.setBotReactions(value));
                          if (!value || !widget.bots || widget.fast) {
                            setState(() => _line = null);
                          }
                        },
                      ),
                      ListTile(
                        title: const Text(
                          'Animations',
                          style: TextStyle(color: Colors.white),
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: Colors.white54,
                        ),
                        onTap: () {
                          Navigator.of(sheetCtx).pop();
                          unawaited(
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    const AnimationsSettingsScreen(),
                              ),
                            ),
                          );
                        },
                      ),
                      if (widget.lockedCardBackDesign == null) ...<Widget>[
                        const ListTile(
                          title: Text(
                            'Card back',
                            style: TextStyle(color: Colors.white),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                          child: StatefulBuilder(
                            builder: (context, refresh) => Wrap(
                              spacing: 6,
                              runSpacing: 8,
                              children: [
                                for (final d in CardBackTheme.designs)
                                  Semantics(
                                    label: d.label,
                                    selected: _design == d.index,
                                    button: true,
                                    child: InkWell(
                                      onTap: () {
                                        if (!mounted) return;
                                        setState(() => _design = d.index);
                                        refresh(() {});
                                        unawaited(
                                          _invoke('save', {
                                            'cardBack': d.index,
                                          }),
                                        );
                                      },
                                      child: Container(
                                        width: 56,
                                        height: 80,
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            7,
                                          ),
                                          border: Border.all(
                                            width: 2,
                                            color: _design == d.index
                                                ? const Color(0xff62f6ab)
                                                : Colors.transparent,
                                          ),
                                        ),
                                        child: CardBack(preview: d.index),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (kDebugMode)
                        Theme(
                          data: Theme.of(sheetContext)
                              .copyWith(dividerColor: Colors.transparent),
                          child: ExpansionTile(
                            tilePadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            title: const Text(
                              'Advanced',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            iconColor: Colors.white38,
                            collapsedIconColor: Colors.white38,
                            children: [
                              ListTile(
                                leading: const Icon(
                                  Icons.tune,
                                  color: Colors.white54,
                                ),
                                title: const Text(
                                  'Animation Lab (Dev)',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 14,
                                  ),
                                ),
                                onTap: () {
                                  Navigator.of(sheetCtx).pop();
                                  unawaited(
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            const AnimationLabScreen(),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  void _react(String? id, {bool passed = false, bool? caught}) {
    if (!_canReact || id == null) return;
    final seat = widget.view.playerIds.indexOf(id);
    final index = seat - (widget.spectator ? 0 : 1);
    if (index < 0) return;
    final profile = BotPersonality.forSeat(index);
    final (play, pass) = switch (profile) {
      BotPersonality.trickster => ('Care to call it?', 'I’ll let that slide.'),
      BotPersonality.detective => ('Check my math.', 'I’m keeping count.'),
      BotPersonality.gambler => ('Raise the stakes!', 'Too rich for me.'),
      BotPersonality.wildcard => ('Surprise me!', 'Plot twist. I pass.'),
      BotPersonality.conservative => ('Steady does it.', 'I’ll sit this out.'),
      BotPersonality.strategist => ('Your move.', 'I can wait.'),
    };
    final words = caught == null
        ? (passed ? pass : play)
        : caught
        ? 'Caught you!'
        : 'I owe you that one.';
    _line = '$id  ·  $words';
    _dismiss?.cancel();
    _dismiss = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) setState(() => _line = null);
    });
  }

  @override
  void didUpdateWidget(GameFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canReact) _line = null;
    if (widget.sessionId != oldWidget.sessionId ||
        widget.matchNumber != oldWidget.matchNumber) {
      _clearPendingPlaySound();
      _feedback.cancelPending();
      _localVersion = 0;
    }
    if (!widget.foreground || widget.fast || !oldWidget.foreground) {
      _clearPendingPlaySound();
      _feedback.cancelPending();
      return;
    }
    final before = oldWidget.view;
    final now = widget.view;
    if (identical(before, now)) return;
    final version = widget.stateVersion ?? (++_localVersion);
    final result = now.lastChallengeSummary;
    if (now.isOpeningPlay && !before.isOpeningPlay && now.stats.turns == 0) {
      _clearPendingPlaySound();
      _feedback.cancelPending();
      _line = null;
      _feedback.emitAuthoritative(
        cue: FeedbackCue.deal,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: 0,
        foreground: widget.foreground,
        suppressed: widget.fast,
      );
    } else if (now.winnerPlayerId != null && before.winnerPlayerId == null) {
      _clearPendingPlaySound();
      _feedback.cancelPending();
      _line = null;
      final isLoss =
          widget.localPlayerId != null &&
          now.winnerPlayerId != widget.localPlayerId;
      _feedback.emitAuthoritative(
        cue: isLoss ? FeedbackCue.loss : FeedbackCue.win,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: version,
        foreground: widget.foreground,
        suppressed: widget.fast,
        haptic: isLoss ? HapticPattern.medium : HapticPattern.heavy,
      );
    } else if (result != null && collectionRecipient(before, now) != null) {
      _clearPendingPlaySound();
      _feedback.emitAuthoritative(
        cue: FeedbackCue.challenge,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: version,
        foreground: widget.foreground,
        suppressed: widget.fast,
        haptic: HapticPattern.medium,
      );
      _feedback.cancelPending();
      _feedback.scheduleDelayed(
        delay: const Duration(milliseconds: 350),
        cue: FeedbackCue.reveal,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: version,
        foreground: widget.foreground,
        suppressed: widget.fast,
        volume: 0.6,
      );
      final speedMult =
          _container.read(animationLabProvider).singleDurationMs /
          AnimationLabConfig.defaultSingleDurationMs;
      final firstLaunchMs = CollectionMotion.launchTimeMs(
        0,
        before.pileCount,
        speedMultiplier: speedMult,
      );
      _feedback.scheduleDelayed(
        delay: Duration(milliseconds: firstLaunchMs),
        cue: FeedbackCue.collect,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: version,
        foreground: widget.foreground,
        suppressed: widget.fast,
      );
      var lastTickMs = firstLaunchMs;
      var scheduledTicks = 0;
      for (var i = 1; i < before.pileCount && scheduledTicks < 7; i++) {
        final launchMs = CollectionMotion.launchTimeMs(
          i,
          before.pileCount,
          speedMultiplier: speedMult,
        );
        if (launchMs - lastTickMs < 95) continue;
        lastTickMs = launchMs;
        scheduledTicks++;
        _feedback.scheduleDelayed(
          delay: Duration(milliseconds: launchMs),
          cue: FeedbackCue.cardSlide,
          sessionId: widget.sessionId,
          matchNumber: widget.matchNumber,
          stateVersion: version,
          dedupeSuffix: '#$i',
          foreground: widget.foreground,
          suppressed: widget.fast,
          volume: 0.42,
          rate: 0.96 + scheduledTicks * 0.02,
        );
      }
      if (_canReact) {
        Future<void>.delayed(
          const Duration(milliseconds: CollectionMotion.revealMs),
          () {
            if (mounted && _canReact) {
              setState(
                () => _react(result.challengerId, caught: result.wasBluff),
              );
            }
          },
        );
      }
    } else if (now.pileCount > before.pileCount) {
      _clearPendingPlaySound();
      _feedback.cancelPending();
      final rate = 0.97 + (version % 7) * 0.01;
      _pendingPlaySound = (
        cue: now.lastPlayCount > 1 ? FeedbackCue.playMulti : FeedbackCue.play,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: version,
        rate: rate,
      );
      if (MediaQuery.disableAnimationsOf(context)) {
        _notifyPlayLanded();
      } else {
        // Only a safety net for missing animation callbacks. Wait longer than
        // any configured Animation Lab duration so slow throws never preempt.
        final animCfg = _container.read(animationLabProvider);
        final safetyMs = math.max(
          600,
          animCfg.totalDurationMs(now.lastPlayCount) + 200,
        );
        _playFallbackTimer = Timer(
          Duration(milliseconds: safetyMs),
          _notifyPlayLanded,
        );
      }
      _variant++;
      if (_variant.isOdd || now.lastPlayCount >= 3) {
        _react(now.lastPlayedByPlayerId);
      }
    } else if (before.currentTurnPlayerId != now.currentTurnPlayerId &&
        before.pileCount > 0) {
      _clearPendingPlaySound();
      _react(before.currentTurnPlayerId, passed: true);
      if (now.pileCount == 0) {
        _feedback.emitAuthoritative(
          cue: FeedbackCue.collect,
          sessionId: widget.sessionId,
          matchNumber: widget.matchNumber,
          stateVersion: version,
          foreground: widget.foreground,
          suppressed: widget.fast,
        );
      } else {
        _feedback.emitAuthoritative(
          cue: FeedbackCue.pass,
          sessionId: widget.sessionId,
          matchNumber: widget.matchNumber,
          stateVersion: version,
          foreground: widget.foreground,
          suppressed: widget.fast,
          volume: 0.55,
        );
      }
    }
    if (now.winnerPlayerId == null &&
        widget.localPlayerId != null &&
        now.currentTurnPlayerId == widget.localPlayerId &&
        before.currentTurnPlayerId != widget.localPlayerId) {
      _feedback.emitAuthoritative(
        cue: FeedbackCue.turnStart,
        sessionId: widget.sessionId,
        matchNumber: widget.matchNumber,
        stateVersion: version,
        foreground: widget.foreground,
        suppressed: widget.fast,
        volume: 0.55,
        haptic: HapticPattern.light,
      );
    }
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    _clearPendingPlaySound();
    if (_initialized) {
      _feedback.cancelPending();
    }
    _ownedContainer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      CardBackTheme(
        design: widget.lockedCardBackDesign ?? _design,
        child: widget.child,
      ),
      Positioned(
        top: MediaQuery.paddingOf(context).top + kToolbarHeight,
        left: 8,
        right: 8,
        child: IgnorePointer(
          child: Center(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: _line == null
                  ? const SizedBox.shrink()
                  : Material(
                      key: ValueKey(_line),
                      color: const Color(0xfffce7b4),
                      borderRadius: BorderRadius.circular(18),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 7,
                        ),
                        child: Text(
                          _line!,
                          style: const TextStyle(
                            color: Color(0xff11271e),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    ],
  );
}
