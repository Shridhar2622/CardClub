import 'dart:async';

import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/room_layout.dart';

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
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
  bool _navigatedToGame = false;
  bool _leaving = false;

  Future<void> _leaveLobby() async {
    if (_leaving || _navigatedToGame) return;
    _leaving = true;
    await ref.read(sessionControllerProvider.notifier).leaveOrCancel();
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionControllerProvider);
    final snapshot = session.snapshot;
    if (snapshot?.publicView != null && !_navigatedToGame && !_leaving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _leaving || _navigatedToGame) return;
        final current = ref.read(sessionControllerProvider).snapshot;
        if (current?.connected != true ||
            current?.publicView == null ||
            current?.sessionId != snapshot?.sessionId) {
          return;
        }
        _navigatedToGame = true;
        unawaited(
          Navigator.of(context).pushReplacement(
            BluffRoute(
              builder: (_) => const BluffGameScreen(isMultiplayer: true),
            ),
          ),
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
                        side: const BorderSide(color: Color(0xFF333333)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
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
                    const Padding(
                      padding: EdgeInsets.only(top: 12),
                      child: Text(
                        'Waiting for the host to start',
                        style: TextStyle(color: Colors.white70),
                      ),
                    ),
                  const SizedBox(height: 24),
                  RoomRoster(players: lobby.players, myId: myId),
                ],
              ),
      ),
    );
  }
}
