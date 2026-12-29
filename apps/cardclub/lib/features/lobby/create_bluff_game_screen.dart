import 'dart:async';

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Minimal Game Setup screen deriving eligible players directly from the
/// authoritative lobby (single source of truth).
class CreateBluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff game setup screen.
  const CreateBluffGameScreen({super.key, this.isMultiplayer = false});

  /// `true` when configuring a live networked session; `false` for Dev Tools.
  final bool isMultiplayer;

  @override
  ConsumerState<CreateBluffGameScreen> createState() =>
      _CreateBluffGameScreenState();
}

class _CreateBluffGameScreenState extends ConsumerState<CreateBluffGameScreen> {
  static const _feedbackChannel = MethodChannel('cardclub/feedback');

  int _deckCount = 1;
  bool _fixedDistribution = false;
  int _cardsPerPlayer = 8;
  TurnDirection _direction = TurnDirection.clockwise;
  bool _hostPlays = true;
  int _cardBackDesign = CardBackTheme.defaultDesign;
  bool _advancedExpanded = false;
  bool _starting = false;

  bool _dirtyDeckCount = false;
  bool _dirtyDistribution = false;
  bool _dirtyCardsPerPlayer = false;
  bool _dirtyDirection = false;
  bool _dirtyHostPlays = false;
  bool _dirtyCardBack = false;

  @override
  void initState() {
    super.initState();
    final snap = widget.isMultiplayer
        ? ref.read(sessionControllerProvider).snapshot
        : null;
    final existing = snap?.config;
    if (existing != null &&
        ((snap?.matchNumber ?? 0) > 0 || existing.version > 1)) {
      _deckCount = existing.deckCount;
      _fixedDistribution = existing.fixedDistribution;
      _cardsPerPlayer = existing.cardsPerPlayer;
      _direction = existing.direction;
      _hostPlays = existing.hostPlays;
      _cardBackDesign = CardBackTheme.indexForId(existing.cardBackId);
      _dirtyDeckCount = true;
      _dirtyDistribution = true;
      _dirtyCardsPerPlayer = true;
      _dirtyDirection = true;
      _dirtyHostPlays = true;
      _dirtyCardBack = true;
    } else {
      unawaited(_loadSavedPreferences());
    }
  }

  Future<void> _loadSavedPreferences() async {
    try {
      final saved = await _feedbackChannel.invokeMethod<Object?>('read');
      if (!mounted || saved is! Map) return;

      var changed = false;
      setState(() {
        final rawDecks = saved['setupDeckCount'];
        if (!_dirtyDeckCount && rawDecks is int && rawDecks >= 1) {
          _deckCount = rawDecks;
          changed = true;
        }
        final rawFixed = saved['setupFixedDistribution'];
        if (!_dirtyDistribution && rawFixed is bool) {
          _fixedDistribution = rawFixed;
          changed = true;
        }
        final rawCards = saved['setupCardsPerPlayer'];
        if (!_dirtyCardsPerPlayer && rawCards is int && rawCards >= 1) {
          _cardsPerPlayer = rawCards;
          changed = true;
        }
        final rawClockwise = saved['setupClockwise'];
        if (!_dirtyDirection && rawClockwise is bool) {
          _direction = rawClockwise
              ? TurnDirection.clockwise
              : TurnDirection.anticlockwise;
          changed = true;
        }
        final rawHostPlays = saved['setupHostPlays'];
        if (!_dirtyHostPlays && rawHostPlays is bool) {
          _hostPlays = rawHostPlays;
          changed = true;
        }
        final rawBack = saved['cardBack'];
        if (!_dirtyCardBack &&
            rawBack is int &&
            rawBack >= 0 &&
            rawBack < CardBackTheme.count) {
          _cardBackDesign = rawBack;
          changed = true;
        }
      });

      if (changed) {
        _syncConfig();
      }
    } on MissingPluginException {
      // Ignore in headless/widget tests without platform handler.
    } on PlatformException {
      // Ignore platform read errors and keep defaults.
    }
  }

