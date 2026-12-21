import 'dart:async';

import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:flutter/services.dart';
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
    required this.child,
  });
  final BluffPublicView view;
  final bool foreground, bots, fast;
  final bool spectator;
  final Widget child;

  static void select(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state?._haptics ?? true) unawaited(HapticFeedback.selectionClick());
  }

  static void turn(BuildContext context) {
    final state = context.findAncestorStateOfType<_FeedbackState>();
    if (state?._haptics ?? true) unawaited(HapticFeedback.mediumImpact());
  }

  static void settings(BuildContext context) =>
      context.findAncestorStateOfType<_FeedbackState>()?._settings();

  @override
  State<GameFeedback> createState() => _FeedbackState();
}

class _FeedbackState extends State<GameFeedback> {
  static const _channel = MethodChannel('cardclub/feedback');
  final _enabled = {'Sounds': true, 'Haptics': true, 'Bot reactions': true};
  bool _ready = false;
  bool get _haptics => _ready && widget.foreground && _enabled['Haptics']!;
  bool get _canReact =>
      widget.bots &&
      !widget.fast &&
      widget.foreground &&
      _enabled['Bot reactions']!;
  Timer? _collect, _dismiss;
  String? _line;
  int _variant = 0;
  int _design = CardBackTheme.defaultDesign;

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
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final saved = await _invoke('read');
    if (!mounted) return;
    if (saved is Map) {
      final design = saved['cardBack'];
      if (design is int && design >= 0 && design < CardBackTheme.count) {
        setState(() => _design = design);
      }
      for (final key in _enabled.keys) {
        if (saved[key] is bool) _enabled[key] = saved[key] as bool;
      }
    }
    _ready = true;
    if (widget.view.isOpeningPlay) _sound('deal');
  }

  void _settings() {
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        backgroundColor: const Color(0xff102620),
        isScrollControlled: true,
        builder: (_) => StatefulBuilder(
          builder: (context, refresh) => SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final key in _enabled.keys)
                    SwitchListTile(
                      title: Text(
                        key,
                        style: const TextStyle(color: Colors.white),
                      ),
                      value: _enabled[key]!,
                      onChanged: (value) {
                        if (!mounted) return;
                        refresh(() => _enabled[key] = value);
                        if (!_canReact) setState(() => _line = null);
                        unawaited(_invoke('save', Map.of(_enabled)));
                      },
                    ),
                  const ListTile(
                    title: Text(
                      'Card back',
                      style: TextStyle(color: Colors.white),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 8,
                      children: [
                        for (var i = 0; i < CardBackTheme.count; i++)
                          Semantics(
                            label: 'Card back ${i + 1}',
                            selected: _design == i,
                            button: true,
                            child: InkWell(
                              onTap: () {
                                if (!mounted) return;
                                setState(() => _design = i);
                                refresh(() {});
                                unawaited(_invoke('save', {'cardBack': i}));
                              },
                              child: Container(
                                width: 56,
                                height: 80,
                                padding: const EdgeInsets.all(2),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(7),
                                  border: Border.all(
                                    width: 2,
                                    color: _design == i
                                        ? const Color(0xff62f6ab)
                                        : Colors.transparent,
                                  ),
                                ),
                                child: CardBack(preview: i),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _sound(String name) {
    if (_ready && !widget.fast && widget.foreground && _enabled['Sounds']!) {
      unawaited(_invoke('play', name));
    }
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
    if (!widget.foreground || widget.fast || !oldWidget.foreground) {
      _collect?.cancel();
      return;
    }
    final before = oldWidget.view;
    final now = widget.view;
    final result = now.lastChallengeSummary;
    if (now.isOpeningPlay && !before.isOpeningPlay) {
      _collect?.cancel();
      _line = null;
      _sound('deal');
    } else if (now.winnerPlayerId != null && before.winnerPlayerId == null) {
      _collect?.cancel();
      _line = null;
      _sound('win');
      if (_haptics) unawaited(HapticFeedback.heavyImpact());
    } else if (result != null && collectionRecipient(before, now) != null) {
      _sound('challenge');
      if (_haptics) unawaited(HapticFeedback.mediumImpact());
      _collect?.cancel();
      _collect = Timer(
        const Duration(milliseconds: CollectionMotion.revealMs),
        () {
          _sound('collect');
          if (_canReact) {
            setState(
              () => _react(result.challengerId, caught: result.wasBluff),
            );
          }
        },
      );
    } else if (now.pileCount > before.pileCount) {
      _collect?.cancel();
      _sound('play');
      _variant++;
      if (_variant.isOdd || now.lastPlayCount >= 3) {
        _react(now.lastPlayedByPlayerId);
      }
    } else if (before.currentTurnPlayerId != now.currentTurnPlayerId &&
        before.pileCount > 0) {
      _react(before.currentTurnPlayerId, passed: true);
      if (now.pileCount == 0) _sound('collect');
    }
  }

  @override
  void dispose() {
    _dismiss?.cancel();
    _collect?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      CardBackTheme(design: _design, child: widget.child),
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
