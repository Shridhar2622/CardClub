import 'dart:async';

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/lobby_models.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';

/// Waiting Lobby shown to joined players while waiting for the host to start.
class WaitingLobbyScreen extends ConsumerWidget {
  /// Creates a waiting lobby screen.
  const WaitingLobbyScreen({
    super.key,
    required this.sessionInfo,
    required this.localPlayerId,
  });

  /// Session metadata.
  final LobbySessionInfo sessionInfo;

  /// Local player ID.
  final String localPlayerId;

  void _previewMode3(BuildContext context, WidgetRef ref) {
    final ids = sessionInfo.participants.map((p) => p.name).toList();
    if (ids.length < 3) {
      ids.addAll(<String>['B', 'C'].take(3 - ids.length));
    }
    ref
        .read(bluffControllerProvider.notifier)
        .startNewGame(
          config: BluffConfig(playerIds: ids),
          hostingMode: HostingMode.mode3PlayerDevice,
          localViewerId: ids.last,
        );
    unawaited(
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const BluffGameScreen()),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Waiting Lobby'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF101010),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF262626)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'ROOM CODE',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sessionInfo.joinCode,
                      style: const TextStyle(
                        color: kCardClubGreen,
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 4,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A2414),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: kCardClubGreen),
                  ),
                  child: const Text(
                    'Connected',
                    style: TextStyle(
                      color: kCardClubGreen,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF101010),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF262626)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Players (${sessionInfo.participants.length})',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                ...sessionInfo.participants.map(
                  (p) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.circle,
                          size: 10,
                          color: p.connected ? kCardClubGreen : Colors.red,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.playerId == localPlayerId
                                ? '${p.name} (You)'
                                : p.name,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                        if (p.isHost)
                          const Text(
                            'HOST',
                            style: TextStyle(
                              color: kCardClubGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0A2414),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: kCardClubGreen.withValues(alpha: 0.6)),
            ),
            child: const Text(
              'Waiting for host to configure and start the game...',
              textAlign: TextAlign.center,
              style: TextStyle(color: kCardClubGreen, fontSize: 13),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white70,
              side: const BorderSide(color: Color(0xFF333333)),
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text('Leave Lobby'),
          ),
          if (kDebugMode) ...<Widget>[
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => _previewMode3(context, ref),
              child: const Text(
                'Dev: Preview Mode 3 Player Screen',
                style: TextStyle(color: Colors.white38, fontSize: 12),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
