import 'dart:async';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Game configuration screen deriving eligible players directly from the
/// authoritative lobby (single source of truth).
class CreateBluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff game configuration screen.
  const CreateBluffGameScreen({super.key, this.isMultiplayer = false});

  /// `true` when configuring a live networked session; `false` for Dev Tools.
  final bool isMultiplayer;

  @override
  ConsumerState<CreateBluffGameScreen> createState() =>
      _CreateBluffGameScreenState();
}

class _CreateBluffGameScreenState extends ConsumerState<CreateBluffGameScreen> {
  int _deckCount = 1;
  bool _fixedDistribution = false;
  int _cardsPerPlayer = 8;
  TurnDirection _direction = TurnDirection.clockwise;
  bool _hostPlays = true;
  bool _starting = false;

  BluffSessionConfig _buildConfig() {
    return BluffSessionConfig(
      deckCount: _deckCount,
      fixedDistribution: _fixedDistribution,
      cardsPerPlayer: _cardsPerPlayer,
      direction: _direction,
      hostPlays: _hostPlays,
    );
  }

  void _syncConfig() {
    if (widget.isMultiplayer) {
      ref.read(sessionControllerProvider.notifier).updateConfig(_buildConfig());
    }
  }

  void _startGame() {
    final cfg = _buildConfig();
    if (widget.isMultiplayer) {
      if (_starting) return;
      if (!ref.read(sessionControllerProvider.notifier).startGame(cfg)) {
        final error = ref.read(sessionControllerProvider).localError;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error ?? 'The host session is no longer active.'),
          ),
        );
        return;
      }
      _starting = true;
      unawaited(
        Navigator.of(context).pushReplacement(
          BluffRoute(
            builder: (_) => const BluffGameScreen(isMultiplayer: true),
          ),
        ),
      );
      return;
    }

    // Dev Tools local pass-and-play preview
    final players = _hostPlays
        ? const <String>['A (Host)', 'B', 'C', 'D']
        : const <String>['B', 'C', 'D'];
    final maxCards = (_deckCount * 52) ~/ players.length;
    final resolvedFixed = _cardsPerPlayer.clamp(1, maxCards);
    ref
        .read(bluffControllerProvider.notifier)
        .startNewGame(
          config: BluffConfig(
            playerIds: players,
            deckCount: _deckCount,
            distribution: _fixedDistribution
                ? FixedCountDistribution(cardsPerPlayer: resolvedFixed)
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
        BluffRoute(
          builder: (_) => const BluffGameScreen(isMultiplayer: false),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = _buildConfig();
    final session = ref.watch(sessionControllerProvider);
    final lobby = session.snapshot?.lobby;

    final List<String> activeNames;
    final bool canStart;
    final String? disabledReason;

    if (widget.isMultiplayer) {
      final eligible =
          lobby?.eligiblePlayers(hostPlays: _hostPlays) ??
          const <LobbyPlayer>[];
      activeNames = eligible.map((p) => p.name).toList(growable: false);
      final validation = ref
          .read(sessionControllerProvider.notifier)
          .validateStart(cfg);
      canStart = validation.canStart;
      disabledReason = validation.reason;
    } else {
      activeNames = _hostPlays
          ? const <String>['A (Host)', 'B', 'C', 'D']
          : const <String>['B', 'C', 'D'];
      canStart = true;
      disabledReason = null;
    }

    final safeCount = activeNames.length < 2 ? 2 : activeNames.length;
    final maxFixed = ((_deckCount * 52) ~/ safeCount).clamp(1, 52);
    if (_cardsPerPlayer > maxFixed) {
      _cardsPerPlayer = maxFixed;
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Game Configuration'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Eligible Players (${activeNames.length})',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  activeNames.isEmpty
                      ? 'No eligible players connected yet.'
                      : activeNames.join(' • '),
                  style: TextStyle(
                    color: canStart ? kCardClubGreen : Colors.redAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (!canStart && disabledReason != null) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    disabledReason,
                    style: const TextStyle(
                      color: Colors.amberAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            child: _stepperRow(
              label: 'Decks',
              value: '$_deckCount',
              onDecrement: _deckCount > 1
                  ? () {
                      setState(() => _deckCount--);
                      _syncConfig();
                    }
                  : null,
              onIncrement: () {
                setState(() => _deckCount++);
                _syncConfig();
              },
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Distribution',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Equal All',
                      selected: !_fixedDistribution,
                      onTap: () {
                        setState(() => _fixedDistribution = false);
                        _syncConfig();
                      },
                    ),
                    _choiceChip(
                      label: 'Fixed Count',
                      selected: _fixedDistribution,
                      onTap: () {
                        setState(() => _fixedDistribution = true);
                        _syncConfig();
                      },
                    ),
                  ],
                ),
                if (_fixedDistribution) ...<Widget>[
                  const SizedBox(height: 10),
                  _stepperRow(
                    label: 'Cards per player',
                    value: '$_cardsPerPlayer',
                    onDecrement: _cardsPerPlayer > 1
                        ? () {
                            setState(() => _cardsPerPlayer--);
                            _syncConfig();
                          }
                        : null,
                    onIncrement: _cardsPerPlayer < maxFixed
                        ? () {
                            setState(() => _cardsPerPlayer++);
                            _syncConfig();
                          }
                        : null,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Turn Direction',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Clockwise',
                      selected: _direction == TurnDirection.clockwise,
                      onTap: () {
                        setState(() => _direction = TurnDirection.clockwise);
                        _syncConfig();
                      },
                    ),
                    _choiceChip(
                      label: 'Anticlockwise',
                      selected: _direction == TurnDirection.anticlockwise,
                      onTap: () {
                        setState(
                          () => _direction = TurnDirection.anticlockwise,
                        );
                        _syncConfig();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Hosting Arrangement',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Mode 1: Host Plays',
                      selected: _hostPlays,
                      onTap: () {
                        setState(() => _hostPlays = true);
                        _syncConfig();
                      },
                    ),
                    _choiceChip(
                      label: 'Mode 2: Master Table',
                      selected: !_hostPlays,
                      onTap: () {
                        setState(() => _hostPlays = false);
                        _syncConfig();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: canStart ? _startGame : null,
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
    );
  }

  Widget _sectionCard({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF101010),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF262626)),
      ),
      child: child,
    );
  }

  Widget _stepperRow({
    required String label,
    required String value,
    VoidCallback? onDecrement,
    VoidCallback? onIncrement,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: <Widget>[
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 15)),
        Row(
          children: <Widget>[
            IconButton(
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
          color: selected ? const Color(0xFF0A2414) : const Color(0xFF161616),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? kCardClubGreen : const Color(0xFF333333),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? kCardClubGreen : Colors.white70,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
