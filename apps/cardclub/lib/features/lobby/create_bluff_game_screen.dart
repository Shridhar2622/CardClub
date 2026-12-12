import 'dart:async';

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/lobby_models.dart';
import 'package:game_engine/game_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Game configuration screen deriving player count from connected lobby
/// participants (including host in Mode 1, excluding host in Mode 2).
class CreateBluffGameScreen extends ConsumerStatefulWidget {
  /// Creates the Bluff game configuration screen.
  const CreateBluffGameScreen({super.key, this.lobbyParticipants});

  /// Connected lobby participants (if null, uses dev preview seats).
  final List<LobbyParticipant>? lobbyParticipants;

  @override
  ConsumerState<CreateBluffGameScreen> createState() =>
      _CreateBluffGameScreenState();
}

class _CreateBluffGameScreenState extends ConsumerState<CreateBluffGameScreen> {
  int _deckCount = 1;
  bool _fixedDistribution = false;
  int _cardsPerPlayer = 8;
  TurnDirection _direction = TurnDirection.clockwise;
  HostingMode _hostingMode = HostingMode.mode1HostPlays;

  List<String> _effectivePlayerNames() {
    final participants = widget.lobbyParticipants;
    if (participants == null) {
      return _hostingMode == HostingMode.mode1HostPlays
          ? const <String>['A (Host)', 'B', 'C', 'D']
          : const <String>['B', 'C', 'D'];
    }
    return participants
        .where((p) => _hostingMode == HostingMode.mode1HostPlays || !p.isHost)
        .map((p) => p.name)
        .toList(growable: false);
  }

  void _startGame() {
    final players = _effectivePlayerNames();
    if (players.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Need at least 2 players to start Bluff.'),
        ),
      );
      return;
    }

    final maxCardsPerPlayer = (_deckCount * 52) ~/ players.length;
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
      playerIds: players,
      deckCount: _deckCount,
      distribution: _fixedDistribution
          ? FixedCountDistribution(cardsPerPlayer: resolvedFixed)
          : const EqualAllDistribution(),
      direction: _direction,
    );

    ref
        .read(bluffControllerProvider.notifier)
        .startNewGame(
          config: config,
          hostingMode: _hostingMode,
          localViewerId: players.first,
        );

    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const BluffGameScreen()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final players = _effectivePlayerNames();
    final safeCount = players.length < 2 ? 2 : players.length;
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
                  'Active Players (${players.length})',
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 6),
                Text(
                  players.isEmpty
                      ? 'No non-host players connected yet.'
                      : players.join(' • '),
                  style: TextStyle(
                    color: players.length >= 2
                        ? kCardClubGreen
                        : Colors.redAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _sectionCard(
            child: _stepperRow(
              label: 'Decks',
              value: '$_deckCount',
              onDecrement: _deckCount > 1
                  ? () => setState(() => _deckCount--)
                  : null,
              onIncrement: () => setState(() => _deckCount++),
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
            onPressed: players.length >= 2 ? _startGame : null,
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
