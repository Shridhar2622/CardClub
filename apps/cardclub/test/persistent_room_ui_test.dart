import 'dart:async';

import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/match_results.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/game_library_screen.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/lobby/waiting_lobby_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

class _FakeRoomTransport implements GameTransport {
  _FakeRoomTransport({required this.onJoin});

  final void Function(_FakeRoomTransport t, ProtocolEnvelope env) onJoin;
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
    if (envelope.type == 'join') onJoin(this, envelope);
  }

  void push(ProtocolEnvelope envelope) {
    if (!_incoming.isClosed) _incoming.add(envelope);
  }

  @override
  Future<void> close() async {
    _connected = false;
    unawaited(_incoming.close());
    unawaited(_conn.close());
  }
}

BluffState _finishedState() {
  final s0 = BluffEngine.fromHands(
    playerIds: const ['host', 'p_1'],
    direction: TurnDirection.clockwise,
    hands: {
      'host': const [
        PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'h1'),
      ],
      'p_1': const [
        PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'g1'),
      ],
    },
  );
  final s1 = BluffEngine.apply(
    s0,
    const PlayCardsAction(
      playerId: 'host',
      cardIds: ['h1'],
      declaredRank: Rank.ace,
    ),
  ).state;
  return BluffEngine.apply(s1, const PassAction(playerId: 'p_1')).state;
}