  Future<void> _savePreferences() async {
    try {
      await _feedbackChannel.invokeMethod<Object?>('save', <String, Object>{
        'cardBack': _cardBackDesign,
        'setupDeckCount': _deckCount,
        'setupFixedDistribution': _fixedDistribution,
        'setupCardsPerPlayer': _cardsPerPlayer,
        'setupClockwise': _direction == TurnDirection.clockwise,
        'setupHostPlays': _hostPlays,
      });
    } on MissingPluginException {
      // Ignore in headless/widget tests.
    } on PlatformException {
      // Ignore platform write errors.
    }
  }

  int _maxFixedFor(int playerCount) {
    final safeCount = playerCount < 2 ? 2 : playerCount;
    return ((_deckCount * 52) ~/ safeCount).clamp(1, 52);
  }

  BluffSessionConfig _buildConfig({int? effectiveCardsPerPlayer}) {
    return BluffSessionConfig(
      deckCount: _deckCount,
      fixedDistribution: _fixedDistribution,
      cardsPerPlayer: effectiveCardsPerPlayer ?? _cardsPerPlayer,
      direction: _direction,
      hostPlays: _hostPlays,
      cardBackId: CardBackTheme.idForIndex(_cardBackDesign),
    );
  }

  void _syncConfig({int? effectiveCardsPerPlayer}) {
    if (widget.isMultiplayer) {
      ref
          .read(sessionControllerProvider.notifier)
          .updateConfig(
            _buildConfig(effectiveCardsPerPlayer: effectiveCardsPerPlayer),
          );
    }
  }

