import 'dart:async';

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Minimal black-and-green Bluff setup screen.
class CreateBluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff setup screen.
  const CreateBluffGameScreen({super.key});

  @override
  ConsumerState<CreateBluffGameScreen> createState() =>
      _CreateBluffGameScreenState();
}

class _CreateBluffGameScreenState extends ConsumerState<CreateBluffGameScreen> {
  int _playerCount = 4;
  int _deckCount = 1;
  bool _fixedDistribution = false;
  int _cardsPerPlayer = 8;
  TurnDirection _direction = TurnDirection.clockwise;
  HostingMode _hostingMode = HostingMode.mode1HostPlays;

  List<String> _buildPlayerIds(int count) {
    return List<String>.generate(count, (i) {
      if (i < 26) {
        return String.fromCharCode(65 + i); // A, B, C...
      }
      return 'P${i + 1}';
    }, growable: false);
  }

  void _startGame() {
    final maxCardsPerPlayer = (_deckCount * 52) ~/ _playerCount;
    if (maxCardsPerPlayer < 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Increase deck count for this many players.'),
        ),
      );
      return;
    }

    final resolvedFixed = _cardsPerPlayer.clamp(1, maxCardsPerPlayer);
    final config = BluffConfig(
      playerIds: _buildPlayerIds(_playerCount),
      deckCount: _deckCount,
      distribution: _fixedDistribution
          ? FixedCountDistribution(cardsPerPlayer: resolvedFixed)
          : const EqualAllDistribution(),
      direction: _direction,
    );

    ref
        .read(bluffControllerProvider.notifier)
        .startNewGame(config: config, hostingMode: _hostingMode);

    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const BluffGameScreen()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final maxFixed = ((_deckCount * 52) ~/ _playerCount).clamp(1, 52);
    if (_cardsPerPlayer > maxFixed) {
      _cardsPerPlayer = maxFixed;
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Create Bluff Game'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          _stepperTile(
            label: 'Players',
            value: '$_playerCount',
            onDecrement: _playerCount > 3
                ? () => setState(() => _playerCount--)
                : null,
            onIncrement: () => setState(() => _playerCount++),
          ),
          const SizedBox(height: 10),
          _stepperTile(
            label: 'Decks',
            value: '$_deckCount',
            onDecrement: _deckCount > 1
                ? () => setState(() => _deckCount--)
                : null,
            onIncrement: () => setState(() => _deckCount++),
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
                      onTap: () => setState(() => _fixedDistribution = false),
                    ),
                    _choiceChip(
                      label: 'Fixed Count',
                      selected: _fixedDistribution,
                      onTap: () => setState(() => _fixedDistribution = true),
                    ),
                  ],
                ),
                if (_fixedDistribution) ...<Widget>[
                  const SizedBox(height: 10),
                  _stepperRow(
                    label: 'Cards per player',
                    value: '$_cardsPerPlayer',
                    onDecrement: _cardsPerPlayer > 1
                        ? () => setState(() => _cardsPerPlayer--)
                        : null,
                    onIncrement: _cardsPerPlayer < maxFixed
                        ? () => setState(() => _cardsPerPlayer++)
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
                      onTap: () =>
                          setState(() => _direction = TurnDirection.clockwise),
                    ),
                    _choiceChip(
                      label: 'Anticlockwise',
                      selected: _direction == TurnDirection.anticlockwise,
                      onTap: () => setState(
                        () => _direction = TurnDirection.anticlockwise,
                      ),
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
                  'Hosting Mode',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Mode 1: Host Plays',
                      selected: _hostingMode == HostingMode.mode1HostPlays,
                      onTap: () => setState(
                        () => _hostingMode = HostingMode.mode1HostPlays,
                      ),
                    ),
                    _choiceChip(
                      label: 'Mode 2: Master Table',
                      selected: _hostingMode == HostingMode.mode2DedicatedTable,
                      onTap: () => setState(
                        () => _hostingMode = HostingMode.mode2DedicatedTable,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _startGame,
            style: ElevatedButton.styleFrom(
              backgroundColor: kCardClubGreen,
              foregroundColor: Colors.black,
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

  Widget _stepperTile({
    required String label,
    required String value,
    VoidCallback? onDecrement,
    VoidCallback? onIncrement,
  }) {
    return _sectionCard(
      child: _stepperRow(
        label: label,
        value: value,
        onDecrement: onDecrement,
        onIncrement: onIncrement,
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
