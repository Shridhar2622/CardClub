import 'dart:math' show Random;

import 'package:cardclub/features/bluff/bluff_controller.dart';
import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/bluff/match_results.dart';
import 'package:flutter/services.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/lobby/join_game_screen.dart';
import 'package:cardclub/features/lobby/waiting_lobby_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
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

class _ReturningSession extends SessionController {
  @override
  SessionUiState build() => SessionUiState(
    snapshot: BluffClientSnapshot(
      connected: true,
      sessionId: 'room',
      playerId: 'away',
      reconnectToken: 'token',
      lobby: null,
      config: const BluffSessionConfig(),
      gameStarted: true,
      publicView: _sampleState().publicView(),
      privateView: null,
      gameLog: const [],
    ),
  );
}

class _StartRace extends SessionController {
  @override
  StartValidationResult validateStart(BluffSessionConfig config) =>
      const StartValidationResult(canStart: true);

  @override
  bool startGame(BluffSessionConfig config) {
    state = state.copyWith(localError: 'A player disconnected.');
    return false;
  }
}

class _RoomFixture extends SessionController {
  _RoomFixture(this.host);
  final bool host;
  @override
  Future<void> startHosting({String hostName = 'Host'}) async {}
  @override
  Future<void> refreshHostIps() async {}
  @override
  SessionUiState build() => SessionUiState(
    isHost: host,
    snapshot: BluffClientSnapshot(
      connected: host,
      sessionId: 'room',
      playerId: host ? '0' : '1',
      reconnectToken: 'token',
      lobby: LobbySnapshot(
        version: 1,
        sessionId: 'room',
        joinCode: '0031',
        hostPlayerId: '0',
        gameStarted: false,
        players: List.generate(
          18,
          (i) => LobbyPlayer(
            playerId: '$i',
            name: i == 0
                ? 'A very long host name for a narrow screen'
                : 'Guest $i',
            isHost: i == 0,
            connected: i != 1,
          ),
        ),
      ),
      config: null,
      gameStarted: false,
      publicView: null,
      privateView: null,
      gameLog: const [],
    ),
  );
}

