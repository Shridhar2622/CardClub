import 'package:cardclub/features/bluff/game_feedback.dart';
import 'package:cardclub/features/feedback/cardclub_feedback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const feedbackChannel = MethodChannel('cardclub/feedback');

  List<Map<String, Object?>> installMockChannels({
    required Map<String, Object?> storedPrefs,
    List<String>? hapticCalls,
  }) {
    final played = <Map<String, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(feedbackChannel, (call) async {
          if (call.method == 'read') {
            return Map<String, Object?>.from(storedPrefs);
          }
          if (call.method == 'save') {
            final args = call.arguments as Map<Object?, Object?>;
            for (final entry in args.entries) {
              if (entry.key is String) {
                storedPrefs[entry.key as String] = entry.value;
              }
            }
            return null;
          }
          if (call.method == 'play') {
            final args = call.arguments;
            if (args is Map) {
              played.add(Map<String, Object?>.from(args));
            } else if (args is String) {
              played.add(<String, Object?>{'clip': args});
            }
            return null;
          }
          return null;
        });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            hapticCalls?.add('${call.arguments}');
          }
          return null;
        });

    return played;
  }

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(feedbackChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('preferences load, sync, and preserve unrelated setup keys', () async {
    final stored = <String, Object?>{
      'Sounds': false,
      'Haptics': true,
      'Bot reactions': false,
      'setupDeckCount': 2,
      'cardBack': 5,
    };
    final played = installMockChannels(storedPrefs: stored);
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final service = container.read(cardClubFeedbackProvider.notifier);
    await service.ensureLoaded();

    expect(container.read(cardClubFeedbackProvider).sounds, isFalse);
    expect(container.read(cardClubFeedbackProvider).haptics, isTrue);
    expect(container.read(cardClubFeedbackProvider).botReactions, isFalse);

    // Sound disabled -> audio suppressed.
    service.emitAuthoritative(
      cue: FeedbackCue.play,
      sessionId: 's1',
      matchNumber: 1,
      stateVersion: 1,
    );
    await Future<void>.delayed(Duration.zero);
    expect(played, isEmpty);

    await service.setSounds(true);
    expect(stored['Sounds'], isTrue);
    expect(stored['setupDeckCount'], 2);
    expect(stored['cardBack'], 5);

    service.emitAuthoritative(
      cue: FeedbackCue.play,
      sessionId: 's1',
      matchNumber: 1,
      stateVersion: 2,
      volume: 0.5,
      rate: 1.04,
    );
    await Future<void>.delayed(Duration.zero);
    expect(played.length, 1);
    expect(played.single['clip'], 'play');
    expect(played.single['volume'], 0.5);
    expect(played.single['rate'], 1.04);
  });

  test('authoritative deduplication blocks duplicates, allows distinct cues in one version, and bounds history', () async {
    final played = installMockChannels(storedPrefs: <String, Object?>{});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final service = container.read(cardClubFeedbackProvider.notifier);
    await service.ensureLoaded();

    // Distinct cues in same stateVersion both fire.
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.challenge,
        sessionId: 's1',
        matchNumber: 1,
        stateVersion: 10,
      ),
      isTrue,
    );
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.collect,
        sessionId: 's1',
        matchNumber: 1,
        stateVersion: 10,
      ),
      isTrue,
    );

    // Duplicate (session, match, version, cue) is suppressed.
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.challenge,
        sessionId: 's1',
        matchNumber: 1,
        stateVersion: 10,
      ),
      isFalse,
    );

    // New matchNumber allows deal again.
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.deal,
        sessionId: 's1',
        matchNumber: 1,
        stateVersion: 0,
      ),
      isTrue,
    );
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.deal,
        sessionId: 's1',
        matchNumber: 1,
        stateVersion: 0,
      ),
      isFalse,
    );
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.deal,
        sessionId: 's1',
        matchNumber: 2,
        stateVersion: 0,
      ),
      isTrue,
    );

    await Future<void>.delayed(Duration.zero);
    expect(played.map((e) => e['clip']).toList(), <Object?>[
      'challenge',
      'collect',
      'deal',
      'deal',
    ]);

    // Bounded deduplication: after 64 newer entries, oldest key is evicted.
    for (var v = 100; v < 100 + CardClubFeedbackService.maxDedupeEntries; v++) {
      service.emitAuthoritative(
        cue: FeedbackCue.play,
        sessionId: 's1',
        matchNumber: 3,
        stateVersion: v,
        suppressed: true,
      );
    }
    expect(
      service.emitAuthoritative(
        cue: FeedbackCue.challenge,
        sessionId: 's1',
        matchNumber: 1,
        stateVersion: 10,
      ),
      isTrue,
    );
  });

  test('local cooldown, disabled haptics, and cancelPending cleanup', () async {
    final haptics = <String>[];
    final played = installMockChannels(
      storedPrefs: <String, Object?>{},
      hapticCalls: haptics,
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final service = container.read(cardClubFeedbackProvider.notifier);
    await service.ensureLoaded();

    // First local interaction fires; immediate second is throttled by cooldown.
    expect(
      service.emitLocal(
        FeedbackCue.cardPick,
        cooldown: const Duration(milliseconds: 80),
        playAudio: false,
        haptic: HapticPattern.selection,
      ),
      isTrue,
    );
    expect(
      service.emitLocal(
        FeedbackCue.cardPick,
        cooldown: const Duration(milliseconds: 80),
        playAudio: false,
        haptic: HapticPattern.selection,
      ),
      isFalse,
    );
    await Future<void>.delayed(const Duration(milliseconds: 90));
    expect(
      service.emitLocal(
        FeedbackCue.cardPick,
        cooldown: const Duration(milliseconds: 80),
        playAudio: false,
        haptic: HapticPattern.selection,
      ),
      isTrue,
    );
    expect(haptics.length, 2);

    // Double pulse schedules second haptic, cancelled by cancelPending().
    service.emitLocal(
      FeedbackCue.cardSlide,
      cooldown: Duration.zero,
      playAudio: false,
      haptic: HapticPattern.doublePulse,
    );
    expect(haptics.length, 3);
    service.cancelPending();
    await Future<void>.delayed(const Duration(milliseconds: 110));
    expect(haptics.length, 3);

    // Delayed authoritative cue cancelled by cancelPending().
    service.scheduleDelayed(
      delay: const Duration(milliseconds: 40),
      cue: FeedbackCue.collect,
      sessionId: 's1',
      matchNumber: 1,
      stateVersion: 5,
    );
    service.cancelPending();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(played, isEmpty);

    // Disabled haptics suppresses haptic calls.
    await service.setHaptics(false);
    service.emitLocal(
      FeedbackCue.cardPick,
      cooldown: Duration.zero,
      playAudio: false,
      haptic: HapticPattern.medium,
    );
    expect(haptics.length, 3);
  });

  testWidgets(
    'GameFeedback suppresses deal on reconnect and fires once per genuinely new match',
    (tester) async {
      final played = installMockChannels(storedPrefs: <String, Object?>{});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final freshMatch = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': const [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
          ],
          'b': const [
            PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'b1'),
          ],
        },
      );

      Widget buildFeedback(BluffPublicView view, {required int matchNumber}) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: GameFeedback(
              view: view,
              foreground: true,
              bots: false,
              fast: false,
              sessionId: 'sess_fx',
              matchNumber: matchNumber,
              child: const SizedBox.shrink(),
            ),
          ),
        );
      }

      // Mount Match 1 -> deal plays once.
      await tester.pumpWidget(
        buildFeedback(freshMatch.publicView(), matchNumber: 1),
      );
      await tester.pump();
      expect(played.where((e) => e['clip'] == 'deal').length, 1);

      // Re-mount / reconnect same match -> deal must NOT replay.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        buildFeedback(freshMatch.publicView(), matchNumber: 1),
      );
      await tester.pump();
      expect(played.where((e) => e['clip'] == 'deal').length, 1);

      // Rematch (matchNumber = 2) -> deal plays once for the new match.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        buildFeedback(freshMatch.publicView(), matchNumber: 2),
      );
      await tester.pump();
      expect(played.where((e) => e['clip'] == 'deal').length, 2);
    },
  );

  testWidgets(
    'FEEL.2 Bluff cues: play_multi, pass, turn_start, loss, and local card cues',
    (tester) async {
      final played = installMockChannels(storedPrefs: <String, Object?>{});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      var state = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': const [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
            PlayingCard(suit: Suit.hearts, rank: Rank.ace, cardId: 'a2'),
            PlayingCard(suit: Suit.diamonds, rank: Rank.ace, cardId: 'a3'),
          ],
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'b1'),
            PlayingCard(suit: Suit.diamonds, rank: Rank.two, cardId: 'b2'),
          ],
        },
      );

      Widget buildFeedback(BluffPublicView view, {String localPlayerId = 'b'}) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: GameFeedback(
              view: view,
              foreground: true,
              bots: false,
              fast: false,
              localPlayerId: localPlayerId,
              sessionId: 'sess_feel2',
              matchNumber: 1,
              child: Builder(
                builder: (ctx) => Column(
                  children: [
                    TextButton(
                      onPressed: () => GameFeedback.select(ctx),
                      child: const Text('Pick'),
                    ),
                    TextButton(
                      onPressed: () => GameFeedback.deselect(ctx),
                      child: const Text('Deselect'),
                    ),
                    TextButton(
                      onPressed: () => GameFeedback.slide(ctx),
                      child: const Text('Slide'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildFeedback(state.publicView()));
      await tester.pump();

      await tester.tap(find.text('Pick'));
      await tester.tap(find.text('Deselect'));
      await tester.tap(find.text('Slide'));
      await tester.pump();
      expect(
        played.map((e) => e['clip']).toList(),
        containsAll(<String>[
          'deal',
          'card_pick',
          'card_deselect',
          'card_slide',
        ]),
      );
      played.clear();

      state = BluffEngine.apply(
        state,
        const PlayCardsAction(
          playerId: 'a',
          cardIds: ['a1', 'a2'],
          declaredRank: Rank.ace,
        ),
      ).state;
      await tester.pumpWidget(buildFeedback(state.publicView()));
      // This fixture has no table or hand to deliver a landing callback.
      // Safety timer scales with the approved 570 ms multi-card default + stagger + 200 ms.
      await tester.pump(const Duration(milliseconds: 800));
      expect(
        played.map((e) => e['clip']).toList(),
        containsAll(<String>['play_multi', 'turn_start']),
      );
      played.clear();

      state = BluffEngine.apply(state, const PassAction(playerId: 'b')).state;
      await tester.pumpWidget(buildFeedback(state.publicView()));
      await tester.pump();
      expect(played.map((e) => e['clip']).toList(), contains('pass'));
      played.clear();

      final winState = BluffEngine.fromHands(
        playerIds: const ['a', 'b'],
        direction: TurnDirection.clockwise,
        hands: {
          'a': const [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
          ],
          'b': const [
            PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'b1'),
          ],
        },
      );
      await tester.pumpWidget(
        buildFeedback(winState.publicView(), localPlayerId: 'a'),
      );
      await tester.pump();
      played.clear();
      var next = BluffEngine.apply(
        winState,
        const PlayCardsAction(
          playerId: 'b',
          cardIds: ['b1'],
          declaredRank: Rank.king,
        ),
      ).state;
      await tester.pumpWidget(
        buildFeedback(next.publicView(), localPlayerId: 'a'),
      );
      await tester.pump();
      played.clear();
      next = BluffEngine.apply(next, const PassAction(playerId: 'a')).state;
      await tester.pumpWidget(
        buildFeedback(next.publicView(), localPlayerId: 'a'),
      );
      await tester.pump();
      expect(played.map((e) => e['clip']).toList(), contains('loss'));
    },
  );

  test('emitLobbyTransition fires lobby_join and lobby_disconnect once per version', () async {
    final played = installMockChannels(storedPrefs: <String, Object?>{});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final service = container.read(cardClubFeedbackProvider.notifier);
    await service.ensureLoaded();

    const l1 = LobbySnapshot(
      version: 1,
      sessionId: 'sess_l',
      joinCode: '1234',
      hostPlayerId: 'h',
      gameStarted: false,
      players: [
        LobbyPlayer(playerId: 'h', name: 'Host', isHost: true, connected: true),
      ],
    );
    const l2 = LobbySnapshot(
      version: 2,
      sessionId: 'sess_l',
      joinCode: '1234',
      hostPlayerId: 'h',
      gameStarted: false,
      players: [
        LobbyPlayer(playerId: 'h', name: 'Host', isHost: true, connected: true),
        LobbyPlayer(
          playerId: 'g1',
          name: 'Guest',
          isHost: false,
          connected: true,
        ),
      ],
    );
    const l3 = LobbySnapshot(
      version: 3,
      sessionId: 'sess_l',
      joinCode: '1234',
      hostPlayerId: 'h',
      gameStarted: false,
      players: [
        LobbyPlayer(playerId: 'h', name: 'Host', isHost: true, connected: true),
        LobbyPlayer(
          playerId: 'g1',
          name: 'Guest',
          isHost: false,
          connected: false,
        ),
      ],
    );

    service.emitLobbyTransition(l1, l2);
    service.emitLobbyTransition(l1, l2);
    service.emitLobbyTransition(l2, l3);
    await Future<void>.delayed(Duration.zero);

    expect(played.map((e) => e['clip']).toList(), <Object?>[
      'lobby_join',
      'lobby_disconnect',
    ]);
  });
}
