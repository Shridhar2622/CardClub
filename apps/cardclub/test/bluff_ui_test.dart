import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/lobby/join_game_screen.dart';
import 'package:cardclub/features/lobby/lobby_models.dart';
import 'package:cardclub/features/lobby/waiting_lobby_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

PlayingCard _c(String id, Suit s, Rank r) =>
    PlayingCard(cardId: id, suit: s, rank: r);

BluffState _sampleState() {
  return BluffEngine.fromHands(
    playerIds: const <String>['A', 'B', 'C'],
    direction: TurnDirection.clockwise,
    hands: <String, List<PlayingCard>>{
      'A': <PlayingCard>[
        _c('a1', Suit.spades, Rank.king),
        _c('a2', Suit.hearts, Rank.ace),
        _c('a3', Suit.clubs, Rank.three),
      ],
      'B': <PlayingCard>[
        // B holds no Aces; must still see Declaring: A locked for bluffing.
        _c('b1', Suit.diamonds, Rank.seven),
        _c('b2', Suit.spades, Rank.four),
      ],
      'C': <PlayingCard>[
        _c('c1', Suit.clubs, Rank.queen),
        _c('c2', Suit.hearts, Rank.two),
      ],
    },
  );
}

void main() {
  testWidgets(
    'Mode 1: collapsible table, traditional cards, locked rank bluff, and challenger-only reveal',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(bluffControllerProvider.notifier)
          .startFromState(
            state: _sampleState(),
            hostingMode: HostingMode.mode1HostPlays,
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BluffGameScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Mode 1 shows table seats & pile initially
      expect(find.text('A • 3'), findsOneWidget);
      expect(find.text('Pile: 0'), findsOneWidget);

      // Collapse table to use almost full screen for hand, then expand back
      await tester.tap(find.text('Expand / Drag Table'));
      await tester.pumpAndSettle();
      expect(find.text('A • 3'), findsNothing);
      await tester.tap(find.textContaining('Pile: 0'));
      await tester.pumpAndSettle();
      expect(find.text('A • 3'), findsOneWidget);

      // Select card 'K' and declare 'A' -> play
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pump();
      await tester.tap(find.text('A').last);
      await tester.pump();
      await tester.tap(find.text('Play'));
      await tester.pumpAndSettle();

      expect(find.text('Pile: 1'), findsOneWidget);
      expect(find.text('Declared: A'), findsOneWidget);

      // Open dev seat switcher via toolbar icon and switch to B
      await tester.tap(find.byTooltip('Dev Seat Switcher'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('B'));
      await tester.pumpAndSettle();

      expect(find.text('Declaring: A'), findsOneWidget);
      expect(find.text('Your Turn'), findsOneWidget);

      // B challenges A -> B sees private reveal, C does not
      await tester.tap(find.text('Challenge'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Private Reveal'), findsOneWidget);

      await tester.tap(find.text('C'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Private Reveal'), findsNothing);
    },
  );

  testWidgets('Mode 2: dedicated Master Table renders full-screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(bluffControllerProvider.notifier)
        .startFromState(
          state: _sampleState(),
          hostingMode: HostingMode.mode2DedicatedTable,
        );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: BluffGameScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bluff • Master Table'), findsOneWidget);
    expect(find.text('Game Log'), findsOneWidget);
    expect(find.byType(PlayingCardWidget), findsNothing);
  });

  testWidgets(
    'Mode 3: Player Device shows compact header and expandable table',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final container = ProviderContainer();
      addTearDown(container.dispose);

      container
          .read(bluffControllerProvider.notifier)
          .startFromState(
            state: _sampleState(),
            hostingMode: HostingMode.mode3PlayerDevice,
            localViewerId: 'B',
          );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: BluffGameScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Compact status bar visible, full seat chips collapsed
      expect(find.text('Pile: 0'), findsOneWidget);
      expect(find.text('A • 3'), findsNothing);

      // Tap compact bar to expand full public table
      await tester.tap(find.text('Pile: 0'));
      await tester.pumpAndSettle();
      expect(find.text('A • 3'), findsOneWidget);
    },
  );

  testWidgets(
    'JoinGameScreen validates manual inputs and enters WaitingLobby',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const ProviderScope(child: MaterialApp(home: JoinGameScreen())),
      );

      // Missing IP shows clear error
      await tester.tap(find.text('Join Room'));
      await tester.pump();
      expect(
        find.text('Enter the Host IP shown on the host phone.'),
        findsOneWidget,
      );

      await tester.enterText(
        find.widgetWithText(TextField, '4-Digit Room Code'),
        '4829',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Host IP (e.g. 192.168.43.1)'),
        '10.172.94.65',
      );
      await tester.tap(find.text('Join Room'));
      await tester.pumpAndSettle();

      expect(find.byType(WaitingLobbyScreen), findsOneWidget);
      expect(find.text('4829'), findsOneWidget);
      expect(
        find.text('Waiting for host to configure and start the game...'),
        findsOneWidget,
      );
    },
  );

  testWidgets('WaitingLobbyScreen displays participants and Leave Lobby', (
    WidgetTester tester,
  ) async {
    const info = LobbySessionInfo(
      sessionId: 'sess_1',
      joinCode: '1234',
      hostIp: '192.168.43.1',
      port: 8765,
      participants: <LobbyParticipant>[
        LobbyParticipant(
          playerId: 'host',
          name: 'Aarav',
          isHost: true,
          connected: true,
        ),
        LobbyParticipant(
          playerId: 'me',
          name: 'Riya',
          isHost: false,
          connected: true,
        ),
      ],
    );

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: WaitingLobbyScreen(sessionInfo: info, localPlayerId: 'me'),
        ),
      ),
    );

    expect(find.text('1234'), findsOneWidget);
    expect(find.text('Aarav'), findsOneWidget);
    expect(find.text('Riya (You)'), findsOneWidget);
    expect(find.text('Leave Lobby'), findsOneWidget);
  });
}