void main() {
  for (final host in [true, false]) {
    testWidgets(
      'narrow lobby keeps actions visible with long roster host=$host',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 520);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionControllerProvider.overrideWith(() => _RoomFixture(host)),
            ],
            child: MaterialApp(
              home: host ? const HostLobbyScreen() : const WaitingLobbyScreen(),
            ),
          ),
        );
        await tester.pump();
        final action = find.text(host ? 'Choose Game' : 'Reconnect to Host');
        expect(find.text('0031'), findsOneWidget);
        expect(find.text('Connected Players (17)'), findsOneWidget);
        if (!host) {
          expect(find.text('Disconnected'), findsOneWidget);
        }
        expect(action.hitTestable(), findsOneWidget);
        final position = tester.getCenter(action);
        await tester.drag(find.byType(ListView), const Offset(0, -750));
        await tester.pumpAndSettle();
        expect(find.text('Guest 17').hitTestable(), findsOneWidget);
        expect(tester.getCenter(action), position);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets('room code preserves leading zeros with keyboard open', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: JoinGameScreen())),
    );
    final field = find.byType(TextField);
    await tester.enterText(field, '00 31');
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '0031');
    expect(find.text('Join Room').hitTestable(), findsOneWidget);
    expect(tester.getBottomRight(find.text('Join Room')).dy, lessThan(320));
  });
  testWidgets('opening bluff can declare an absent rank on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var state = _sampleState();
    Future<void> render(String seat) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HandView(
              key: ValueKey(seat),
              playerNames: const {'A': 'An unusually long player name'},
              playerView: state.viewFor(seat),
              showLatestClaim: true,
              onPlay: (ids, rank) {
                state = BluffEngine.apply(
                  state,
                  PlayCardsAction(
                    playerId: seat,
                    cardIds: ids,
                    declaredRank: rank,
                  ),
                ).state;
              },
              onPass: () {},
              onChallenge: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render('A');
    final queen = find.byKey(const ValueKey('declare_queen'));
    final ace = find.byKey(const ValueKey('declare_ace'));
    Decoration? background(Finder tile) => tester
        .widget<Container>(
          find.descendant(of: tile, matching: find.byType(Container)),
        )
        .decoration;
    expect(background(ace), background(queen));
    expect(find.text('In hand'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('declarationRanks')),
        matching: find.byIcon(Icons.circle),
      ),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('lower_ace')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(queen);
    await tester.tap(queen);
    await tester.pump();
    expect(find.text('Playing as 1 Queen'), findsOneWidget);
    expect(background(ace), isNot(background(queen)));
    await tester.tap(find.text('Play 1'));
    await tester.pump();
    await render('B');
    expect(queen, findsNothing);
    expect(find.textContaining('claimed 1 Queen'), findsOneWidget);
    state = BluffEngine.apply(state, PassAction(playerId: 'B')).state;
    await render('C');
    expect(find.textContaining('claimed 1 Queen'), findsOneWidget);
  });
  testWidgets(
    'already-started lobby opens once and Android Back leaves the room',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          sessionControllerProvider.overrideWith(_ReturningSession.new),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const WaitingLobbyScreen(),
                    ),
                  ),
                  child: const Text('Enter lobby'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Enter lobby'));
      await tester.pumpAndSettle();
      expect(find.byType(BluffGameScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Leave Room?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Leave'));
      await tester.pumpAndSettle();
      expect(find.text('Enter lobby'), findsOneWidget);
      expect(container.read(sessionControllerProvider).snapshot, isNull);
    },
  );

  testWidgets('failed start stays on configuration with an explanation', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sessionControllerProvider.overrideWith(_StartRace.new)],
        child: const MaterialApp(
          home: CreateBluffGameScreen(isMultiplayer: true),
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Start Game'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Start Game'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('A player disconnected.'), findsOneWidget);
    expect(find.byType(CreateBluffGameScreen), findsOneWidget);
    expect(find.byType(BluffGameScreen), findsNothing);
  });

  test(
    'exiting immediately invalidates pending host and join operations',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final controller = container.read(sessionControllerProvider.notifier);
      final hosting = controller.startHosting();
      await controller.leaveOrCancel();
      await hosting;
      expect(container.read(sessionControllerProvider).isHost, isFalse);
      final joining = controller.joinRemote(
        playerName: 'Player',
        hostIp: '',
        joinCode: '1234',
      );
      await controller.leaveOrCancel();
      expect(await joining, isFalse);
      final state = container.read(sessionControllerProvider);
      expect(state.isBusy, isFalse);
      expect(state.localError, isNull);
      expect(state.snapshot, isNull);
    },
  );
  testWidgets('a returning player without a seat sees only the public table', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_ReturningSession.new),
        ],
        child: const MaterialApp(home: BluffGameScreen(isMultiplayer: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MasterTableView), findsOneWidget);
    expect(find.byType(HandView), findsNothing);
    expect(find.byTooltip('Hide hand'), findsNothing);
    expect(find.text('Play'), findsNothing);
  });
  testWidgets(
    'new deal centers the eights immediately and keeps a swipe until redeal',
    (tester) async {
      tester.view.physicalSize = const Size(424, 940);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final deal = BluffEngine.fromHands(
        playerIds: const ['A', 'B', 'C'],
        direction: TurnDirection.clockwise,
        hands: {
          'A': [
            for (final r in Rank.values.where(
              (r) => ![Rank.two, Rank.five, Rank.six].contains(r),
            ))
              _c(r.name, Suit.spades, r),
          ],
          'B': [
            _c('b', Suit.clubs, Rank.king),
            _c('b2', Suit.hearts, Rank.queen),
          ],
          'C': [_c('c', Suit.hearts, Rank.ace)],
        },
      );
      Future<void> render(BluffState state) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HandView(
              playerView: state.viewFor('A'),
              onPlay: (_, _) {},
              onPass: () {},
              onChallenge: () {},
            ),
          ),
        ),
      );
      final eight = find.byKey(const ValueKey('lower_eight'));
      await render(deal);
      expect(tester.getCenter(eight).dx, closeTo(212, 1));
      await tester.drag(eight, const Offset(160, 0));
      await tester.pumpAndSettle();
      final moved = tester.getCenter(eight).dx;
      expect(moved, greaterThan(250));
      await render(
        BluffEngine.apply(
          deal,
          const PlayCardsAction(
            playerId: 'B',
            cardIds: ['b'],
            declaredRank: Rank.king,
          ),
        ).state,
      );
      await tester.pumpAndSettle();
      expect(tester.getCenter(eight).dx, closeTo(moved, 1));
      await render(deal);
      expect(tester.getCenter(eight).dx, closeTo(212, 1));
    },
  );
  testWidgets('pending play blocks duplicate taps and retains rejected cards', (
    tester,
  ) async {
    final pending = ValueNotifier<BluffAction?>(null);
    addTearDown(pending.dispose);
    var sends = 0;
    final deal = _sampleState();
    Future<void> render(BluffState state) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HandView(
            playerView: state.viewFor('A'),
            pendingMove: pending,
            onPlay: (ids, rank) {
              sends++;
              pending.value = PlayCardsAction(
                playerId: 'A',
                cardIds: ids,
                declaredRank: rank,
              );
            },
            onPass: () => fail('unexpected pass'),
            onChallenge: () => fail('unexpected challenge'),
          ),
        ),
      ),
    );
    await render(deal);
    await tester.tap(find.byKey(const ValueKey('lower_ace')));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('declarationRanks')),
        matching: find.text('A'),
      ),
    );
    await tester.pump();
    final press = tester
        .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Play 1'))
        .onPressed!;
    press();
    press();
    expect(sends, 1);
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    pending.value = null;
    await tester.pump();
    expect(find.text('Play 1'), findsOneWidget);
    await tester.tap(find.text('Play 1'));
    expect(sends, 2);
    final accepted = BluffEngine.apply(deal, pending.value!).state;
    pending.value = null;
    await render(accepted);
    await tester.pumpAndSettle();
    expect(find.text('Play 1'), findsNothing);
    expect(find.byKey(const ValueKey('lower_ace')), findsNothing);
  });

  testWidgets('pending pass and challenge lock all actions until resolved', (
    tester,
  ) async {
    final pending = ValueNotifier<BluffAction?>(null);
    addTearDown(pending.dispose);
    final state = BluffEngine.apply(
      _sampleState(),
      const PlayCardsAction(
        playerId: 'A',
        cardIds: ['a2'],
        declaredRank: Rank.ace,
      ),
    ).state;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HandView(
            playerView: state.viewFor('B'),
            pendingMove: pending,
            onPlay: (_, _) => fail('unexpected play'),
            onPass: () => pending.value = const PassAction(playerId: 'B'),
            onChallenge: () =>
                pending.value = const ChallengeAction(playerId: 'B'),
          ),
        ),
      ),
    );
    for (final label in ['Pass', 'Challenge']) {
      await tester.tap(find.text(label));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(
        tester
            .widgetList<OutlinedButton>(find.byType(OutlinedButton))
            .every((button) => button.onPressed == null),
        isTrue,
      );
      pending.value = null;
      await tester.pump();
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('phone hand scrolls independently of all three actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = BluffEngine.fromHands(
      playerIds: const ['A', 'B', 'C'],
      direction: TurnDirection.clockwise,
      hands: {
        'A': [for (final rank in Rank.values) _c(rank.name, Suit.spades, rank)],
        'B': [_c('b', Suit.clubs, Rank.king)],
        'C': [_c('c', Suit.hearts, Rank.ace)],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HandView(
            playerView: state.viewFor('A'),
            onPlay: (_, _) {},
            onPass: () {},
            onChallenge: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final actions = [
      for (final text in ['Pass', 'Play', 'Challenge']) find.text(text),
    ];
    final before = actions.map(tester.getCenter).toList();
    final picker = find.byKey(const ValueKey('declarationRanks'));
    final initialY = tester.getTopLeft(picker).dy;
    await tester.dragFrom(const Offset(150, 230), const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(picker).dy, lessThan(initialY));
    expect(actions.map(tester.getCenter).toList(), before);
    for (final point in before) {
      expect(point.dy, inInclusiveRange(300, 360));
    }
  });
  for (final grouped in [true, false]) {
    testWidgets(
      'manual order survives a challenge until sort, grouped=$grouped',
      (tester) async {
        var state = _sampleState();
        Future<void> render() async {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: HandView(
                  playerView: state.viewFor('B'),
                  onPlay: (_, _) {},
                  onPass: () {},
                  onChallenge: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
        }

        Future<void> toggle() async {
          await tester.tap(
            find.byTooltip(
              find.byTooltip('Group by rank').evaluate().isEmpty
                  ? 'Show individual cards'
                  : 'Group by rank',
            ),
          );
          await tester.pumpAndSettle();
        }

        await render();
        if (!grouped) await toggle();
        Finder slot(String rank, String id) =>
            find.byKey(ValueKey(grouped ? 'lower_$rank' : 'lower_card_$id'));
        final seven = slot('seven', 'b1');
        final four = slot('four', 'b2');
        final ace = slot('ace', 'a2');
        double x(Finder card) => tester.getCenter(card).dx;
        expect(find.textContaining('Hold and drag'), findsOneWidget);
        final finger = await tester.startGesture(tester.getCenter(seven));
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pump();
        await finger.moveTo(tester.getCenter(four));
        await tester.pump();
        await finger.up();
        await tester.pumpAndSettle();
        expect(x(seven), lessThan(x(four)));
        expect(find.textContaining('Hold and drag'), findsNothing);
        await toggle();
        state = BluffEngine.apply(
          state,
          const PlayCardsAction(
            playerId: 'A',
            cardIds: ['a2'],
            declaredRank: Rank.ace,
          ),
        ).state;
        await render();
        state = BluffEngine.apply(
          state,
          const ChallengeAction(playerId: 'B'),
        ).state;
        await render();
        await toggle();
        expect(x(seven), lessThan(x(four)));
        expect(find.textContaining('Hold and drag'), findsNothing);
        expect(x(four), lessThan(x(ace)));
        await tester.tap(four);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Sort by rank and suit'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('upper_b2')), findsOneWidget);
        expect(find.text('+1'), findsOneWidget);
        expect(x(ace), lessThan(x(seven)));
        await tester.tap(find.text('Clear'));
        await tester.pumpAndSettle();
        expect(x(ace), lessThan(x(four)));
        expect(x(four), lessThan(x(seven)));
      },
    );
  }
  testWidgets(
    'results wait for a confirmed winner and show only public achievements',
    (tester) async {
      var state = BluffEngine.apply(
        _sampleState(),
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['a1', 'a2', 'a3'],
          declaredRank: Rank.ace,
        ),
      ).state;
      var restarted = false;
      Widget screen() => MaterialApp(
        home: Scaffold(
          body: MatchResults(
            view: state.publicView(),
            names: const {'A': 'Alex'},
            durationMs: 75400,
            rematch: () => restarted = true,
            leave: () {},
            network: false,
            child: const SizedBox(),
          ),
        ),
      );
      await tester.pumpWidget(screen());
      expect(find.text('Rematch'), findsNothing);
      for (final id in ['B', 'C']) {
        state = BluffEngine.apply(state, PassAction(playerId: id)).state;
      }
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.text('Alex wins!'), findsOneWidget);
      expect(find.text('01:15'), findsOneWidget);
      expect(find.textContaining('Most cards played'), findsOneWidget);
      expect(find.textContaining('Most bluffs caught'), findsNothing);
      await tester.ensureVisible(find.text('Rematch'));
      await tester.tap(find.text('Rematch'));
      expect(restarted, isTrue);
    },
  );
  testWidgets(
    'sound preference is independent of public reactions and fast mode',
    (tester) async {
      const channel = MethodChannel('cardclub/feedback');
      final messenger = tester.binding.defaultBinaryMessenger;
      final clips = <Object?>[];
      final saved = <String, Object>{};
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'read') return saved;
        if (call.method == 'save') {
          saved.addAll(Map<String, Object>.from(call.arguments as Map));
        }
        if (call.method == 'play') {
          final args = call.arguments;
          clips.add(args is Map ? args['clip'] : args);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      var state = _sampleState();
      Widget screen({bool fast = false}) => MaterialApp(
        home: GameFeedback(
          view: state.publicView(),
          foreground: true,
          bots: true,
          fast: fast,
          child: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => GameFeedback.settings(ctx),
                child: const Text('Settings'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(clips, ['deal']);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sounds'));
      await tester.pumpAndSettle();
      expect(saved['Sounds'], isFalse);
      expect(find.byType(CardBack), findsNWidgets(13));
      expect(
        tester.widget<CardBackTheme>(find.byType(CardBackTheme)).design,
        7,
      );
      await tester.tap(find.byType(CardBack).last);
      await tester.pumpAndSettle();
      expect(saved['cardBack'], 12);
      expect(
        tester.widget<CardBackTheme>(find.byType(CardBackTheme)).design,
        12,
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'B',
          cardIds: ['b1'],
          declaredRank: Rank.seven,
        ),
      ).state;
      await tester.pumpWidget(screen());
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('Care to call it?'), findsOneWidget);
      expect(clips, ['deal']);
      state = BluffEngine.apply(state, const PassAction(playerId: 'C')).state;
      await tester.pumpWidget(screen(fast: true));
      await tester.pumpAndSettle();
      expect(find.textContaining('keeping count'), findsNothing);
      expect(find.textContaining('Care to call it?'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
        isFalse,
      );
    },
  );

  testWidgets(
    'a single back stays centered and keeps its border in both sizes',
    (tester) async {
      for (final pile in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(child: TableFan(count: 1, pile: pile)),
          ),
        );
        final fan = find.byType(TableFan);
        final back = find.byType(CardBack);
        expect(tester.getCenter(back), tester.getCenter(fan));
        expect(
          tester.getSize(fan),
          pile ? const Size(76, 82) : const Size(52, 28),
        );
        expect(tester.getSize(back).width, pile ? 45 : 13);
        expect(tester.getSize(back).height, closeTo(pile ? 64.6 : 19, 0.001));
        await tester.pumpWidget(
          MaterialApp(
            home: Center(child: TableFan(count: 3, pile: pile)),
          ),
        );
        expect(back, findsNWidgets(3));
        expect(tester.getCenter(back.at(1)), tester.getCenter(fan));
      }
    },
  );
  testWidgets('two-deck flights keep timing across resize and rematch', (
    tester,
  ) async {
    final view = BluffEngine.newGame(
      BluffConfig(
        playerIds: const ['A', 'B', 'C', 'D'],
        deckCount: 2,
        direction: TurnDirection.clockwise,
      ),
      random: Random(321),
    ).publicView();
    Widget table(double width, int match) => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: width,
          height: 320,
          child: MasterTableView(
            key: ValueKey(match),
            publicView: view,
            gameLog: const [],
            compact: true,
          ),
        ),
      ),
    );
    Finder card(int i) => find.byKey(ValueKey('deal_$i'));
    await tester.pumpWidget(table(400, 1));
    await tester.pump(const Duration(milliseconds: 775));
    for (var i = 0; i < 12; i++) {
      expect(
        card(i),
        i >= 4 && i <= 7 ? findsOneWidget : findsNothing,
        reason: 'flight $i',
      );
    }
    final before = tester.getCenter(card(5));
    await tester.pumpWidget(table(560, 1));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.getCenter(card(5)).dx, greaterThan(before.dx));
    await tester.pump(const Duration(milliseconds: 409));
    expect(card(0), findsNothing);
    expect(card(9), findsOneWidget);
    expect(card(11), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 350));
    expect(card(11), findsNothing);
    await tester.pumpWidget(table(400, 2));
    await tester.pump(const Duration(milliseconds: 60));
    expect(card(0), findsOneWidget);
    expect(card(11), findsNothing);
    await tester.pumpAndSettle();
  });
  testWidgets('pile keeps a bounded set of staggered backs', (tester) async {
    for (final count in [0, 1, 2, 104]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(child: TablePile(count: count)),
        ),
      );
      expect(find.byType(CardBack), findsNWidgets(count.clamp(0, 8)));
      if (count > 0) {
        expect(find.byKey(ValueKey('pileLayer_${count - 1}')), findsOneWidget);
      }
    }
    expect(pilePose(1).offset.dx, greaterThan(0));
    expect(pilePose(2).offset.dx, lessThan(0));
  });
  testWidgets('compact seat separates latest play from remaining cards', (
    tester,
  ) async {
    var state = _sampleState();
    Future<void> render() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              child: MasterTableView(
                compact: true,
                publicView: state.publicView(),
                gameLog: const [],
                playerNames: const {
                  'A': 'A very long name for this narrow phone',
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render();
    state = BluffEngine.apply(
      state,
      const PlayCardsAction(
        playerId: 'A',
        cardIds: ['a1', 'a2'],
        declaredRank: Rank.ace,
      ),
    ).state;
    await render();
    expect(
      find.text('A very long name for this narrow phone declared'),
      findsOneWidget,
    );
    expect(find.text('2 × A'), findsOneWidget);
    expect(find.text('2 Aces'), findsOneWidget);
    expect(find.text(' • 1'), findsNothing);
    state = BluffEngine.apply(state, const PassAction(playerId: 'B')).state;
    await render();
    expect(
      find.text('A very long name for this narrow phone declared'),
      findsOneWidget,
    );
    expect(find.text('2 × A'), findsOneWidget);
    state = BluffEngine.apply(
      state,
      const PlayCardsAction(
        playerId: 'C',
        cardIds: ['c1'],
        declaredRank: Rank.ace,
      ),
    ).state;
    await render();
    expect(
      find.text('A very long name for this narrow phone declared'),
      findsNothing,
    );
    expect(find.text('C declared'), findsOneWidget);
    expect(find.text('1 × A'), findsOneWidget);
    expect(find.text('1 Ace'), findsOneWidget);
  });
  testWidgets('table deals, plays, passes and discards backs without replay', (
    tester,
  ) async {
    var state = _sampleState();
    Widget table() => MaterialApp(
      home: Scaffold(
        body: MasterTableView(
          publicView: state.publicView(),
          gameLog: const [],
        ),
      ),
    );
    Future<void> advance(BluffAction action) async {
      state = BluffEngine.apply(state, action).state;
      await tester.pumpWidget(table());
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byType(PlayingCardWidget), findsNothing);
    }

    await tester.pumpWidget(table());
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.byKey(const ValueKey('deal_0')), findsOneWidget);
    await advance(
      const PlayCardsAction(
        playerId: 'A',
        cardIds: ['a1', 'a2'],
        declaredRank: Rank.ace,
      ),
    );
    expect(find.byKey(const ValueKey('play_0')), findsOneWidget);
    final bottom = find.byKey(const ValueKey('pileLayer_0'));
    final second = find.byKey(const ValueKey('pileLayer_1'));
    expect(bottom, findsNothing);
    await tester.pump(const Duration(milliseconds: 270));
    expect(bottom, findsOneWidget);
    expect(second, findsNothing);
    expect(find.byKey(const ValueKey('play_1')), findsOneWidget);
    Offset center(Finder layer) => tester.getCenter(
      find.descendant(of: layer, matching: find.byType(CardBack)),
    );
    final anchor = center(bottom);
    await tester.pumpAndSettle();
    await tester.pumpWidget(table());
    expect(center(bottom), anchor);
    expect(center(second), isNot(anchor));
    expect(find.byKey(const ValueKey('play_0')), findsNothing);
    await advance(const PassAction(playerId: 'B'));
    expect(find.text('PASS'), findsOneWidget);
    await advance(const PassAction(playerId: 'C'));
    await advance(const PassAction(playerId: 'A'));
    expect(find.byKey(const ValueKey('discard_0')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('discard_0')), findsNothing);
    expect(find.text('×2'), findsNothing);
    expect(bottom, findsNothing);
    expect(second, findsNothing);
  });

  testWidgets(
    'public seats stay separate across screen sizes and large groups',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final (size, count, compact) in [
        (const Size(360, 720), 6, false),
        (const Size(900, 480), 7, false),
        (const Size(320, 600), 12, false),
        (const Size(360, 230), 4, true),
      ]) {
        tester.view.physicalSize = size;
        final ids = List.generate(count, (i) => 'P$i');
        final start = BluffEngine.fromHands(
          playerIds: ids,
          direction: TurnDirection.clockwise,
          hands: {
            for (final id in ids)
              id: [
                _c(id, Suit.spades, Rank.ace),
                _c('b$id', Suit.hearts, Rank.king),
              ],
          },
        );
        final view = BluffEngine.apply(
          start,
          const PlayCardsAction(
            playerId: 'P0',
            cardIds: ['P0'],
            declaredRank: Rank.ace,
          ),
        ).state.publicView();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MasterTableView(
                compact: compact,
                publicView: view,
                gameLog: const ['P0 played a card'],
                playerNames: const {'P1': 'A very long player name'},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(PlayingCardWidget), findsNothing);
        expect(find.text('1 × A'), findsOneWidget);
        final rects = <Rect>[
          tester.getRect(find.byKey(const ValueKey('tablePile'))),
        ];
        for (final id in ids) {
          final seat = tester.getRect(find.byKey(ValueKey('seat_$id')));
          expect(rects.any(seat.overlaps), isFalse, reason: '$id at $size');
          expect(seat.left, greaterThanOrEqualTo(0));
          expect(seat.right, lessThanOrEqualTo(size.width));
          expect(seat.bottom, lessThanOrEqualTo(size.height));
          rects.add(seat);
        }
        if (count == 6 || count == 7) {
          expect(rects.skip(1).any((r) => r.top > rects.first.bottom), isTrue);
          expect(rects.skip(1).any((r) => r.bottom < rects.first.top), isTrue);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets(
    'privacy hides selections, peeks temporarily and stays hidden on resume',
    (tester) async {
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
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hide hand'));
      await tester.pump();
      expect(find.byType(PlayingCardWidget), findsNothing);
      expect(find.textContaining('Playing as 1 '), findsNothing);
      expect(find.text('Pile: 0'), findsOneWidget);
      await tester.pumpAndSettle();
      final peek = find.text('Hold to peek');
      final hold = await tester.startGesture(tester.getCenter(peek));
      await tester.pumpAndSettle();
      expect(find.textContaining('Playing as 1 '), findsOneWidget);
      await hold.up();
      await tester.pump();
      expect(find.textContaining('Playing as 1 '), findsNothing);
      await tester.tap(find.byTooltip('Show hand'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Playing as 1 '), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(peek, findsOneWidget);
      expect(find.byType(PlayingCardWidget), findsNothing);
      final interrupted = await tester.startGesture(tester.getCenter(peek));
      await tester.pump();
      expect(find.textContaining('Playing as 1 '), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(PlayingCardWidget), findsNothing);
      await interrupted.cancel();
    },
  );

  testWidgets(
    'truthful claim merges into the challenger stack only on landing',
    (tester) async {
      var state = BluffEngine.fromHands(
        playerIds: const ['A', 'B', 'C'],
        direction: TurnDirection.clockwise,
        hands: {
          'A': [
            _c('ace1', Suit.spades, Rank.ace),
            _c('k', Suit.clubs, Rank.king),
          ],
          'B': [_c('ace2', Suit.hearts, Rank.ace)],
          'C': [_c('q', Suit.clubs, Rank.queen)],
        },
      );
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['ace1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      Widget screen() => MaterialApp(
        home: Scaffold(
          body: HandView(
            playerView: state.viewFor('B'),
            onPlay: (_, _) {},
            onPass: () {},
            onChallenge: () {},
          ),
        ),
      );
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;
      await tester.pumpWidget(screen());
      await tester.pump(const Duration(milliseconds: 150));
      final badge = find.byKey(const ValueKey('badge_ace'));
      expect(find.byKey(const ValueKey('incoming_ace1')), findsNothing);
      await tester.pump(const Duration(milliseconds: 450));
      expect(find.textContaining('Private Reveal'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1350));
      expect(find.byKey(const ValueKey('incoming_ace1')), findsOneWidget);
      expect(badge, findsNothing);
      expect(find.text('+1'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('+1'), findsOneWidget);
      expect(
        find.descendant(of: badge, matching: find.text('2')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Show individual cards'));
      await tester.pumpAndSettle();
      expect(badge, findsNothing);
      expect(find.byKey(const ValueKey('received_card_ace1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lower_card_ace2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('upper_ace2')), findsOneWidget);
      expect(find.byKey(const ValueKey('lower_card_ace1')), findsOneWidget);
      await tester.tap(find.byTooltip('Group by rank'));
      await tester.pumpAndSettle();
      expect(find.text('1/2'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lower_ace')));
      await tester.pumpAndSettle();
      expect(find.text('+1'), findsNothing);
    },
  );

  testWidgets(
    'unseen rank survives scrolling and refresh with reduced motion',
    (tester) async {
      var state = BluffEngine.fromHands(
        playerIds: const ['A', 'B', 'C'],
        direction: TurnDirection.clockwise,
        hands: {
          'A': [
            _c('k1', Suit.spades, Rank.king),
            _c('k2', Suit.clubs, Rank.king),
            _c('a', Suit.spades, Rank.ace),
          ],
          'B': [
            for (final rank in Rank.values) _c(rank.name, Suit.hearts, rank),
          ],
          'C': [_c('q', Suit.clubs, Rank.queen)],
        },
      );
      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['k1', 'k2'],
          declaredRank: Rank.king,
        ),
      ).state;
      Widget screen() => MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: SizedBox(
              width: 360,
              child: HandView(
                playerView: state.viewFor('B'),
                onPlay: (_, _) {},
                onPass: () {},
                onChallenge: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      expect(find.text('+2'), findsNothing);
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();
      final marker = find.text('+2');
      expect(marker.hitTestable(), findsNothing);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpWidget(screen());
      await tester.fling(
        find.byKey(const ValueKey('lower_three')),
        const Offset(-140, 0),
        4500,
      );
      await tester.pumpAndSettle();
      expect(marker.hitTestable(), findsOneWidget);
      await tester.tap(marker);
      await tester.pumpAndSettle();
      expect(marker, findsNothing);
      expect(find.text('Play'), findsOneWidget);
    },
  );

  testWidgets(
    'collection flies once to the recipient and only backs are public',
    (tester) async {
      var state = BluffEngine.apply(
        _sampleState(),
        const PlayCardsAction(
          playerId: 'A',
          cardIds: ['a1', 'a2'],
          declaredRank: Rank.ace,
        ),
      ).state;
      Widget screen(String id) => MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              MasterTableView(
                publicView: state.publicView(),
                compact: true,
                gameLog: const [],
              ),
              Expanded(
                child: HandView(
                  playerView: state.viewFor(id),
                  onPlay: (_, _) {},
                  onPass: () {},
                  onChallenge: () {},
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(screen('A'));
      await tester.pumpAndSettle();
      state = BluffEngine.apply(
        state,
        const ChallengeAction(playerId: 'B'),
      ).state;
      await tester.pumpWidget(screen('A'));
      await tester.pump(const Duration(milliseconds: 150));
      final incoming = find.byKey(const ValueKey('incoming_a1'));
      expect(find.text('B challenges A'), findsOneWidget);
      expect(incoming, findsNothing);
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.text('Bluff caught'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 900));
      expect(incoming, findsOneWidget);
      expect(find.byKey(const ValueKey('incoming_a2')), findsNothing);
      expect(find.byKey(const ValueKey('collectionBack_0')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(MasterTableView),
          matching: find.byType(PlayingCardWidget),
        ),
        findsNothing,
      );
      final art = find.descendant(
        of: incoming,
        matching: find.byType(AnimatedContainer),
      );
      final initialArt = tester.widget(art);
      final start = tester.getCenter(incoming);
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.getCenter(incoming).dy, greaterThan(start.dy));
      expect(tester.widget(art), same(initialArt));
      expect(find.byKey(const ValueKey('incoming_a2')), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pumpWidget(screen('A'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(incoming, findsNothing);
      expect(find.byKey(const ValueKey('collectionBack_0')), findsNothing);
      expect(find.byKey(const ValueKey('lower_king')), findsOneWidget);
      await tester.pumpWidget(screen('C'));
      expect(incoming, findsNothing);
    },
  );

  testWidgets('Mode 1 keeps privacy and live state during a divider drag', (
    WidgetTester tester,
  ) async {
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

    expect(find.byTooltip('A • 3'), findsNothing);
    expect(find.text('Your cards: 3'), findsOneWidget);
    expect(find.text('Pile: 0'), findsOneWidget);

    final handle = find.byKey(const ValueKey('tableGrip'));
    final drag = await tester.startGesture(tester.getCenter(handle));
    await drag.moveBy(const Offset(0, 36));
    await tester.pump();
    await tester.tap(find.byTooltip('Hide hand'));
    await tester.pumpAndSettle();
    expect(find.text('Hand hidden • Your turn'), findsOneWidget);
    expect(find.text('Your cards: 3'), findsNothing);
    expect(find.text('Anyone can start'), findsOneWidget);
    container
        .read(bluffControllerProvider.notifier)
        .playCards(playerId: 'A', cardIds: ['a2'], declaredRank: Rank.ace);
    await drag.moveBy(const Offset(0, 12));
    await tester.pumpAndSettle();
    expect(find.text('Hand hidden'), findsOneWidget);
    expect(find.text('Pile: 1'), findsOneWidget);
    expect(find.byTooltip('A • 2'), findsNothing);
    expect(find.byType(PlayingCardWidget), findsNothing);
    await drag.up();
    await tester.tap(find.byTooltip('Show hand'));
    await tester.pumpAndSettle();
    expect(find.text('Your cards: 2'), findsOneWidget);
    expect(find.byType(PlayingCardWidget), findsNWidgets(2));
  });
  testWidgets(
    'Mode 1: switchable Table/Hand tabs + collapsible half/half + challenger-only reveal',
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

      expect(find.byTooltip('A • 3'), findsNothing);
      expect(find.text('A'), findsWidgets);
      expect(find.text('Pile: 0'), findsOneWidget);

      final handle = find.byKey(const ValueKey('tableGrip'));
      expect(find.text('Anyone can start'), findsOneWidget);
      expect(find.bySemanticsLabel('Collapse table'), findsOneWidget);
      final startY = tester.getCenter(handle).dy;
      final bar = tester.widget(find.byType(AppBar));
      final drag = await tester.startGesture(tester.getCenter(handle));
      var rebuilt = 0;
      for (var i = 0; i < 6; i++) {
        await drag.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
        if (!identical(bar, tester.widget(find.byType(AppBar)))) rebuilt++;
      }
      await drag.up();
      await tester.pumpAndSettle();
      expect(tester.getCenter(handle).dy, greaterThan(startY));
      expect(rebuilt, 0);
      // Option 2: collapse table, then expand back
      await tester.tap(find.byKey(const ValueKey('tableGrip')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MasterTableView),
          matching: find.text('A'),
        ),
        findsNothing,
      );
      await tester.tap(find.textContaining('Pile: 0'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MasterTableView),
          matching: find.text('A'),
        ),
        findsWidgets,
      );

      // Option 1: switch to Table/Card Tabs without losing hand
      await tester.tap(find.byTooltip('Switch to Table / Card Tabs'));
      await tester.pumpAndSettle();
      expect(find.text('Master Table'), findsOneWidget);
      expect(find.text('My Hand • Your Turn'), findsOneWidget);
      await tester.tap(find.text('My Hand • Your Turn'));
      await tester.pumpAndSettle();
      expect(find.byType(PlayingCardWidget), findsNWidgets(3));

      // Switch back to Half/Half and play
      await tester.tap(find.byTooltip('Switch to Half Table / Half Hand'));
      await tester.pumpAndSettle();

      final picker = find.byKey(const ValueKey('declarationRanks'));
      expect(
        tester
            .widgetList<Text>(
              find.descendant(of: picker, matching: find.byType(Text)),
            )
            .map((t) => t.data),
        'A 2 3 4 5 6 7 8 9 10 J Q K'.split(' '),
      );
      await tester.tap(find.byType(PlayingCardWidget).first);
      await tester.pump();
      await tester.tap(find.descendant(of: picker, matching: find.text('A')));
      await tester.pump();
      await tester.ensureVisible(find.text('Play 1'));
      await tester.tap(find.text('Play 1'));
      await tester.pumpAndSettle();

      expect(find.text('Pile: 1'), findsOneWidget);
      expect(find.text('1 × A'), findsOneWidget);

      await tester.tap(find.byTooltip('Dev Seat Switcher'));
      await tester.pumpAndSettle();
      final seats = find
          .ancestor(of: find.text('DEV SEAT: '), matching: find.byType(Row))
          .first;
      await tester.tap(find.descendant(of: seats, matching: find.text('B')));
      await tester.pumpAndSettle();

      expect(find.text('A declared'), findsOneWidget);
      expect(find.text('1 × A'), findsOneWidget);
      expect(picker, findsNothing);
      await tester.ensureVisible(find.text('Challenge'));
      await tester.tap(find.text('Challenge'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Private Reveal'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide hand'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Private Reveal'), findsNothing);
      await tester.tap(find.byTooltip('Show hand'));
      await tester.pumpAndSettle();

      await tester.tap(find.descendant(of: seats, matching: find.text('C')));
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
    expect(find.byTooltip('Hide hand'), findsNothing);
    expect(find.text('Game Log'), findsOneWidget);
    expect(find.byType(PlayingCardWidget), findsNothing);
  });

  testWidgets(
    'Mode 3: Player Device uses unified split Master Table with collapse & expand',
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

      expect(find.text('Pile: 0'), findsOneWidget);
      expect(find.byTooltip('A • 3'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(MasterTableView),
          matching: find.text('A'),
        ),
        findsWidgets,
      );

      await tester.tap(find.byKey(const ValueKey('tableGrip')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MasterTableView),
          matching: find.text('A'),
        ),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey('tableGrip')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MasterTableView),
          matching: find.text('A'),
        ),
        findsWidgets,
      );
    },
  );

  testWidgets('JoinGameScreen requires only a room code by default', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: JoinGameScreen())),
    );

    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Advanced'), findsOneWidget);
    await tester.tap(find.text('Join Room'));
    await tester.pump();
    expect(find.text('Enter the 4-digit Room Code.'), findsOneWidget);
  });

  testWidgets(
    'Multiplayer regression: HostLobbyScreen receives Player B join and enables Start Game',
    (WidgetTester tester) async {
      await tester.runAsync(() async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: HostLobbyScreen(hostName: 'Host A')),
          ),
        );
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        await tester.pump();

        var session = container.read(sessionControllerProvider);
        expect(session.snapshot?.lobby?.players.length, equals(1));
        expect(
          container
              .read(sessionControllerProvider.notifier)
              .validateStart(const BluffSessionConfig(hostPlays: true))
              .canStart,
          isFalse,
        );

        // Remote Player B connects over WebSocket to the live HostLobbyScreen authority
        final remoteB = BluffSessionClient(
          host: '127.0.0.1',
          port: session.port,
          playerName: 'Player B',
          joinCode: session.snapshot!.lobby!.joinCode,
        );
        addTearDown(remoteB.dispose);
        await remoteB.connect();
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await tester.pump();

        session = container.read(sessionControllerProvider);
        expect(session.snapshot?.lobby?.players.length, equals(2));
        expect(find.text('Player B'), findsOneWidget);
        expect(find.text('Connected Players (2)'), findsOneWidget);

        // Navigate via Choose Game -> Game Library -> Bluff -> Configure Game -> Start Game enabled!
        await tester.tap(find.text('Choose Game'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Bluff'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(CreateBluffGameScreen), findsOneWidget);
        expect(find.text('Eligible Players (2)'), findsOneWidget);
        expect(find.text('Host A • Player B'), findsOneWidget);

        final startBtn = tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Start Game'),
        );
        expect(startBtn.onPressed, isNotNull);

        await container
            .read(sessionControllerProvider.notifier)
            .leaveOrCancel();
      });
    },
  );

  testWidgets('WaitingLobbyScreen displays authoritative lobby state', (
    WidgetTester tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: WaitingLobbyScreen()),
      ),
    );

    expect(find.text('Waiting Lobby'), findsOneWidget);
  });
}
