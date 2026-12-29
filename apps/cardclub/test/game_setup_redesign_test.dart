import 'dart:async';

import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

class _FakeSessionController extends SessionController {
  _FakeSessionController(this._initial);

  final SessionUiState _initial;
  BluffSessionConfig? lastUpdatedConfig;
  BluffSessionConfig? lastStartedConfig;
  int startCalls = 0;

  @override
  SessionUiState build() => _initial;

  void setLobby(LobbySnapshot lobby) {
    state = state.copyWith(snapshot: state.snapshot!.copyWith(lobby: lobby));
  }

  @override
  void updateConfig(BluffSessionConfig config) {
    lastUpdatedConfig = config;
    state = state.copyWith(snapshot: state.snapshot!.copyWith(config: config));
  }

  @override
  StartValidationResult validateStart(BluffSessionConfig config) {
    final lobby = state.snapshot?.lobby;
    if (lobby == null) {
      return const StartValidationResult(
        canStart: false,
        reason: 'Waiting for lobby.',
      );
    }
    final eligible = lobby.eligiblePlayers(hostPlays: config.hostPlays);
    if (eligible.length < 2) {
      return const StartValidationResult(
        canStart: false,
        reason: 'At least 2 players are required to start.',
      );
    }
    return const StartValidationResult(canStart: true);
  }

  @override
  bool startGame(BluffSessionConfig config) {
    startCalls++;
    lastStartedConfig = config;
    return true;
  }
}

LobbySnapshot _lobby(List<String> names) => LobbySnapshot(
  version: 1,
  sessionId: 'sess_setup',
  joinCode: '1234',
  hostPlayerId: 'p_1',
  gameStarted: false,
  players: [
    for (var i = 0; i < names.length; i++)
      LobbyPlayer(
        playerId: 'p_${i + 1}',
        name: names[i],
        isHost: i == 0,
        connected: true,
      ),
  ],
);

void main() {
  testWidgets(
    'Game Setup hides Cards per player until Fixed Count, collapses Advanced without Mode 1/2, and keeps Start Game fixed at bottom',
    (tester) async {
      tester.view.physicalSize = const Size(320, 520);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: CreateBluffGameScreen(isMultiplayer: false)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Game Setup'), findsOneWidget);
      expect(find.text('Deal All'), findsOneWidget);
      expect(find.text('Fixed Count'), findsOneWidget);
      expect(find.text('Cards per player'), findsNothing);
      expect(find.text('Start Game'), findsOneWidget);
      expect(find.text('Mode 1: Host Plays'), findsNothing);
      expect(find.text('Mode 2: Master Table'), findsNothing);

      // Start Game is reachable without scrolling (on-screen at bottom).
      final startBox = tester.getRect(find.text('Start Game'));
      expect(startBox.bottom, lessThanOrEqualTo(520));

      // Fixed Count reveals Cards per player.
      await tester.tap(find.text('Fixed Count'));
      await tester.pumpAndSettle();
      expect(find.text('Cards per player'), findsOneWidget);

      // Expand Advanced Settings to access Turn Direction & Hosting Arrangement.
      await tester.scrollUntilVisible(
        find.text('Advanced Settings'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Advanced Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Turn Direction'), findsOneWidget);
      expect(find.text('Hosting Arrangement'), findsOneWidget);
      expect(find.text('Host Plays'), findsOneWidget);
      expect(find.text('Dedicated Table'), findsOneWidget);
    },
  );

  testWidgets(
    'restores saved preferences, indicates Dedicated Table when collapsed, and never overwrites newer user input',
    (tester) async {
      const channel = MethodChannel('cardclub/feedback');
      final readCompleter = Completer<Map<String, Object?>>();
      var savedData = <String, Object?>{};
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'read') return readCompleter.future;
        if (call.method == 'save') {
          savedData = Map<String, Object?>.from(call.arguments as Map);
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: CreateBluffGameScreen(isMultiplayer: false)),
        ),
      );
      await tester.pump();

      // User increments Decks BEFORE async read completes -> dirty flag must win.
      await tester.tap(find.byTooltip('Increase Decks'));
      await tester.pump();

      // Now async read returns older saved decks=1, fixed=true, cards=6, dedicated=true.
      readCompleter.complete({
        'setupDeckCount': 1,
        'setupFixedDistribution': true,
        'setupCardsPerPlayer': 6,
        'setupClockwise': false,
        'setupHostPlays': false,
        'cardBack': 4,
      });
      await tester.pumpAndSettle();

      // User's deckCount=2 is preserved, while untouched saved preferences are applied.
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Cards per player'), findsOneWidget);
      expect(find.text('6'), findsOneWidget);
      // Dedicated Table is clearly indicated even while Advanced is collapsed.
      expect(find.text('Dedicated Table'), findsOneWidget);
      expect(
        find.textContaining('Anticlockwise • Dedicated Table'),
        findsOneWidget,
      );

      // Tapping Deal All saves updated preferences.
      await tester.tap(find.text('Deal All'));
      await tester.pump();
      expect(savedData['setupFixedDistribution'], isFalse);
      expect(savedData['setupDeckCount'], 2);
    },
  );

  testWidgets(
    'updates eligible players dynamically, shows disabled reason, clamps fixed cards, and submits identical config',
    (tester) async {
      const channel = MethodChannel('cardclub/feedback');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'read') {
          return <String, Object?>{
            'setupDeckCount': 1,
            'setupFixedDistribution': true,
            'setupCardsPerPlayer': 20, // Exceeds 52/4 = 13
          };
        }
        return null;
      });
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      final fake = _FakeSessionController(
        SessionUiState(
          isHost: true,
          snapshot: BluffClientSnapshot(
            connected: true,
            sessionId: 'sess_setup',
            playerId: 'p_1',
            reconnectToken: 'tok',
            lobby: _lobby(['HostOnly']),
            config: const BluffSessionConfig(),
            gameStarted: false,
            publicView: null,
            privateView: null,
            gameLog: const [],
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sessionControllerProvider.overrideWith(() => fake)],
          child: const MaterialApp(
            home: CreateBluffGameScreen(isMultiplayer: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially 1 player -> Start Game disabled with clear reason.
      expect(find.text('Eligible Players (1)'), findsOneWidget);
      expect(
        find.text('At least 2 players are required to start.'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<ElevatedButton>(
              find.widgetWithText(ElevatedButton, 'Start Game'),
            )
            .onPressed,
        isNull,
      );

      // 3 more players join -> 4 total; saved 20 cards/player is clamped to 13.
      fake.setLobby(_lobby(['Alice', 'Bob', 'Charlie', 'Diana']));
      await tester.pumpAndSettle();

      expect(find.text('Eligible Players (4)'), findsOneWidget);
      expect(
        find.text('At least 2 players are required to start.'),
        findsNothing,
      );
      expect(find.text('13'), findsOneWidget);

      await tester.tap(find.text('Start Game'));
      await tester.pump();

      expect(fake.startCalls, 1);
      expect(fake.lastStartedConfig?.cardsPerPlayer, 13);
      expect(fake.lastStartedConfig?.fixedDistribution, isTrue);
    },
  );
}
