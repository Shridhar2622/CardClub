import 'dart:async';

import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/lobby/waiting_lobby_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

class _LobbyTransport implements GameTransport {
  _LobbyTransport({required this.onJoin, this.failConnect = false});

  final void Function(_LobbyTransport t, ProtocolEnvelope env) onJoin;
  final bool failConnect;

  final _incoming = StreamController<ProtocolEnvelope>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  bool _connected = true;

  @override
  Stream<ProtocolEnvelope> get incoming => _incoming.stream;

  @override
  Stream<bool> get connectionChanges => _conn.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> send(ProtocolEnvelope envelope) async {
    if (envelope.type == 'join') {
      if (failConnect) {
        disconnect();
        return;
      }
      onJoin(this, envelope);
    }
  }

  void push(ProtocolEnvelope envelope) {
    if (!_incoming.isClosed) _incoming.add(envelope);
  }

  void disconnect() {
    _connected = false;
    if (!_conn.isClosed) _conn.add(false);
  }

  @override
  Future<void> close() async {
    _connected = false;
    unawaited(_incoming.close());
    unawaited(_conn.close());
  }
}

void main() {
  testWidgets(
    'HOME.2: HostLobbyScreen uses generic Choose Game button, guards duplicate taps, prevents invalid player-count start, and preserves room on return',
    (tester) async {
      await tester.runAsync(() async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: HostLobbyScreen(hostName: 'HostA')),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        expect(find.text('Host Lobby'), findsOneWidget);
        expect(find.text('Choose Game'), findsOneWidget);
        expect(find.text('Configure Game'), findsNothing);
        expect(find.text('Bluff'), findsNothing);

        final roomCode = container
            .read(sessionControllerProvider)
            .snapshot!
            .lobby!
            .joinCode;
        expect(find.text(roomCode), findsOneWidget);

        // Duplicate rapid taps on Choose Game push only one GameLibraryScreen.
        await tester.tap(find.text('Choose Game'));
        await tester.tap(find.text('Choose Game'), warnIfMissed: false);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bluff'));
        await tester.pumpAndSettle();
        expect(find.byType(CreateBluffGameScreen), findsOneWidget);

        // With only 1 player (host), Start Game is disabled.
        final startBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Start Game'),
        );
        expect(startBtn.onPressed, isNull);

        // Returning from CreateBluffGameScreen to HostLobbyScreen preserves room code and host.
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(HostLobbyScreen), findsOneWidget);
        expect(find.text(roomCode), findsOneWidget);
        expect(find.text('HostA'), findsOneWidget);
      });
    },
  );

  testWidgets(
    'HOME.2: late join updates setup eligibility immediately and WaitingLobbyScreen shows host identity, reconnect, and Android Back',
    (tester) async {
      await tester.runAsync(() async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        var lobbyVer = 1;
        var allowReconnect = false;
        late _LobbyTransport active;

        void emitLobby(_LobbyTransport t, ProtocolEnvelope env) {
          t.push(
            ProtocolEnvelope(
              v: 1,
              type: 'joined',
              seq: env.seq,
              sessionId: 'sess_home2',
              playerId: 'p_1',
              payload: const {'reconnectToken': 'tok_1', 'rejoined': false},
            ),
          );
          t.push(
            ProtocolEnvelope(
              v: 1,
              type: 'lobby_update',
              seq: 1,
              sessionId: 'sess_home2',
              playerId: 'p_1',
              payload: LobbySnapshot(
                version: lobbyVer++,
                sessionId: 'sess_home2',
                joinCode: '7788',
                hostPlayerId: 'host',
                gameStarted: false,
                players: const [
                  LobbyPlayer(
                    playerId: 'host',
                    name: 'Shridhar',
                    isHost: true,
                    connected: true,
                  ),
                  LobbyPlayer(
                    playerId: 'p_1',
                    name: 'Guest',
                    isHost: false,
                    connected: true,
                  ),
                ],
              ).toPayloadJson(),
            ),
          );
        }

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final ctrl = container.read(sessionControllerProvider.notifier);
        ctrl.setReconnectTimingForTesting(
          backoffDelays: const [Duration(milliseconds: 15)],
        );

        await ctrl.joinRemote(
          playerName: 'Guest',
          hostIp: '127.0.0.1',
          joinCode: '7788',
          transport: active = _LobbyTransport(onJoin: emitLobby),
          reconnectTransportFactory: () async =>
              _LobbyTransport(onJoin: emitLobby, failConnect: !allowReconnect),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: WaitingLobbyScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('7788'), findsOneWidget);
        expect(
          find.text('Waiting for Shridhar to start the game…'),
          findsOneWidget,
        );
        expect(find.text('Shridhar'), findsOneWidget);

        // Disconnect triggers automatic Reconnecting… then Reconnect to Host.
        active.disconnect();
        await Future<void>.delayed(const Duration(milliseconds: 2));
        await tester.pump();
        expect(find.text('Reconnecting…'), findsOneWidget);

        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
        expect(find.text('Reconnect to Host'), findsOneWidget);

        allowReconnect = true;
        await tester.tap(find.text('Reconnect to Host'));
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await tester.pumpAndSettle();
        expect(
          find.text('Waiting for Shridhar to start the game…'),
          findsOneWidget,
        );

        // Android Back / PopScope leaves cleanly.
        await tester.binding.handlePopRoute();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pumpAndSettle();
        expect(container.read(sessionControllerProvider).snapshot, isNull);
      });
    },
  );
}
