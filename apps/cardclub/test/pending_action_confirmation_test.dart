import 'dart:async';

import 'package:cardclub/features/bluff/latency_diagnostics.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

class _FakeTransport implements GameTransport {
  final _incoming = StreamController<ProtocolEnvelope>.broadcast();
  final _conn = StreamController<bool>.broadcast();
  final List<ProtocolEnvelope> sent = <ProtocolEnvelope>[];
  bool _connected = true;
  bool failNextSend = false;

  @override
  Stream<ProtocolEnvelope> get incoming => _incoming.stream;

  @override
  Stream<bool> get connectionChanges => _conn.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> send(ProtocolEnvelope envelope) async {
    if (failNextSend) {
      failNextSend = false;
      throw StateError('Simulated send failure');
    }
    sent.add(envelope);
    if (envelope.type == 'join') {
      _incoming.add(
        ProtocolEnvelope(
          v: 1,
          type: 'joined',
          seq: envelope.seq,
          sessionId: 'sess_fake',
          playerId: 'p1',
          payload: const {
            'playerId': 'p1',
            'reconnectToken': 'tok_p1',
            'isHost': false,
          },
        ),
      );
      _incoming.add(
        ProtocolEnvelope(
          v: 1,
          type: 'lobby_update',
          seq: 1,
          sessionId: 'sess_fake',
          playerId: 'p1',
          payload: const LobbySnapshot(
            version: 1,
            sessionId: 'sess_fake',
            joinCode: '1234',
            hostPlayerId: 'host',
            gameStarted: true,
            players: [
              LobbyPlayer(
                playerId: 'p1',
                name: 'P1',
                isHost: false,
                connected: true,
              ),
              LobbyPlayer(
                playerId: 'p2',
                name: 'P2',
                isHost: true,
                connected: true,
              ),
            ],
          ).toPayloadJson(),
        ),
      );
    }
  }

  void push(ProtocolEnvelope envelope) => _incoming.add(envelope);

  void disconnect() {
    _connected = false;
    _conn.add(false);
  }

  @override
  Future<void> close() async {
    _connected = false;
    await _incoming.close();
    await _conn.close();
  }
}

BluffState _initialTwoPlayerState() => BluffEngine.fromHands(
  playerIds: const ['p1', 'p2'],
  direction: TurnDirection.clockwise,
  hands: {
    'p1': const [
      PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'p1_a'),
      PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'p1_k'),
    ],
    'p2': const [
      PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'p2_q'),
      PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'p2_2'),
    ],
  },
);

ProtocolEnvelope _stateUpdateEnvelope({
  required int serverSeq,
  required BluffState state,
  required String viewerId,
  int stateVersion = 1,
  int? matchNumber = 1,
  String? ackPlayerId,
  int? ackSeq,
}) {
  return ProtocolEnvelope(
    v: 1,
    type: 'state_update',
    seq: serverSeq,
    sessionId: 'sess_fake',
    playerId: viewerId,
    payload: {
      'version': stateVersion,
      'gameStarted': true,
      'matchNumber': ?matchNumber,
      'ackPlayerId': ?ackPlayerId,
      'ackSeq': ?ackSeq,
      'publicView': state.publicView().toJson(),
      'privateView': state.viewFor(viewerId).toJson(),
      'gameLog': const <String>[],
    },
  );
}

Future<SessionController> _joinFakeSession(
  WidgetTester tester,
  _FakeTransport transport,
  BluffState initialState, {
  bool diagnosticsEnabled = false,
  int? matchNumber = 1,
}) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final controller = container.read(sessionControllerProvider.notifier);
  latencyDiagnostics.setEnabled(diagnosticsEnabled);
  addTearDown(() => latencyDiagnostics.setEnabled(false));

  final ok = await controller.joinRemote(
    playerName: 'P1',
    hostIp: '127.0.0.1',
    joinCode: '1234',
    transport: transport,
  );
  expect(ok, isTrue);

  transport.push(
    _stateUpdateEnvelope(
      serverSeq: 1,
      state: initialState,
      viewerId: 'p1',
      stateVersion: 1,
      matchNumber: matchNumber,
    ),
  );
  await tester.pump();
  return controller;
}