void main() {
  testWidgets(
    'HOME.4B: MatchResults renders 4 host actions, disables Play Again when < 2 players, and hides host controls from guests on narrow screens',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 568);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final won = _finishedState();
      var playAgainCalls = 0;
      var settingsCalls = 0;
      var chooseGameCalls = 0;
      var endRoomCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MatchResults(
              view: won.publicView(),
              names: const {'host': 'Shridhar', 'p_1': 'Guest'},
              durationMs: 12000,
              network: true,
              isHost: true,
              hostName: 'Shridhar',
              eligiblePlayerCount: 1,
              rematch: () => playAgainCalls++,
              onChangeSettings: () => settingsCalls++,
              onChooseAnotherGame: () => chooseGameCalls++,
              onEndRoom: () => endRoomCalls++,
              leave: () {},
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Shridhar wins!'), findsOneWidget);
      expect(find.text('Play Again'), findsOneWidget);
      expect(find.text('Waiting for at least 2 players.'), findsOneWidget);
      expect(find.text('Change Settings'), findsOneWidget);
      expect(find.text('Choose Another Game'), findsOneWidget);
      expect(find.text('End Room'), findsOneWidget);

      // Play Again is disabled when eligiblePlayerCount < 2.
      final playBtn = tester.widget<ElevatedButton>(
        find.widgetWithText(ElevatedButton, 'Play Again'),
      );
      expect(playBtn.onPressed, isNull);
      expect(playAgainCalls, 0);

      await tester.ensureVisible(find.text('Change Settings'));
      await tester.tap(find.text('Change Settings'));
      await tester.ensureVisible(find.text('Choose Another Game'));
      await tester.tap(find.text('Choose Another Game'));
      await tester.ensureVisible(find.text('End Room'));
      await tester.tap(find.text('End Room'));
      expect(settingsCalls, 1);
      expect(chooseGameCalls, 1);
      expect(endRoomCalls, 1);

      // Guest view hides all host actions and shows host name + Leave Room.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MatchResults(
              view: won.publicView(),
              names: const {'host': 'Shridhar', 'p_1': 'Guest'},
              durationMs: 12000,
              network: true,
              isHost: false,
              hostName: 'Shridhar',
              eligiblePlayerCount: 2,
              rematch: null,
              leave: () {},
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Waiting for Shridhar…'), findsOneWidget);
      expect(find.text('Leave Room'), findsOneWidget);
      expect(find.text('Play Again'), findsNothing);
      expect(find.text('Change Settings'), findsNothing);
      expect(find.text('Choose Another Game'), findsNothing);
      expect(find.text('End Room'), findsNothing);
    },
  );

  testWidgets(
    'HOME.4B: Host can Change Settings, Choose Another Game, and confirm End Room while preserving HostLobbyScreen underneath',
    (tester) async {
      await tester.runAsync(() async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        unawaited(
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const HostLobbyScreen(hostName: 'HostA'),
                            ),
                          ),
                        );
                      },
                      child: const Text('Open Host'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Host'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.pump();

        expect(find.byType(HostLobbyScreen), findsOneWidget);
        final ctrl = container.read(sessionControllerProvider.notifier);
        final roomCode = container
            .read(sessionControllerProvider)
            .snapshot!
            .lobby!
            .joinCode;

        // Connect a WebSocket guest to the hosted room.
        final guest = BluffSessionClient(
          playerName: 'Guest',
          joinCode: roomCode,
          host: '127.0.0.1',
          port: container.read(sessionControllerProvider).port,
        );
        addTearDown(guest.dispose);
        await guest.connect(
          expectedSessionId: container
              .read(sessionControllerProvider)
              .snapshot!
              .sessionId,
        );
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();

        // HostLobbyScreen -> Choose Game -> GameLibrary -> Bluff -> CreateBluffGameScreen
        await tester.tap(find.text('Choose Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(GameLibraryScreen), findsOneWidget);

        await tester.tap(find.text('Bluff'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(CreateBluffGameScreen), findsOneWidget);

        // Start Game -> BluffGameScreen
        await tester.tap(find.text('Start Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await Future<void>.delayed(const Duration(milliseconds: 40));
        await tester.pump();
        expect(find.byType(BluffGameScreen), findsOneWidget);

        // Host Android Back opens End Room confirmation (does not silently kill room).
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('End Room?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.byType(BluffGameScreen), findsOneWidget);
        expect(guest.currentSnapshot.connected, isTrue);

        // Confirm End Room notifies guest and returns host to home.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'End Room'));
        for (var i = 0; i < 20; i++) {
          await tester.pump();
          if (find.text('Open Host').evaluate().isNotEmpty &&
              guest.currentSnapshot.roomClosed) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        await tester.pumpAndSettle();

        expect(find.text('Open Host'), findsOneWidget);
        expect(guest.currentSnapshot.roomClosed, isTrue);
        expect(ctrl.pendingMove.value, isNull);
      });
    },
  );

  testWidgets(
    'HOME.4B: Guest WaitingLobbyScreen auto-enters BluffGameScreen, auto-returns on return_to_lobby, and exits cleanly on room_closed',
    (tester) async {
      await tester.runAsync(() async {
        final s0 = BluffEngine.fromHands(
          playerIds: const ['host', 'p_1'],
          direction: TurnDirection.clockwise,
          hands: {
            'host': const [
              PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'h1'),
            ],
            'p_1': const [
              PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'g1'),
            ],
          },
        );
        var lobbyVer = 1;
        late _FakeRoomTransport transport;

        final container = ProviderContainer();
        addTearDown(container.dispose);
        final ctrl = container.read(sessionControllerProvider.notifier);

        await ctrl.joinRemote(
          playerName: 'Guest',
          hostIp: '127.0.0.1',
          joinCode: '8899',
          transport: transport = _FakeRoomTransport(
            onJoin: (t, env) {
              t.push(
                ProtocolEnvelope(
                  v: 1,
                  type: 'joined',
                  seq: env.seq,
                  sessionId: 'sess_g',
                  playerId: 'p_1',
                  payload: const {'reconnectToken': 'tok_g', 'rejoined': false},
                ),
              );
              t.push(
                ProtocolEnvelope(
                  v: 1,
                  type: 'lobby_update',
                  seq: 1,
                  sessionId: 'sess_g',
                  playerId: 'p_1',
                  payload: LobbySnapshot(
                    version: lobbyVer++,
                    sessionId: 'sess_g',
                    joinCode: '8899',
                    hostPlayerId: 'host',
                    gameStarted: false,
                    players: const [
                      LobbyPlayer(
                        playerId: 'host',
                        name: 'HostA',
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
            },
          ),
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        unawaited(
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const WaitingLobbyScreen(),
                            ),
                          ),
                        );
                      },
                      child: const Text('Home'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();
        expect(find.byType(WaitingLobbyScreen), findsOneWidget);

        // Host starts Match 1 -> WaitingLobbyScreen pushes BluffGameScreen.
        transport.push(
          ProtocolEnvelope(
            v: 1,
            type: 'lobby_update',
            seq: 2,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: LobbySnapshot(
              version: lobbyVer++,
              sessionId: 'sess_g',
              joinCode: '8899',
              hostPlayerId: 'host',
              gameStarted: true,
              players: const [
                LobbyPlayer(
                  playerId: 'host',
                  name: 'HostA',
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
        transport.push(
          ProtocolEnvelope(
            v: 1,
            type: 'state_update',
            seq: 3,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: {
              'version': 1,
              'matchNumber': 1,
              'publicView': s0.publicView().toJson(),
              'privateView': s0.viewFor('p_1').toJson(),
              'gameLog': const <String>[],
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(BluffGameScreen), findsOneWidget);

        // Host calls returnToLobby() -> Guest pops back to WaitingLobbyScreen.
        transport.push(
          ProtocolEnvelope(
            v: 1,
            type: 'lobby_update',
            seq: 4,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: LobbySnapshot(
              version: lobbyVer++,
              sessionId: 'sess_g',
              joinCode: '8899',
              hostPlayerId: 'host',
              gameStarted: false,
              players: const [
                LobbyPlayer(
                  playerId: 'host',
                  name: 'HostA',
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
        transport.push(
          const ProtocolEnvelope(
            v: 1,
            type: 'return_to_lobby',
            seq: 5,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: {'version': 3, 'matchNumber': 1},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(WaitingLobbyScreen), findsOneWidget);

        // Host starts Match 2 -> Guest transitions to BluffGameScreen again without duplicates.
        transport.push(
          ProtocolEnvelope(
            v: 1,
            type: 'lobby_update',
            seq: 6,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: LobbySnapshot(
              version: lobbyVer++,
              sessionId: 'sess_g',
              joinCode: '8899',
              hostPlayerId: 'host',
              gameStarted: true,
              players: const [
                LobbyPlayer(
                  playerId: 'host',
                  name: 'HostA',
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
        transport.push(
          ProtocolEnvelope(
            v: 1,
            type: 'state_update',
            seq: 7,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: {
              'version': 2,
              'matchNumber': 2,
              'publicView': s0.publicView().toJson(),
              'privateView': s0.viewFor('p_1').toJson(),
              'gameLog': const <String>[],
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(BluffGameScreen), findsOneWidget);

        // Host returns to lobby after Match 2 -> Guest pops back to WaitingLobbyScreen.
        transport.push(
          ProtocolEnvelope(
            v: 1,
            type: 'lobby_update',
            seq: 8,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: LobbySnapshot(
              version: lobbyVer++,
              sessionId: 'sess_g',
              joinCode: '8899',
              hostPlayerId: 'host',
              gameStarted: false,
              players: const [
                LobbyPlayer(
                  playerId: 'host',
                  name: 'HostA',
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
        transport.push(
          const ProtocolEnvelope(
            v: 1,
            type: 'return_to_lobby',
            seq: 9,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: {'version': 5, 'matchNumber': 2},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(WaitingLobbyScreen), findsOneWidget);

        // Host calls endRoom() -> Guest exits cleanly to Home without auto-reconnecting.
        transport.push(
          const ProtocolEnvelope(
            v: 1,
            type: 'room_closed',
            seq: 10,
            sessionId: 'sess_g',
            playerId: 'p_1',
            payload: {'message': 'Host ended the room.'},
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Home'), findsOneWidget);
        expect(
          container.read(sessionControllerProvider).reconnectPhase,
          ReconnectPhase.idle,
        );
      });
    },
  );

  testWidgets(
    'HOME.4B: Host completes matches and exercises Play Again, Change Settings (restoring config), and Choose Another Game while preserving room and guest',
    (tester) async {
      await tester.runAsync(() async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        unawaited(
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const HostLobbyScreen(hostName: 'HostA'),
                            ),
                          ),
                        );
                      },
                      child: const Text('Open Host'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open Host'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await tester.pump();

        final ctrl = container.read(sessionControllerProvider.notifier);
        final initialSnap = container.read(sessionControllerProvider).snapshot!;
        final roomCode = initialSnap.lobby!.joinCode;
        final sessionId = initialSnap.sessionId;
        final port = container.read(sessionControllerProvider).port;

        final guest = BluffSessionClient(
          playerName: 'GuestB',
          joinCode: roomCode,
          host: '127.0.0.1',
          port: port,
        );
        addTearDown(guest.dispose);
        await guest.connect();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump();
        final guestPlayerId = guest.currentSnapshot.playerId;

        Future<void> finishOneCardMatch(int expectedMatch) async {
          for (var i = 0; i < 40; i++) {
            await tester.pump();
            if (container
                        .read(sessionControllerProvider)
                        .snapshot
                        ?.matchNumber ==
                    expectedMatch &&
                guest.currentSnapshot.matchNumber == expectedMatch &&
                guest.currentSnapshot.publicView?.winnerPlayerId == null) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          expect(
            container.read(sessionControllerProvider).snapshot?.matchNumber,
            expectedMatch,
          );
          expect(guest.currentSnapshot.matchNumber, expectedMatch);
          final hostHand = container
              .read(sessionControllerProvider)
              .snapshot!
              .privateView!
              .hand;
          final firstCard = hostHand.first;
          await ctrl.sendAction(
            PlayCardsAction(
              playerId: BluffSessionAuthority.hostPlayerId,
              cardIds: [firstCard.cardId],
              declaredRank: firstCard.rank,
            ),
          );
          for (var i = 0; i < 40; i++) {
            await tester.pump();
            if (guest.currentSnapshot.publicView?.pendingWinnerPlayerId !=
                null) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          await guest.sendAction(PassAction(playerId: guestPlayerId));
          for (var i = 0; i < 40; i++) {
            await tester.pump();
            if (container
                        .read(sessionControllerProvider)
                        .snapshot
                        ?.publicView
                        ?.winnerPlayerId !=
                    null &&
                guest.currentSnapshot.matchNumber == expectedMatch &&
                guest.currentSnapshot.publicView?.winnerPlayerId != null) {
              break;
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
          await tester.pumpAndSettle();
          expect(find.text('Play Again'), findsOneWidget);
        }

        // Navigate HostLobbyScreen -> GameLibraryScreen -> CreateBluffGameScreen.
        await tester.tap(find.text('Choose Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Bluff'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(CreateBluffGameScreen), findsOneWidget);

        // Configure non-default settings: 2 decks, Fixed Count, 1 card/player, Anticlockwise.
        await tester.tap(find.byTooltip('Increase Decks')); // Decks: 1 -> 2
        await tester.pump();
        await tester.tap(find.text('Fixed Count'));
        await tester.pump();
        // Reduce cards per player from default 8 down to 1.
        for (var i = 0; i < 7; i++) {
          await tester.tap(find.byTooltip('Decrease Cards per player'));
          await tester.pump();
        }
        final setupList = find
            .descendant(
              of: find.byType(CreateBluffGameScreen),
              matching: find.byType(ListView),
            )
            .first;
        await tester.drag(setupList, const Offset(0, -250));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Advanced Settings'));
        await tester.pumpAndSettle();
        await tester.drag(setupList, const Offset(0, -200));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Anticlockwise'));
        await tester.pumpAndSettle();

        // Start Match 1.
        await tester.tap(find.text('Start Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(BluffGameScreen), findsOneWidget);

        await finishOneCardMatch(1);
        expect(guest.currentSnapshot.publicView?.winnerPlayerId, isNotNull);

        // 1) Tap Play Again -> starts Match 2 with same config, session, room code, and guest.
        await tester.tap(find.text('Play Again'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await finishOneCardMatch(2);

        var hostSnap = container.read(sessionControllerProvider).snapshot!;
        expect(hostSnap.sessionId, sessionId);
        expect(hostSnap.lobby?.joinCode, roomCode);
        expect(hostSnap.config?.deckCount, 2);
        expect(hostSnap.config?.fixedDistribution, isTrue);
        expect(hostSnap.config?.cardsPerPlayer, 1);
        expect(hostSnap.config?.direction, TurnDirection.anticlockwise);
        expect(guest.currentSnapshot.connected, isTrue);
        expect(guest.currentSnapshot.playerId, guestPlayerId);
        expect(guest.currentSnapshot.matchNumber, 2);
        expect(find.byType(BluffGameScreen), findsOneWidget);

        // 2) Tap Change Settings -> CreateBluffGameScreen restores previous settings.
        await tester.ensureVisible(find.text('Change Settings'));
        await tester.tap(find.text('Change Settings'));
        for (var i = 0; i < 20; i++) {
          await tester.pump();
          if (find.byType(CreateBluffGameScreen).evaluate().isNotEmpty &&
              !guest.currentSnapshot.gameStarted) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await tester.pumpAndSettle();
        expect(find.byType(CreateBluffGameScreen), findsOneWidget);
        expect(guest.currentSnapshot.gameStarted, isFalse);

        // Verify previous configuration is restored (2 decks, Fixed Count, 1 card, Anticlockwise).
        expect(
          container.read(sessionControllerProvider).snapshot?.config?.deckCount,
          2,
        );
        expect(
          container
              .read(sessionControllerProvider)
              .snapshot
              ?.config
              ?.fixedDistribution,
          isTrue,
        );
        expect(
          container
              .read(sessionControllerProvider)
              .snapshot
              ?.config
              ?.cardsPerPlayer,
          1,
        );
        expect(
          container.read(sessionControllerProvider).snapshot?.config?.direction,
          TurnDirection.anticlockwise,
        );

        // Start Match 3 from Change Settings without recreating the room.
        await tester.tap(find.text('Start Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await finishOneCardMatch(3);
        expect(guest.currentSnapshot.matchNumber, 3);
        expect(find.byType(BluffGameScreen), findsOneWidget);

        // 3) Tap Choose Another Game -> GameLibraryScreen opens -> pick Bluff -> Start Match 4.
        await tester.ensureVisible(find.text('Choose Another Game'));
        await tester.tap(find.text('Choose Another Game'));
        for (var i = 0; i < 20; i++) {
          await tester.pump();
          if (find.byType(GameLibraryScreen).evaluate().isNotEmpty &&
              !guest.currentSnapshot.gameStarted) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        await tester.pumpAndSettle();
        expect(find.byType(GameLibraryScreen), findsOneWidget);
        expect(guest.currentSnapshot.gameStarted, isFalse);

        await tester.tap(find.text('Bluff'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(CreateBluffGameScreen), findsOneWidget);

        await tester.tap(find.text('Start Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await finishOneCardMatch(4);

        hostSnap = container.read(sessionControllerProvider).snapshot!;
        expect(hostSnap.sessionId, sessionId);
        expect(hostSnap.lobby?.joinCode, roomCode);
        expect(guest.currentSnapshot.connected, isTrue);
        expect(guest.currentSnapshot.playerId, guestPlayerId);
        expect(guest.currentSnapshot.matchNumber, 4);
        expect(find.byType(BluffGameScreen), findsOneWidget);

        // Verify no duplicate routes: Back -> End Room returns cleanly to Open Host.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('End Room?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'End Room'));
        for (var i = 0; i < 20; i++) {
          await tester.pump();
          if (find.text('Open Host').evaluate().isNotEmpty &&
              guest.currentSnapshot.roomClosed) {
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
        await tester.pumpAndSettle();
        expect(find.text('Open Host'), findsOneWidget);
        expect(guest.currentSnapshot.roomClosed, isTrue);
      });
    },
  );
}
