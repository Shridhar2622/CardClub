import 'dart:async';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/bluff_rules_screen.dart';
import 'package:cardclub/features/lobby/bot_setup_screen.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/game_catalog.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/role_select/home_card_fan.dart';
import 'package:material_ui/material_ui.dart';

/// Explore-mode game details screen with offline bots, rules, and friend hosting.
class GameDetailsScreen extends StatefulWidget {
  /// Creates the game details screen for [game].
  const GameDetailsScreen({super.key, required this.game});

  /// Selected game metadata.
  final CardGameInfo game;

  @override
  State<GameDetailsScreen> createState() => _GameDetailsScreenState();
}

class _GameDetailsScreenState extends State<GameDetailsScreen> {
  bool _navigating = false;

  Future<void> _push(Route<void> route) async {
    if (_navigating) return;
    _navigating = true;
    try {
      await Navigator.of(context).push(route);
    } finally {
      _navigating = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final game = widget.game;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(game.title),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: HomeCardFan(
                      cardWidth: 58,
                      cards: game.previewCards,
                      cascade: game.cascadePreview,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: <Widget>[
                      Text(
                        game.title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0A2414),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: kCardClubGreen.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          game.playerSummary,
                          style: const TextStyle(
                            color: kCardClubGreen,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    game.fullDescription,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFA1A1AA),
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 28),
                  ElevatedButton.icon(
                    onPressed: () => unawaited(
                      _push(BluffRoute(builder: (_) => const BotSetupScreen())),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: kCardClubGreen,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.smart_toy_outlined),
                    label: const Text(
                      'Play with Bots',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => unawaited(
                      _push(
                        MaterialPageRoute<void>(
                          builder: (_) => const BluffRulesScreen(),
                        ),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Color(0xFF292929)),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text(
                      'How to Play',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => unawaited(
                      _push(
                        BluffRoute(
                          builder: (_) => HostLobbyScreen(
                            hostName: displayName.value,
                            preselectedGameId: game.id,
                          ),
                        ),
                      ),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: kCardClubGreen,
                      backgroundColor: const Color(0xFF121212),
                      side: const BorderSide(color: Color(0xFF292929)),
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.wifi_tethering),
                    label: const Text(
                      'Play with Friends',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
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
}