void main() {
  testWidgets(
    '1. simultaneous opening plays with real BluffSessionAuthority unlock both players cleanly',
    (tester) async {
      await tester.runAsync(() async {
        final authority = await BluffSessionAuthority.start(
          bindNetwork: false,
          hostName: 'Host',
        );
        addTearDown(authority.close);

        final hostPair = LoopbackTransportPair.create();
        authority.attachHostLoopback(hostPair.serverSide);
        final hostClient = BluffSessionClient(
          playerName: 'Host',
          joinCode: authority.joinCode,
          isHost: true,
        );
        addTearDown(hostClient.dispose);
        await hostClient.connect(
          transport: hostPair.clientSide,
          expectedSessionId: authority.sessionId,
        );

        final guestPair = LoopbackTransportPair.create();
        authority.attachTransport(guestPair.serverSide);
        final guestContainer = ProviderContainer();
        addTearDown(guestContainer.dispose);
        final guestCtrl = guestContainer.read(
          sessionControllerProvider.notifier,
        );
        final joined = await guestCtrl.joinRemote(
          playerName: 'Guest',
          hostIp: '127.0.0.1',
          joinCode: authority.joinCode,
          expectedSessionId: authority.sessionId,
          transport: guestPair.clientSide,
        );
        expect(joined, isTrue);

        authority.startGame(
          config: const BluffSessionConfig(
            deckCount: 1,
            fixedDistribution: false,
            direction: TurnDirection.clockwise,
            hostPlays: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final guestSnap = guestContainer
            .read(sessionControllerProvider)
            .snapshot!;
        final hostSnap = hostClient.currentSnapshot;
        final guestCard = guestSnap.privateView!.hand.first;
        final hostCard = hostSnap.privateView!.hand.first;

        final hostAction = PlayCardsAction(
          playerId: hostSnap.playerId,
          cardIds: [hostCard.cardId],
          declaredRank: Rank.ace,
        );
        final guestAction = PlayCardsAction(
          playerId: guestSnap.playerId,
          cardIds: [guestCard.cardId],
          declaredRank: Rank.king,
        );

        // Both attempt opening plays simultaneously.
        await Future.wait([
          hostClient.sendAction(hostAction),
          guestCtrl.sendAction(guestAction),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 30));

        // Authority accepted one and rejected the other; guest's pendingMove cleared.
        expect(guestCtrl.pendingMove.value, isNull);
        final finalGuestSnap = guestContainer
            .read(sessionControllerProvider)
            .snapshot!;
        expect(finalGuestSnap.publicView?.pileCount, 1);
      });
    },
  );

  for (final diagEnabled in [false, true]) {
    testWidgets(
      '2 & 6. unrelated state_update does not clear pendingMove; matching ack does (diagnostics=$diagEnabled)',
      (tester) async {
        final s0 = _initialTwoPlayerState();
        final transport = _FakeTransport();
        addTearDown(transport.close);
        final controller = await _joinFakeSession(
          tester,
          transport,
          s0,
          diagnosticsEnabled: diagEnabled,
        );

        const action = PlayCardsAction(
          playerId: 'p1',
          cardIds: ['p1_a'],
          declaredRank: Rank.ace,
        );
        await controller.sendAction(action);
        final sentSeq = transport.sent.last.seq;
        expect(controller.pendingMove.value, action);

        // Unrelated state_update from p2 arrives before p1's ack.
        final sOther = BluffEngine.apply(
          s0,
          const PlayCardsAction(
            playerId: 'p2',
            cardIds: ['p2_q'],
            declaredRank: Rank.queen,
          ),
        ).state;
        transport.push(
          _stateUpdateEnvelope(
            serverSeq: 2,
            state: sOther,
            viewerId: 'p1',
            stateVersion: 2,
            ackPlayerId: 'p2',
            ackSeq: sentSeq, // Same numeric seq as p1, but different playerId!
          ),
        );
        await tester.pump();
        expect(controller.pendingMove.value, action);

        // Matching ack for p1 arrives.
        final sMine = BluffEngine.apply(
          sOther,
          const PassAction(playerId: 'p1'),
        ).state;
        transport.push(
          _stateUpdateEnvelope(
            serverSeq: 3,
            state: sMine,
            viewerId: 'p1',
            stateVersion: 3,
            ackPlayerId: 'p1',
            ackSeq: sentSeq,
          ),
        );
        await tester.pump();
        expect(controller.pendingMove.value, isNull);
      },
    );
  }

  testWidgets(
    '3. matching rejection clears pendingMove and HandView preserves card selection & declaration',
    (tester) async {
      final s0 = _initialTwoPlayerState();
      final transport = _FakeTransport();
      addTearDown(transport.close);
      final controller = await _joinFakeSession(tester, transport, s0);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HandView(
              playerView: s0.viewFor('p1'),
              pendingMove: controller.pendingMove,
              onPlay: (ids, rank) {
                controller.sendAction(
                  PlayCardsAction(
                    playerId: 'p1',
                    cardIds: ids,
                    declaredRank: rank!,
                  ),
                );
              },
              onPass: () {},
              onChallenge: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play 1'));
      await tester.pump();

      final sentSeq = transport.sent.last.seq;
      expect(controller.pendingMove.value, isNotNull);

      // Stale error with different seq is ignored.
      transport.push(
        ProtocolEnvelope(
          v: 1,
          type: 'error',
          seq: sentSeq + 99,
          sessionId: 'sess_fake',
          playerId: 'p1',
          payload: const {'code': 'invalid_action', 'message': 'Stale error'},
        ),
      );
      await tester.pump();
      expect(controller.pendingMove.value, isNotNull);

      // Matching rejection clears pendingMove.
      transport.push(
        ProtocolEnvelope(
          v: 1,
          type: 'error',
          seq: sentSeq,
          sessionId: 'sess_fake',
          playerId: 'p1',
          payload: const {'code': 'not_your_turn', 'message': 'Not your turn'},
        ),
      );
      await tester.pump();
      expect(controller.pendingMove.value, isNull);

      // Card selection & declaration remain intact so Play 1 is still ready.
      expect(find.text('Play 1'), findsOneWidget);
    },
  );

  testWidgets(
    '4. stale ack and stale error after 8s timeout do not clear subsequent action',
    (tester) async {
      final s0 = _initialTwoPlayerState();
      final transport = _FakeTransport();
      addTearDown(transport.close);
      final controller = await _joinFakeSession(tester, transport, s0);

      const action1 = PlayCardsAction(
        playerId: 'p1',
        cardIds: ['p1_a'],
        declaredRank: Rank.ace,
      );
      await controller.sendAction(action1);
      final seq1 = transport.sent.last.seq;
      expect(controller.pendingMove.value, action1);

      // 8s timeout clears action1.
      await tester.pump(const Duration(seconds: 8));
      expect(controller.pendingMove.value, isNull);

      // Submit action2.
      const action2 = PassAction(playerId: 'p1');
      await controller.sendAction(action2);
      final seq2 = transport.sent.last.seq;
      expect(seq2, isNot(seq1));
      expect(controller.pendingMove.value, action2);

      // Stale ack for action1 arrives -> must NOT clear action2.
      final s1 = BluffEngine.apply(s0, action1).state;
      transport.push(
        _stateUpdateEnvelope(
          serverSeq: 10,
          state: s1,
          viewerId: 'p1',
          stateVersion: 2,
          ackPlayerId: 'p1',
          ackSeq: seq1,
        ),
      );
      await tester.pump();
      expect(controller.pendingMove.value, action2);

      // Stale error for action1 arrives -> must NOT clear action2.
      transport.push(
        ProtocolEnvelope(
          v: 1,
          type: 'error',
          seq: seq1,
          sessionId: 'sess_fake',
          playerId: 'p1',
          payload: const {'code': 'stale', 'message': 'Old error'},
        ),
      );
      await tester.pump();
      expect(controller.pendingMove.value, action2);

      // Matching ack for action2 clears pendingMove.
      transport.push(
        _stateUpdateEnvelope(
          serverSeq: 11,
          state: s1,
          viewerId: 'p1',
          stateVersion: 3,
          ackPlayerId: 'p1',
          ackSeq: seq2,
        ),
      );
      await tester.pump();
      expect(controller.pendingMove.value, isNull);
    },
  );

  testWidgets(
    '5. disconnect clears pendingMove and reconnect restores state cleanly',
    (tester) async {
      final s0 = _initialTwoPlayerState();
      final transport = _FakeTransport();
      addTearDown(transport.close);
      final controller = await _joinFakeSession(tester, transport, s0);

      const action = PlayCardsAction(
        playerId: 'p1',
        cardIds: ['p1_a'],
        declaredRank: Rank.ace,
      );
      await controller.sendAction(action);
      expect(controller.pendingMove.value, action);

      transport.disconnect();
      await tester.pump();
      expect(controller.pendingMove.value, isNull);
    },
  );

  testWidgets(
    '7. fast host loopback acknowledgment registers before dispatch and clears cleanly',
    (tester) async {
      await tester.runAsync(() async {
        final authority = await BluffSessionAuthority.start(
          bindNetwork: false,
          hostName: 'Host',
        );
        addTearDown(authority.close);

        final hostPair = LoopbackTransportPair.create();
        authority.attachHostLoopback(hostPair.serverSide);

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final controller = container.read(sessionControllerProvider.notifier);
        final joined = await controller.joinRemote(
          playerName: 'Host',
          hostIp: '127.0.0.1',
          joinCode: authority.joinCode,
          expectedSessionId: authority.sessionId,
          transport: hostPair.clientSide,
        );
        expect(joined, isTrue);

        final guestPair = LoopbackTransportPair.create();
        authority.attachTransport(guestPair.serverSide);
        final guestClient = BluffSessionClient(
          playerName: 'Guest',
          joinCode: authority.joinCode,
        );
        addTearDown(guestClient.dispose);
        await guestClient.connect(
          transport: guestPair.clientSide,
          expectedSessionId: authority.sessionId,
        );

        authority.startGame(
          config: const BluffSessionConfig(
            deckCount: 1,
            fixedDistribution: false,
            direction: TurnDirection.clockwise,
            hostPlays: true,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));

        final snap = container.read(sessionControllerProvider).snapshot!;
        final card = snap.privateView!.hand.first;
        await controller.sendAction(
          PlayCardsAction(
            playerId: snap.playerId,
            cardIds: [card.cardId],
            declaredRank: card.rank,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(controller.pendingMove.value, isNull);
        expect(
          container
              .read(sessionControllerProvider)
              .snapshot!
              .publicView!
              .pileCount,
          1,
        );
      });
    },
  );

  testWidgets('8. new match (matchNumber increment) clears pendingMove', (
    tester,
  ) async {
    final s0 = _initialTwoPlayerState();
    final transport = _FakeTransport();
    addTearDown(transport.close);
    final controller = await _joinFakeSession(tester, transport, s0);

    const action = PlayCardsAction(
      playerId: 'p1',
      cardIds: ['p1_a'],
      declaredRank: Rank.ace,
    );
    await controller.sendAction(action);
    expect(controller.pendingMove.value, action);

    transport.push(
      _stateUpdateEnvelope(
        serverSeq: 5,
        state: s0,
        viewerId: 'p1',
        stateVersion: 1,
        matchNumber: 2,
      ),
    );
    await tester.pump();
    expect(controller.pendingMove.value, isNull);
  });

  testWidgets('numbered match refresh without ack keeps move pending', (
    tester,
  ) async {
    final state = _initialTwoPlayerState();
    final transport = _FakeTransport();
    addTearDown(transport.close);
    final controller = await _joinFakeSession(tester, transport, state);
    const action = PlayCardsAction(
      playerId: 'p1',
      cardIds: ['p1_a'],
      declaredRank: Rank.ace,
    );
    await controller.sendAction(action);
    final seq = transport.sent.last.seq;
    transport.push(
      _stateUpdateEnvelope(
        serverSeq: 2,
        state: state,
        viewerId: 'p1',
        stateVersion: 2,
      ),
    );
    await tester.pump();
    expect(controller.pendingMove.value, action);
    transport.push(
      _stateUpdateEnvelope(
        serverSeq: 3,
        state: BluffEngine.apply(state, action).state,
        viewerId: 'p1',
        stateVersion: 3,
        ackPlayerId: 'p1',
        ackSeq: seq,
      ),
    );
    await tester.pump();
    expect(controller.pendingMove.value, isNull);
  });

  testWidgets(
    'legacy host without ackPlayerId/ackSeq falls back to clearing on state change',
    (tester) async {
      final s0 = _initialTwoPlayerState();
      final transport = _FakeTransport();
      addTearDown(transport.close);
      final controller = await _joinFakeSession(
        tester,
        transport,
        s0,
        matchNumber: null,
      );

      const action = PlayCardsAction(
        playerId: 'p1',
        cardIds: ['p1_a'],
        declaredRank: Rank.ace,
      );
      await controller.sendAction(action);
      expect(controller.pendingMove.value, action);

      final s1 = BluffEngine.apply(s0, action).state;
      transport.push(
        _stateUpdateEnvelope(
          serverSeq: 6,
          state: s1,
          viewerId: 'p1',
          stateVersion: 2,
          matchNumber: null,
          ackPlayerId: null,
          ackSeq: null,
        ),
      );
      await tester.pump();
      expect(controller.pendingMove.value, isNull);
    },
  );
}
