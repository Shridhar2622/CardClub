import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Shared room layout keeps the main action reachable below a scrolling list.
class RoomBody extends StatelessWidget {
  const RoomBody({super.key, required this.children, required this.action});
  final List<Widget> children;
  final Widget action;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: children,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
              child: action,
            ),
          ],
        ),
      ),
    ),
  );
}

/// The same authoritative roster is shown to hosts and guests.
class RoomRoster extends StatelessWidget {
  const RoomRoster({super.key, required this.players, this.myId});
  final List<LobbyPlayer> players;
  final String? myId;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Connected Players (${players.where((p) => p.connected).length})',
        style: const TextStyle(
          color: Colors.white70,
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
      ),
      const SizedBox(height: 8),
      for (final player in players)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(
                player.connected ? Icons.circle : Icons.wifi_off_rounded,
                color: player.connected ? kCardClubGreen : Colors.orangeAccent,
                size: player.connected ? 9 : 14,
                semanticLabel: player.connected ? 'Online' : 'Disconnected',
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Tooltip(
                  message: player.name,
                  child: Text(
                    player.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: player.connected ? Colors.white : Colors.white54,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
              if (player.isHost || player.playerId == myId)
                Text(
                  player.isHost ? 'Host' : 'You',
                  style: const TextStyle(
                    color: kCardClubGreen,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
    ],
  );
}
