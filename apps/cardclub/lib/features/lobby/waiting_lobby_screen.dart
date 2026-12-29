import 'dart:async';

import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/room_layout.dart';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/feedback/cardclub_feedback.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Waiting Lobby shown to joined players while waiting for the host to start.
/// Automatically transitions to [BluffGameScreen] on `start_game`.
class WaitingLobbyScreen extends ConsumerStatefulWidget {
  /// Creates a waiting lobby screen.
  const WaitingLobbyScreen({super.key});

  @override
  ConsumerState<WaitingLobbyScreen> createState() => _WaitingLobbyScreenState();
}

class _WaitingLobbyScreenState extends ConsumerState<WaitingLobbyScreen> {
  bool _inGame = false;
  bool _leaving = false;

  Future<void> _leaveLobby() async {
    if (_leaving || _inGame) return;
    _leaving = true;
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _handleRoomClosed(String? message) async {
    if (_leaving) return;
    _leaving = true;
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (!mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(message ?? 'Host ended the room.')),
    );
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionControllerProvider.select((s) => s.snapshot?.lobby), (
      prev,
      next,
    ) {
      ref
          .read(cardClubFeedbackProvider.notifier)
          .emitLobbyTransition(prev, next, foreground: !_inGame);
    });
    final session = ref.watch(sessionControllerProvider);
    final snapshot = session.snapshot;
    if (snapshot?.roomClosed == true && !_inGame && !_leaving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_inGame && !_leaving) {
          unawaited(_handleRoomClosed(snapshot?.errorMessage));
        }
      });
    } else if (snapshot?.gameStarted == true &&
        snapshot?.publicView != null &&
        !_inGame &&
        !_leaving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _leaving || _inGame) return;
        final current = ref.read(sessionControllerProvider).snapshot;
        if (current?.connected != true ||
            current?.gameStarted != true ||
            current?.publicView == null ||
            current?.sessionId != snapshot?.sessionId) {
          return;
        }
        _inGame = true;
        unawaited(
          Navigator.of(context)
              .push(
                BluffRoute(
                  builder: (_) => const BluffGameScreen(isMultiplayer: true),
                ),
              )
              .then((_) {
                if (mounted) setState(() => _inGame = false);
              }),
        );
      });
    }
    final lobby = snapshot?.lobby;
    final myId = snapshot?.playerId ?? '';
    final isConnected = snapshot?.connected ?? false;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_leaveLobby());
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: const Text('Waiting Lobby'),
          actions: const [NameButton()],
          automaticallyImplyLeading: false,
        ),
        body: lobby == null
            ? const Center(
                child: CircularProgressIndicator(color: kCardClubGreen),
              )
            : RoomBody(
                action: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!isConnected) ...<Widget>[
                      if (session.isReconnecting)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A160B),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Colors.amberAccent.withValues(alpha: 0.4),
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.amberAccent,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Reconnecting…',
                                style: TextStyle(
                                  color: Colors.amberAccent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ElevatedButton(
                          onPressed: session.isBusy
                              ? null
                              : () => ref
                                    .read(sessionControllerProvider.notifier)
                                    .reconnect(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: kCardClubGreen,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Reconnect to Host',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      const SizedBox(height: 12),
                    ],
                    OutlinedButton(
                      onPressed: _leaveLobby,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: const BorderSide(color: Color(0xFF292929)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Leave Lobby'),
                    ),
                  ],
                ),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF091A13),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF193C2C)),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'ROOM CODE',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              lobby.joinCode,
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
                            color: isConnected
                                ? const Color(0xFF0A2414)
                                : const Color(0xFF3A0D0D),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isConnected
                                  ? kCardClubGreen
                                  : Colors.redAccent,
                            ),
                          ),
                          child: Text(
                            isConnected ? 'Connected' : 'Disconnected',
                            style: TextStyle(
                              color: isConnected
                                  ? kCardClubGreen
                                  : Colors.redAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isConnected)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(() {
                        final hostName = lobby.players
                            .where((p) => p.isHost)
                            .firstOrNull
                            ?.name;
                        if (hostName == null || hostName.trim().isEmpty) {
                          return 'Waiting for host to start the game…';
                        }
                        return 'Waiting for $hostName to start the game…';
                      }(), style: const TextStyle(color: Colors.white70)),
                    ),
                  const SizedBox(height: 24),
                  RoomRoster(players: lobby.players, myId: myId),
                ],
              ),
      ),
    );
  }
}
