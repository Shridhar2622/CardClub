import 'dart:async';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/game_catalog.dart';
import 'package:cardclub/features/lobby/game_details_screen.dart';
import 'package:cardclub/features/role_select/home_card_fan.dart';
import 'package:material_ui/material_ui.dart';

/// Reusable game library shared by multiplayer host selection and Explore Games.
class GameLibraryScreen extends StatefulWidget {
  /// Creates the game library screen for [entryContext].
  const GameLibraryScreen({super.key, required this.entryContext});

  /// Determines whether tapping a game opens setup or game details.
  final GameLibraryContext entryContext;

  @override
  State<GameLibraryScreen> createState() => _GameLibraryScreenState();
}

class _GameLibraryScreenState extends State<GameLibraryScreen> {
  bool _opening = false;

  Future<void> _selectGame(CardGameInfo game) async {
    if (_opening) return;
    _opening = true;
    try {
      if (widget.entryContext == GameLibraryContext.multiplayer) {
        await Navigator.of(context).pushReplacement(
          BluffRoute(
            builder: (_) => const CreateBluffGameScreen(isMultiplayer: true),
          ),
        );
      } else {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => GameDetailsScreen(game: game),
          ),
        );
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMultiplayer = widget.entryContext == GameLibraryContext.multiplayer;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(isMultiplayer ? 'Choose Game' : 'Explore Games'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              itemCount: GameCatalog.games.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final game = GameCatalog.games[index];
                return _GameLibraryCard(
                  game: game,
                  onTap: () => unawaited(_selectGame(game)),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _GameLibraryCard extends StatelessWidget {
  const _GameLibraryCard({required this.game, required this.onTap});

  final CardGameInfo game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF121212),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Color(0xFF292929)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              HomeCardFan(
                cardWidth: 34,
                cards: game.previewCards,
                cascade: game.cascadePreview,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          game.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0A2414),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: kCardClubGreen.withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            game.playerSummary,
                            style: const TextStyle(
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
                      game.shortDescription,
                      style: const TextStyle(
                        color: Color(0xFFA1A1AA),
                        fontSize: 13,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: Color(0xFFA1A1AA)),
            ],
          ),
        ),
      ),
    );
  }
}
