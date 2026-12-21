import 'dart:async';
import 'dart:math';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/bot_match_runner.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Setup screen for Offline Bot Mode and Fast Test Mode.
class BotSetupScreen extends ConsumerStatefulWidget {
  /// Creates the bot setup screen.
  const BotSetupScreen({super.key});

  @override
  ConsumerState<BotSetupScreen> createState() => _BotSetupScreenState();
}

class _BotSetupScreenState extends ConsumerState<BotSetupScreen> {
  int _playerCount = 4;
  int _deckCount = 1;
  bool _fixedDistribution = false;
  int _cardsPerPlayer = 8;
  TurnDirection _direction = TurnDirection.clockwise;
  BotSpeed _speed = BotSpeed.normal;
  BotDifficulty _difficulty = BotDifficulty.normal;
  bool _showTestPanel = false;
  bool _startPaused = false;
  bool _spectator = false;
  final TextEditingController _seedController = TextEditingController();

  @override
  void dispose() {
    _seedController.dispose();
    super.dispose();
  }

  void _startMatch() {
    final players = BotMatchRunner.buildPlayerNames(
      _playerCount,
      spectator: _spectator,
    );
    final totalCards = _deckCount * 52;
    if (totalCards < players.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Increase deck count for this many players.'),
        ),
      );
      return;
    }

    final maxCards = totalCards ~/ players.length;
    final resolvedFixed = _cardsPerPlayer.clamp(1, maxCards);
    final parsedSeed = int.tryParse(_seedController.text.trim());
    final seed = parsedSeed ?? Random().nextInt(100000);

    final config = BluffConfig(
      playerIds: players,
      deckCount: _deckCount,
      distribution: _fixedDistribution
          ? FixedCountDistribution(cardsPerPlayer: resolvedFixed)
          : const EqualAllDistribution(),
      direction: _direction,
    );

    ref
        .read(botMatchProvider.notifier)
        .startMatch(
          config: config,
          speed: _speed,
          difficulty: _difficulty,
          seed: seed,
          spectator: _spectator,
          startPaused: (kDebugMode || _spectator) && _startPaused,
        );

    unawaited(
      Navigator.of(context).pushReplacement(
        BluffRoute(
          builder: (_) => const BluffGameScreen(isBotMode: true),
        ),
      ),
    );
  }

  void _launchScenario(BotDebugScenario scenario) {
    ref.read(botMatchProvider.notifier).loadDebugScenario(scenario);
    unawaited(
      Navigator.of(context).pushReplacement(
        BluffRoute(
          builder: (_) => const BluffGameScreen(isBotMode: true),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roster = BotMatchRunner.buildPlayerNames(
      _playerCount,
      spectator: _spectator,
    );
    final maxFixed = ((_deckCount * 52) ~/ roster.length).clamp(1, 52);
    if (_cardsPerPlayer > maxFixed) {
      _cardsPerPlayer = maxFixed;
    }

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Play with Bots'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          _sectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Spectator Mode',
                    style: TextStyle(color: Colors.white),
                  ),
                  subtitle: const Text(
                    'Watch bots play on the Master Table',
                    style: TextStyle(color: Colors.white70),
                  ),
                  value: _spectator,
                  activeThumbColor: kCardClubGreen,
                  onChanged: (v) => setState(() {
                    _spectator = v;
                    _startPaused = false;
                  }),
                ),
                _stepperRow(
                  label: 'Players',
                  value: '$_playerCount',
                  onDecrement: _playerCount > 2
                      ? () => setState(() => _playerCount--)
                      : null,
                  onIncrement: () => setState(() => _playerCount++),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: roster
                      .map(
                        (name) => Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: name == 'You'
                                ? const Color(0xFF0A2414)
                                : const Color(0xFF161616),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: name == 'You'
                                  ? kCardClubGreen
                                  : const Color(0xFF333333),
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                name,
                                style: TextStyle(
                                  color: name == 'You'
                                      ? kCardClubGreen
                                      : Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (name != 'You')
                                Text(
                                  BotPersonality.forSeat(
                                    roster.indexOf(name) - (_spectator ? 0 : 1),
                                  ).label,
                                  style: const TextStyle(
                                    color: kCardClubGreen,
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      )
                      .toList(growable: false),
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
                  'Game Speed',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: <Widget>[
                    _choiceChip(
                      label: 'Normal',
                      selected: _speed == BotSpeed.normal,
                      onTap: () => setState(() => _speed = BotSpeed.normal),
                    ),
                    _choiceChip(
                      label: 'Fast',
                      selected: _speed == BotSpeed.fast,
                      onTap: () => setState(() => _speed = BotSpeed.fast),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Bot difficulty',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final level in BotDifficulty.values)
                      _choiceChip(
                        label: level.label,
                        selected: _difficulty == level,
                        onTap: () => setState(() => _difficulty = level),
                      ),
                  ],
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
          if (kDebugMode || _spectator) ...<Widget>[
            const SizedBox(height: 10),
            _sectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  InkWell(
                    onTap: () =>
                        setState(() => _showTestPanel = !_showTestPanel),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            _spectator
                                ? 'Replay seed and start options'
                                : 'Fast Test Mode (Dev Only)',
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        Icon(
                          _showTestPanel
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          color: Colors.amberAccent,
                        ),
                      ],
                    ),
                  ),
                  if (_showTestPanel) ...<Widget>[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _seedController,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Deterministic Seed (optional)',
                        labelStyle: TextStyle(color: Colors.white60),
                        enabledBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: Color(0xFF333333)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderSide: BorderSide(color: kCardClubGreen),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Start Paused (manual bot step)',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                      ),
                      value: _startPaused,
                      activeThumbColor: kCardClubGreen,
                      onChanged: (v) => setState(() => _startPaused = v),
                    ),
                    if (kDebugMode && !_spectator) ...[
                      const SizedBox(height: 6),
                      const Text(
                        'Quick Debug Scenarios:',
                        style: TextStyle(color: Colors.white60, fontSize: 12),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          _scenarioBtn(
                            'Bluff Challenge',
                            BotDebugScenario.bluffChallenge,
                          ),
                          _scenarioBtn(
                            'Truthful Challenge',
                            BotDebugScenario.truthfulChallenge,
                          ),
                          _scenarioBtn(
                            'Large Pile',
                            BotDebugScenario.largePile,
                          ),
                          _scenarioBtn(
                            'All Pass',
                            BotDebugScenario.consecutivePasses,
                          ),
                          _scenarioBtn(
                            'Final-Card Window',
                            BotDebugScenario.finalCardWindow,
                          ),
                          _scenarioBtn(
                            'Winner',
                            BotDebugScenario.winnerDeclared,
                          ),
                          _scenarioBtn(
                            'All 13 ranks',
                            BotDebugScenario.allRanks,
                          ),
                          _scenarioBtn(
                            'Collect 30 cards',
                            BotDebugScenario.collectThirty,
                          ),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _startMatch,
            style: ElevatedButton.styleFrom(
              backgroundColor: kCardClubGreen,
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(
              _spectator ? 'Watch Game' : 'Start Game',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _scenarioBtn(String label, BotDebugScenario scenario) {
    return OutlinedButton(
      onPressed: () => _launchScenario(scenario),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white70,
        side: const BorderSide(color: Color(0xFF333333)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      child: Text(label, style: const TextStyle(fontSize: 11)),
    );
  }

  Widget _sectionCard({required Widget child}) {
    return Ink(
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