  void _startGame(int playerCount) {
    if (_starting) return;
    final maxFixed = _maxFixedFor(playerCount);
    final resolvedCards = _cardsPerPlayer.clamp(1, maxFixed);
    final cfg = _buildConfig(effectiveCardsPerPlayer: resolvedCards);

    if (widget.isMultiplayer) {
      _starting = true;
      setState(() {});
      if (!ref.read(sessionControllerProvider.notifier).startGame(cfg)) {
        _starting = false;
        setState(() {});
        final error = ref.read(sessionControllerProvider).localError;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error ?? 'The host session is no longer active.'),
          ),
        );
        return;
      }
      unawaited(
        Navigator.of(context).pushReplacement(
          BluffRoute(
            builder: (_) => const BluffGameScreen(isMultiplayer: true),
          ),
        ),
      );
      return;
    }

    _starting = true;
    final players = _hostPlays
        ? const <String>['A (Host)', 'B', 'C', 'D']
        : const <String>['B', 'C', 'D'];
    ref
        .read(bluffControllerProvider.notifier)
        .startNewGame(
          config: BluffConfig(
            playerIds: players,
            deckCount: _deckCount,
            distribution: _fixedDistribution
                ? FixedCountDistribution(cardsPerPlayer: resolvedCards)
                : const EqualAllDistribution(),
            direction: _direction,
          ),
          hostingMode: _hostPlays
              ? HostingMode.mode1HostPlays
              : HostingMode.mode2DedicatedTable,
          localViewerId: players.first,
        );
    unawaited(
      Navigator.of(context).pushReplacement(
        BluffRoute(builder: (_) => const BluffGameScreen(isMultiplayer: false)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final lobby = session.snapshot?.lobby;

    final List<String> activeNames;
    if (widget.isMultiplayer) {
      final eligible =
          lobby?.eligiblePlayers(hostPlays: _hostPlays) ??
          const <LobbyPlayer>[];
      activeNames = eligible.map((p) => p.name).toList(growable: false);
    } else {
      activeNames = _hostPlays
          ? const <String>['A (Host)', 'B', 'C', 'D']
          : const <String>['B', 'C', 'D'];
    }

    final maxFixed = _maxFixedFor(activeNames.length);
    final effectiveCards = _cardsPerPlayer.clamp(1, maxFixed);
    final cfg = _buildConfig(effectiveCardsPerPlayer: effectiveCards);

    final bool canStart;
    final String? disabledReason;
    if (widget.isMultiplayer) {
      final validation = ref
          .read(sessionControllerProvider.notifier)
          .validateStart(cfg);
      canStart = validation.canStart;
      disabledReason = validation.reason;
    } else {
      canStart = true;
      disabledReason = null;
    }

    final directionLabel = _direction == TurnDirection.clockwise
        ? 'Clockwise'
        : 'Anticlockwise';
    final arrangementLabel = _hostPlays ? 'Host Plays' : 'Dedicated Table';

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Game Setup'),
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: <Widget>[
                _buildPlayersSummary(
                  activeNames: activeNames,
                  canStart: canStart,
                ),
                const Divider(color: Color(0xFF222222), height: 24),
                _stepperRow(
                  label: 'Decks',
                  value: '$_deckCount',
                  onDecrement: _deckCount > 1
                      ? () {
                          setState(() {
                            _dirtyDeckCount = true;
                            _deckCount--;
                          });
                          _syncConfig();
                          unawaited(_savePreferences());
                        }
                      : null,
                  onIncrement: () {
                    setState(() {
                      _dirtyDeckCount = true;
                      _deckCount++;
                    });
                    _syncConfig();
                    unawaited(_savePreferences());
                  },
                ),
                const Divider(color: Color(0xFF222222), height: 24),
                const Text(
                  'Distribution',
                  style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Deal All',
                      selected: !_fixedDistribution,
                      onTap: () {
                        setState(() {
                          _dirtyDistribution = true;
                          _fixedDistribution = false;
                        });
                        _syncConfig();
                        unawaited(_savePreferences());
                      },
                    ),
                    _choiceChip(
                      label: 'Fixed Count',
                      selected: _fixedDistribution,
                      onTap: () {
                        setState(() {
                          _dirtyDistribution = true;
                          _fixedDistribution = true;
                          _cardsPerPlayer = _cardsPerPlayer.clamp(1, maxFixed);
                        });
                        _syncConfig();
                        unawaited(_savePreferences());
                      },
                    ),
                  ],
                ),
                if (_fixedDistribution) ...<Widget>[
                  const SizedBox(height: 12),
                  _stepperRow(
                    label: 'Cards per player',
                    value: '$effectiveCards',
                    onDecrement: effectiveCards > 1
                        ? () {
                            setState(() {
                              _dirtyCardsPerPlayer = true;
                              _cardsPerPlayer = effectiveCards - 1;
                            });
                            _syncConfig();
                            unawaited(_savePreferences());
                          }
                        : null,
                    onIncrement: effectiveCards < maxFixed
                        ? () {
                            setState(() {
                              _dirtyCardsPerPlayer = true;
                              _cardsPerPlayer = effectiveCards + 1;
                            });
                            _syncConfig();
                            unawaited(_savePreferences());
                          }
                        : null,
                  ),
                ],
                const Divider(color: Color(0xFF222222), height: 24),
                const Text(
                  'Card Back',
                  style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: CardBackTheme.designs.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final design = CardBackTheme.designs[i];
                      final selected = _cardBackDesign == design.index;
                      return Semantics(
                        label: design.label,
                        selected: selected,
                        button: true,
                        child: GestureDetector(
                          onTap: () {
                            setState(() {
                              _dirtyCardBack = true;
                              _cardBackDesign = design.index;
                            });
                            _syncConfig();
                            unawaited(_savePreferences());
                          },
                          child: Container(
                            width: 52,
                            height: 74,
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(
                                width: 2,
                                color: selected
                                    ? kCardClubGreen
                                    : Colors.transparent,
                              ),
                            ),
                            child: CardBack(preview: design.index),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(color: Color(0xFF222222), height: 24),
                _buildAdvancedSection(
                  directionLabel: directionLabel,
                  arrangementLabel: arrangementLabel,
                ),
              ],
            ),
          ),
          _buildBottomStartBar(
            canStart: canStart,
            disabledReason: disabledReason,
            playerCount: activeNames.length,
          ),
        ],
      ),
    );
  }

  Widget _buildPlayersSummary({
    required List<String> activeNames,
    required bool canStart,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                'Eligible Players (${activeNames.length})',
                style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
              ),
            ),
            if (!_hostPlays)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A2414),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: kCardClubGreen),
                ),
                child: const Text(
                  'Dedicated Table',
                  style: TextStyle(
                    color: kCardClubGreen,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          activeNames.isEmpty
              ? 'No eligible players connected yet.'
              : activeNames.join(' • '),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: canStart ? kCardClubGreen : const Color(0xFFF87171),
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  Widget _buildAdvancedSection({
    required String directionLabel,
    required String arrangementLabel,
  }) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 4, bottom: 8),
        initiallyExpanded: _advancedExpanded,
        onExpansionChanged: (v) => setState(() => _advancedExpanded = v),
        iconColor: const Color(0xFFA1A1AA),
        collapsedIconColor: const Color(0xFFA1A1AA),
        title: const Text(
          'Advanced Settings',
          style: TextStyle(
            color: Colors.white,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: _advancedExpanded
            ? null
            : Text(
                '$directionLabel • $arrangementLabel',
                style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 12),
              ),
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Turn Direction',
                  style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Clockwise',
                      selected: _direction == TurnDirection.clockwise,
                      onTap: () {
                        setState(() {
                          _dirtyDirection = true;
                          _direction = TurnDirection.clockwise;
                        });
                        _syncConfig();
                        unawaited(_savePreferences());
                      },
                    ),
                    _choiceChip(
                      label: 'Anticlockwise',
                      selected: _direction == TurnDirection.anticlockwise,
                      onTap: () {
                        setState(() {
                          _dirtyDirection = true;
                          _direction = TurnDirection.anticlockwise;
                        });
                        _syncConfig();
                        unawaited(_savePreferences());
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Hosting Arrangement',
                  style: TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Host Plays',
                      selected: _hostPlays,
                      onTap: () {
                        setState(() {
                          _dirtyHostPlays = true;
                          _hostPlays = true;
                        });
                        _syncConfig();
                        unawaited(_savePreferences());
                      },
                    ),
                    _choiceChip(
                      label: 'Dedicated Table',
                      selected: !_hostPlays,
                      onTap: () {
                        setState(() {
                          _dirtyHostPlays = true;
                          _hostPlays = false;
                        });
                        _syncConfig();
                        unawaited(_savePreferences());
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomStartBar({
    required bool canStart,
    required String? disabledReason,
    required int playerCount,
  }) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.black,
        border: Border(top: BorderSide(color: Color(0xFF222222))),
      ),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (!canStart && disabledReason != null) ...<Widget>[
              Text(
                disabledReason,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFF87171),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
            ],
            ElevatedButton(
              onPressed: (canStart && !_starting)
                  ? () => _startGame(playerCount)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: kCardClubGreen,
                foregroundColor: Colors.black,
                disabledBackgroundColor: const Color(0xFF18241C),
                disabledForegroundColor: Colors.white24,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text(
                'Start Game',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stepperRow({
    required String label,
    required String value,
    VoidCallback? onDecrement,
    VoidCallback? onIncrement,
  }) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 15),
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: 'Decrease $label',
              visualDensity: VisualDensity.compact,
              onPressed: onDecrement,
              icon: const Icon(Icons.remove_circle_outline),
              color: onDecrement != null ? Colors.white : Colors.white24,
            ),
            SizedBox(
              width: 32,
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: kCardClubGreen,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Increase $label',
              visualDensity: VisualDensity.compact,
              onPressed: onIncrement,
              icon: const Icon(Icons.add_circle_outline),
              color: onIncrement != null ? Colors.white : Colors.white24,
            ),
          ],
        ),
      ],
    );
  }

  Widget _choiceChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFF0A2414) : const Color(0xFF121212),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? kCardClubGreen : const Color(0xFF292929),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? kCardClubGreen : const Color(0xFFA1A1AA),
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
