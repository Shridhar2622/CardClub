import 'dart:async';

import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

class _ControllableTransport implements GameTransport {
  _ControllableTransport({required this.onJoin, this.failConnect = false});

  final void Function(_ControllableTransport t, ProtocolEnvelope joinEnvelope)
  onJoin;
  final bool failConnect;

  final _incoming = StreamController<ProtocolEnvelope>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  final List<ProtocolEnvelope> sent = <ProtocolEnvelope>[];
  bool _connected = true;

  @override
  Stream<ProtocolEnvelope> get incoming => _incoming.stream;

  @override
  Stream<bool> get connectionChanges => _conn.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> send(ProtocolEnvelope envelope) async {
    sent.add(envelope);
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

BluffState _twoPlayerState() => BluffEngine.fromHands(
  playerIds: const ['host', 'p_1'],
  direction: TurnDirection.clockwise,
  hands: {
    'host': const [
      PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'h1'),
      PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'h2'),
    ],
    'p_1': const [
      PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'g1'),
      PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'g2'),
    ],
  },
);

void _emitFullMatchJoin(
  _ControllableTransport t,
  ProtocolEnvelope joinEnv,
  BluffState state, {
  required int lobbyVersion,
  required int stateVersion,
  int matchNumber = 1,
  String cardBackId = 'back_03',
  bool includeState = true,
}) {
  t.push(
    ProtocolEnvelope(
      v: 1,
      type: 'joined',
      seq: joinEnv.seq,
      sessionId: 'sess_auto',
      playerId: 'p_1',
      payload: const {'reconnectToken': 'tok_p1', 'rejoined': true},
    ),
  );
  t.push(
    ProtocolEnvelope(
      v: 1,
      type: 'lobby_update',
      seq: 1,
      sessionId: 'sess_auto',
      playerId: 'p_1',
      payload: LobbySnapshot(
        version: lobbyVersion,
        sessionId: 'sess_auto',
        joinCode: '4321',
        hostPlayerId: 'host',
        gameStarted: true,
        players: const [
          LobbyPlayer(
            playerId: 'host',
            name: 'Host',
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
  t.push(
    ProtocolEnvelope(
      v: 1,
      type: 'config_update',
      seq: 2,
      sessionId: 'sess_auto',
      playerId: 'p_1',
      payload: BluffSessionConfig(
        version: lobbyVersion,
        cardBackId: cardBackId,
      ).toJson(),
    ),
  );
  if (includeState) _sendState(t, state, stateVersion, matchNumber);
}

void _sendState(
  _ControllableTransport t,
  BluffState state,
  int stateVersion,
  int matchNumber,
) {
  t.push(
    ProtocolEnvelope(
      v: 1,
      type: 'state_update',
      seq: 3,
      sessionId: 'sess_auto',
      playerId: 'p_1',
      payload: {
        'version': stateVersion,
        'gameStarted': true,
        'matchNumber': matchNumber,
        'publicView': state.publicView().toJson(),
        'privateView': state.viewFor('p_1').toJson(),
        'gameLog': const <String>[],
      },
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final drop in [true, false]) {
    test(
      'incomplete rejoin closes on ${drop ? "disconnect" : "timeout"} and ignores late state',
      () async {
        final client = BluffSessionClient(
          playerName: 'Guest',
          joinCode: '4321',
        );
        addTearDown(client.dispose);
        final state = _twoPlayerState();
        final transport = _ControllableTransport(
          onJoin: (t, env) {
            _emitFullMatchJoin(
              t,
              env,
              state,
              lobbyVersion: 1,
              stateVersion: 1,
              includeState: false,
            );
            if (drop) scheduleMicrotask(t.disconnect);
          },
        );
        await expectLater(
          client.connect(
            transport: transport,
            timeout: const Duration(milliseconds: 100),
          ),
          throwsA(drop ? isA<StateError>() : isA<TimeoutException>()),
        );
        expect(transport.isConnected, isFalse);
        _sendState(transport, state, 1, 1);
        await Future<void>.delayed(Duration.zero);
        expect(client.currentSnapshot.connected, isFalse);
        expect(client.currentSnapshot.publicView, isNull);
      },
    );
  }

  test('1. temporary disconnect recovers with exponential backoff and preserves hand & cardBackId', () async {
    final state = _twoPlayerState();
    var lobbyVer = 1;
    var stateVer = 1;
    late _ControllableTransport initial;
    var attempt = 0;

    initial = _ControllableTransport(
      onJoin: (t, env) => _emitFullMatchJoin(
        t,
        env,
        state,
        lobbyVersion: lobbyVer++,
        stateVersion: stateVer++,
      ),
    );

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ctrl = container.read(sessionControllerProvider.notifier);
    ctrl.setReconnectTimingForTesting(
      backoffDelays: const [
        Duration(milliseconds: 30),
        Duration(milliseconds: 60),
        Duration(milliseconds: 120),
      ],
    );

    final joined = await ctrl.joinRemote(
      playerName: 'Guest',
      hostIp: '127.0.0.1',
      joinCode: '4321',
      transport: initial,
      reconnectTransportFactory: () async {
        attempt++;
        if (attempt == 1) {
          return _ControllableTransport(onJoin: (_, _) {}, failConnect: true);
        }
        return _ControllableTransport(
          onJoin: (t, env) => _emitFullMatchJoin(
            t,
            env,
            state,
            lobbyVersion: lobbyVer++,
            stateVersion: stateVer++,
          ),
        );
      },
    );
    expect(joined, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      container.read(sessionControllerProvider).snapshot?.connected,
      isTrue,
    );

    // Unexpected drop triggers reconnecting phase.
    initial.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      container.read(sessionControllerProvider).reconnectPhase,
      ReconnectPhase.reconnecting,
    );

    // Attempt 1 at ~30ms fails; attempt 2 at ~90ms succeeds.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(attempt, 2);
    final recovered = container.read(sessionControllerProvider);
    expect(recovered.reconnectPhase, ReconnectPhase.idle);
    expect(recovered.snapshot?.connected, isTrue);
    expect(recovered.snapshot?.config?.cardBackId, 'back_03');
    expect(
      recovered.snapshot?.privateView?.hand.map((c) => c.cardId).toList(),
      const ['g1', 'g2'],
    );
  });

  test('2. exhausted retries transition to exhausted and manual Retry recovers cleanly', () async {
    final state = _twoPlayerState();
    var lobbyVer = 1;
    var stateVer = 1;
    var allowSuccess = false;
    var attempts = 0;

    final initial = _ControllableTransport(
      onJoin: (t, env) => _emitFullMatchJoin(
        t,
        env,
        state,
        lobbyVersion: lobbyVer++,
        stateVersion: stateVer++,
      ),
    );

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ctrl = container.read(sessionControllerProvider.notifier);
    ctrl.setReconnectTimingForTesting(
      backoffDelays: const [
        Duration(milliseconds: 15),
        Duration(milliseconds: 25),
        Duration(milliseconds: 35),
        Duration(milliseconds: 45),
        Duration(milliseconds: 55),
      ],
    );

    await ctrl.joinRemote(
      playerName: 'Guest',
      hostIp: '127.0.0.1',
      joinCode: '4321',
      transport: initial,
      reconnectTransportFactory: () async {
        attempts++;
        if (!allowSuccess) {
          return _ControllableTransport(onJoin: (_, _) {}, failConnect: true);
        }
        return _ControllableTransport(
          onJoin: (t, env) => _emitFullMatchJoin(
            t,
            env,
            state,
            lobbyVersion: lobbyVer++,
            stateVersion: stateVer++,
          ),
        );
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    initial.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 260));

    expect(attempts, 5);
    expect(
      container.read(sessionControllerProvider).reconnectPhase,
      ReconnectPhase.exhausted,
    );

    // Manual Retry now succeeds.
    allowSuccess = true;
    await ctrl.reconnect();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      container.read(sessionControllerProvider).reconnectPhase,
      ReconnectPhase.idle,
    );
    expect(
      container.read(sessionControllerProvider).snapshot?.connected,
      isTrue,
    );
  });

  test(
    '3. definitive rejection (INVALID_RECONNECT) stops retries immediately',
    () async {
      final state = _twoPlayerState();
      var attempts = 0;
      final initial = _ControllableTransport(
        onJoin: (t, env) =>
            _emitFullMatchJoin(t, env, state, lobbyVersion: 1, stateVersion: 1),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(sessionControllerProvider.notifier);
      ctrl.setReconnectTimingForTesting(
        backoffDelays: const [
          Duration(milliseconds: 20),
          Duration(milliseconds: 40),
          Duration(milliseconds: 80),
        ],
      );

      await ctrl.joinRemote(
        playerName: 'Guest',
        hostIp: '127.0.0.1',
        joinCode: '4321',
        transport: initial,
        reconnectTransportFactory: () async {
          attempts++;
          return _ControllableTransport(
            onJoin: (t, env) {
              t.push(
                ProtocolEnvelope(
                  v: 1,
                  type: 'error',
                  seq: env.seq,
                  sessionId: 'sess_auto',
                  playerId: 'p_1',
                  payload: const {
                    'code': 'INVALID_RECONNECT',
                    'message': 'Session expired.',
                  },
                ),
              );
            },
          );
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      initial.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(attempts, 1);
      expect(
        container.read(sessionControllerProvider).reconnectPhase,
        ReconnectPhase.exhausted,
      );
    },
  );

  test(
    '4. intentional leave cancels retry timers and prevents reconnection',
    () async {
      final state = _twoPlayerState();
      var attempts = 0;
      final initial = _ControllableTransport(
        onJoin: (t, env) =>
            _emitFullMatchJoin(t, env, state, lobbyVersion: 1, stateVersion: 1),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(sessionControllerProvider.notifier);
      ctrl.setReconnectTimingForTesting(
        backoffDelays: const [Duration(milliseconds: 40)],
      );

      await ctrl.joinRemote(
        playerName: 'Guest',
        hostIp: '127.0.0.1',
        joinCode: '4321',
        transport: initial,
        reconnectTransportFactory: () async {
          attempts++;
          return _ControllableTransport(onJoin: (_, _) {}, failConnect: true);
        },
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      initial.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(
        container.read(sessionControllerProvider).reconnectPhase,
        ReconnectPhase.reconnecting,
      );

      await ctrl.leaveOrCancel();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(attempts, 0);
      expect(
        container.read(sessionControllerProvider).reconnectPhase,
        ReconnectPhase.idle,
      );
    },
  );

  test('5. lifecycle background suspends retries and repeated resume recovers once if disconnected, never if healthy', () async {
    final state = _twoPlayerState();
    var lobbyVer = 1;
    var stateVer = 1;
    var attempts = 0;

    final initial = _ControllableTransport(
      onJoin: (t, env) => _emitFullMatchJoin(
        t,
        env,
        state,
        lobbyVersion: lobbyVer++,
        stateVersion: stateVer++,
      ),
    );

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ctrl = container.read(sessionControllerProvider.notifier);
    ctrl.setReconnectTimingForTesting(
      backoffDelays: const [Duration(milliseconds: 20)],
    );

    await ctrl.joinRemote(
      playerName: 'Guest',
      hostIp: '127.0.0.1',
      joinCode: '4321',
      transport: initial,
      reconnectTransportFactory: () async {
        attempts++;
        return _ControllableTransport(
          onJoin: (t, env) => _emitFullMatchJoin(
            t,
            env,
            state,
            lobbyVersion: lobbyVer++,
            stateVersion: stateVer++,
          ),
        );
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    // Stay backgrounded longer than the entire foreground retry budget.
    ctrl.setReconnectTimingForTesting(
      backoffDelays: const [Duration(milliseconds: 20)],
      recoveryBudget: const Duration(milliseconds: 250),
    );
    ctrl.setAppBackgrounded(true);
    initial.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 320));
    expect(attempts, 0);

    // Resume triggers immediate recovery.
    ctrl.setAppBackgrounded(false);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(attempts, 1);
    expect(
      container.read(sessionControllerProvider).snapshot?.connected,
      isTrue,
    );

    // Repeated background/resume on a healthy connection must NOT reconnect.
    ctrl.setAppBackgrounded(true);
    ctrl.setAppBackgrounded(false);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(attempts, 1);
  });

  test('6 & 7. disconnect during pending action does not resubmit; same match preserves diagnostics; missed rematch resets diagnostics', () async {
    final state = _twoPlayerState();
    var lobbyVer = 1;
    var stateVer = 1;
    var nextMatchNumber = 1;
    late _ControllableTransport current;

    final initial = _ControllableTransport(
      onJoin: (t, env) {
        current = t;
        _emitFullMatchJoin(
          t,
          env,
          state,
          lobbyVersion: lobbyVer++,
          stateVersion: stateVer++,
          matchNumber: nextMatchNumber,
        );
      },
    );

    final container = ProviderContainer();
    addTearDown(container.dispose);
    final ctrl = container.read(sessionControllerProvider.notifier);
    ctrl.setReconnectTimingForTesting(
      backoffDelays: const [Duration(milliseconds: 20)],
    );
    latencyDiagnostics.setEnabled(true);
    addTearDown(() => latencyDiagnostics.setEnabled(false));

    await ctrl.joinRemote(
      playerName: 'Guest',
      hostIp: '127.0.0.1',
      joinCode: '4321',
      transport: initial,
      reconnectTransportFactory: () async => _ControllableTransport(
        onJoin: (t, env) {
          current = t;
          _emitFullMatchJoin(
            t,
            env,
            state,
            lobbyVersion: lobbyVer++,
            stateVersion: stateVer++,
            matchNumber: nextMatchNumber,
          );
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    latencyDiagnostics.recordActionConfirmedUs('play_cards', 5000);
    expect(latencyDiagnostics.totalSamples, 1);

    // Pending action cleared on disconnect and NOT resubmitted after reconnect.
    await ctrl.sendAction(const PassAction(playerId: 'p_1'));
    expect(ctrl.pendingMove.value, isNotNull);

    current.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(ctrl.pendingMove.value, isNull);

    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(
      container.read(sessionControllerProvider).snapshot?.connected,
      isTrue,
    );
    expect(current.sent.where((e) => e.type == 'action'), isEmpty);
    expect(latencyDiagnostics.totalSamples, 1);

    // Now simulate missed rematch (matchNumber: 2) on next reconnect.
    nextMatchNumber = 2;
    current.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 80));

    final rematchSnap = container.read(sessionControllerProvider).snapshot!;
    expect(rematchSnap.matchNumber, 2);
    expect(latencyDiagnostics.activeMatchNumber, 2);
    expect(latencyDiagnostics.totalSamples, 0);
  });

  test(
    '8. stale connection callbacks from superseded transport are ignored',
    () async {
      final state = _twoPlayerState();
      var lobbyVer = 1;
      var stateVer = 1;

      final initial = _ControllableTransport(
        onJoin: (t, env) => _emitFullMatchJoin(
          t,
          env,
          state,
          lobbyVersion: lobbyVer++,
          stateVersion: stateVer++,
        ),
      );

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final ctrl = container.read(sessionControllerProvider.notifier);
      ctrl.setReconnectTimingForTesting(
        backoffDelays: const [Duration(milliseconds: 20)],
      );

      await ctrl.joinRemote(
        playerName: 'Guest',
        hostIp: '127.0.0.1',
        joinCode: '4321',
        transport: initial,
        reconnectTransportFactory: () async => _ControllableTransport(
          onJoin: (t, env) => _emitFullMatchJoin(
            t,
            env,
            state,
            lobbyVersion: lobbyVer++,
            stateVersion: stateVer++,
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      initial.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(
        container.read(sessionControllerProvider).snapshot?.connected,
        isTrue,
      );

      // Late disconnect on superseded transport does not affect healthy replacement.
      initial.disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(sessionControllerProvider).snapshot?.connected,
        isTrue,
      );
      expect(
        container.read(sessionControllerProvider).reconnectPhase,
        ReconnectPhase.idle,
      );
    },
  );

  test(
    '9. active-match connect waits for fresh state_update before completing',
    () async {
      final state = _twoPlayerState();
      late _ControllableTransport transport;
      transport = _ControllableTransport(
        onJoin: (t, env) => _emitFullMatchJoin(
          t,
          env,
          state,
          lobbyVersion: 1,
          stateVersion: 1,
          includeState: false,
        ),
      );
      addTearDown(transport.close);

      final client = BluffSessionClient(playerName: 'Guest', joinCode: '4321');
      addTearDown(client.dispose);

      var completed = false;
      final future = client.connect(transport: transport).then((_) {
        completed = true;
      });
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(completed, isFalse);
      expect(client.currentSnapshot.connected, isFalse);
      await expectLater(
        client.sendAction(const PassAction(playerId: 'p_1')),
        throwsStateError,
      );

      // Delivering state_update completes the active-match rejoin.
      transport.push(
        ProtocolEnvelope(
          v: 1,
          type: 'state_update',
          seq: 4,
          sessionId: 'sess_auto',
          playerId: 'p_1',
          payload: {
            'version': 1,
            'gameStarted': true,
            'matchNumber': 1,
            'publicView': state.publicView().toJson(),
            'privateView': state.viewFor('p_1').toJson(),
            'gameLog': const <String>[],
          },
        ),
      );
      await future;
      expect(completed, isTrue);
      expect(client.currentSnapshot.publicView, isNotNull);
    },
  );

  testWidgets(
    '10. BluffGameScreen shows Reconnecting… + Leave, then Retry + Leave when exhausted, and dismisses on recovery',
    (tester) async {
      await tester.runAsync(() async {
        final release = Completer<void>();
        Future<void> waitFor(bool Function() ready) async {
          for (var i = 0; i < 300 && !ready(); i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(ready(), isTrue);
          await tester.pump();
        }

        final state = _twoPlayerState();
        var lobbyVer = 1;
        var stateVer = 1;
        var allowSuccess = false;
        late _ControllableTransport retry;
        var failures = 0;

        final initial = _ControllableTransport(
          onJoin: (t, env) => _emitFullMatchJoin(
            t,
            env,
            state,
            lobbyVersion: lobbyVer++,
            stateVersion: stateVer++,
          ),
        );

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final ctrl = container.read(sessionControllerProvider.notifier);
        ctrl.setReconnectTimingForTesting(
          backoffDelays: const [
            Duration(milliseconds: 10),
            Duration(milliseconds: 10),
          ],
        );

        await ctrl.joinRemote(
          playerName: 'Guest',
          hostIp: '127.0.0.1',
          joinCode: '4321',
          transport: initial,
          reconnectTransportFactory: () async {
            if (!allowSuccess) {
              failures++;
              await release.future;
              return _ControllableTransport(
                onJoin: (_, _) {},
                failConnect: true,
              );
            }
            return retry = _ControllableTransport(
              onJoin: (t, env) => _emitFullMatchJoin(
                t,
                env,
                state,
                lobbyVersion: lobbyVer++,
                stateVersion: 1,
                includeState: false,
              ),
            );
          },
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: BluffGameScreen(isMultiplayer: true),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Reconnecting…'), findsNothing);

        initial.disconnect();
        await waitFor(() => failures == 1);
        await tester.pump();
        expect(find.text('Reconnecting…'), findsOneWidget);
        expect(find.text('Leave'), findsOneWidget);

        release.complete();
        await waitFor(
          () =>
              container.read(sessionControllerProvider).reconnectPhase ==
              ReconnectPhase.exhausted,
        );
        expect(failures, 2);
        expect(
          container.read(sessionControllerProvider).reconnectPhase,
          ReconnectPhase.exhausted,
        );
        await tester.pumpAndSettle();
        expect(find.text('Disconnected from host.'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.text('Leave'), findsOneWidget);

        allowSuccess = true;
        await tester.tap(find.text('Retry'));
        await waitFor(() => lobbyVer == 3);
        await tester.pump();
        expect(find.text('Reconnecting…'), findsOneWidget);
        expect(
          container.read(sessionControllerProvider).snapshot?.connected,
          isFalse,
        );
        await ctrl.sendAction(const PassAction(playerId: 'p_1'));
        expect(retry.sent.where((e) => e.type == 'action'), isEmpty);
        _sendState(retry, state, 0, 1);
        await tester.pump();
        expect(find.text('Reconnecting…'), findsOneWidget);
        // No moves while away. A fresh snapshot may have the same version.
        _sendState(retry, state, 1, 1);
        await waitFor(
          () =>
              container.read(sessionControllerProvider).snapshot?.connected ==
              true,
        );
        await tester.pumpAndSettle();

        expect(find.text('Reconnecting…'), findsNothing);
        expect(find.text('Disconnected from host.'), findsNothing);
        expect(
          container.read(sessionControllerProvider).snapshot?.connected,
          isTrue,
        );
      });
    },
  );
}
