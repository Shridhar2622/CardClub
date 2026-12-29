import 'dart:async';

import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_models/shared_models.dart';

class _TrackingSessionController extends SessionController {
  _TrackingSessionController(this._initial);

  final SessionUiState _initial;
  int refreshCalls = 0;

  @override
  SessionUiState build() => _initial;

  @override
  Future<void> startHosting({String hostName = 'Host'}) async {}

  @override
  Future<void> refreshHostIps() async {
    refreshCalls++;
  }

  @override
  Future<void> leaveOrCancel() async {}
}

SessionUiState _initialHostState() => SessionUiState(
  isHost: true,
  port: 8765,
  boundAddress: '0.0.0.0',
  hostIps: const [],
  selectedHostIp: '192.168.43.1',
  snapshot: BluffClientSnapshot(
    connected: true,
    sessionId: 'sess_lobby',
    playerId: 'p_1',
    reconnectToken: 'tok',
    lobby: const LobbySnapshot(
      version: 1,
      sessionId: 'sess_lobby',
      joinCode: '1234',
      hostPlayerId: 'p_1',
      gameStarted: false,
      players: [
        LobbyPlayer(
          playerId: 'p_1',
          name: 'Host',
          isHost: true,
          connected: true,
        ),
      ],
    ),
    config: const BluffSessionConfig(),
    gameStarted: false,
    publicView: null,
    privateView: null,
    gameLog: const [],
  ),
);

void main() {
  testWidgets(
    'HostLobbyScreen pauses IP timer when covered/backgrounded, refreshes once on return, and avoids duplicate timers or unrelated rebuilds',
    (tester) async {
      final controller = _TrackingSessionController(_initialHostState());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sessionControllerProvider.overrideWith(() => controller)],
          child: const MaterialApp(home: HostLobbyScreen()),
        ),
      );
      await tester.pump();

      final initialQr = tester.widget<QrImageView>(find.byType(QrImageView));

      // Active lobby ticks once per 3s.
      await tester.pump(const Duration(seconds: 3));
      expect(controller.refreshCalls, 1);

      // Unrelated gameplay update does not rebuild HostLobbyScreen / QrImageView.
      controller.state = controller.state.copyWith(
        snapshot: controller.state.snapshot!.copyWith(
          gameLog: const ['A played 1 Ace'],
        ),
      );
      await tester.pump();
      expect(
        identical(
          initialQr,
          tester.widget<QrImageView>(find.byType(QrImageView)),
        ),
        isTrue,
      );

      // Cover HostLobbyScreen with another route -> timer pauses.
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covered')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 12));
      expect(controller.refreshCalls, 1);

      // Pop back -> refreshes once immediately, then 1 periodic timer resumes.
      navigator.pop();
      await tester.pumpAndSettle();
      expect(controller.refreshCalls, 2);

      await tester.pump(const Duration(seconds: 3));
      expect(controller.refreshCalls, 3);

      // Repeated navigation cycle does not stack duplicate timers.
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covered 2')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      expect(controller.refreshCalls, 4);

      await tester.pump(const Duration(seconds: 3));
      expect(controller.refreshCalls, 5);

      // Backgrounding pauses timer; resuming refreshes once and resumes 1 timer.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      await tester.pump(const Duration(seconds: 9));
      expect(controller.refreshCalls, 5);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(controller.refreshCalls, 6);

      await tester.pump(const Duration(seconds: 3));
      expect(controller.refreshCalls, 7);

      // Disposal cancels timer cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 9));
      expect(controller.refreshCalls, 7);
    },
  );
}
