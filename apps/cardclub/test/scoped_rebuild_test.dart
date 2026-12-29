import 'package:cardclub/features/bluff/bluff_game_screen.dart';
import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/hand_view/hand_view.dart';
import 'package:cardclub/features/table_view/master_table_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:game_engine/game_engine.dart';
import 'package:material_ui/material_ui.dart';
import 'package:networking/networking.dart';
import 'package:shared_models/shared_models.dart';

class _RebuildTestSessionController extends SessionController {
  _RebuildTestSessionController(this._initial);

  final SessionUiState _initial;

  @override
  SessionUiState build() => _initial;

  void emitUnrelatedDiagnosticsAndNetworkMeta() {
    state = state.copyWith(
      isBusy: !state.isBusy,
      port: state.port + 1,
      selectedHostIp: '192.168.43.2',
      snapshot: state.snapshot!.copyWith(
        reconnectToken: 'tok_2',
        diagnostics: const [
          ConnectionDiagnosticEntry(
            stage: ConnectionStage.lobbyUpdateReceived,
            ok: true,
            detail: 'ping 1',
          ),
        ],
      ),
    );
  }

  void emitGameplayState(BluffState nextState) {
    state = state.copyWith(
      snapshot: state.snapshot!.copyWith(
        publicView: nextState.publicView(),
        privateView: nextState.viewFor('p_1'),
        gameLog: const ['Host played 1 Ace'],
      ),
    );
  }
}

void main() {
  testWidgets(
    'BluffGameScreen skips MasterTableView and HandView rebuilds on unrelated session updates, while rebuilding on gameplay updates',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final initialGame = BluffEngine.fromHands(
        playerIds: const ['p_1', 'p_2'],
        direction: TurnDirection.clockwise,
        hands: {
          'p_1': [
            PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'a1'),
            PlayingCard(suit: Suit.hearts, rank: Rank.king, cardId: 'a2'),
          ],
          'p_2': [
            PlayingCard(suit: Suit.clubs, rank: Rank.queen, cardId: 'b1'),
          ],
        },
      );

      final ctrl = _RebuildTestSessionController(
        SessionUiState(
          isHost: true,
          port: 8765,
          snapshot: BluffClientSnapshot(
            connected: true,
            sessionId: 'sess_reb',
            playerId: 'p_1',
            reconnectToken: 'tok_1',
            lobby: const LobbySnapshot(
              version: 1,
              sessionId: 'sess_reb',
              joinCode: '1234',
              hostPlayerId: 'p_1',
              gameStarted: true,
              players: [
                LobbyPlayer(
                  playerId: 'p_1',
                  name: 'Host',
                  isHost: true,
                  connected: true,
                ),
                LobbyPlayer(
                  playerId: 'p_2',
                  name: 'Guest',
                  isHost: false,
                  connected: true,
                ),
              ],
            ),
            config: const BluffSessionConfig(),
            gameStarted: true,
            publicView: initialGame.publicView(),
            privateView: initialGame.viewFor('p_1'),
            gameLog: const [],
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [sessionControllerProvider.overrideWith(() => ctrl)],
          child: const MaterialApp(home: BluffGameScreen(isMultiplayer: true)),
        ),
      );
      await tester.pumpAndSettle();

      final tableBefore = tester.widget<MasterTableView>(
        find.byType(MasterTableView),
      );
      final handBefore = tester.widget<HandView>(find.byType(HandView));

      // 3 consecutive unrelated updates (diagnostics, port, ip, isBusy, reconnectToken).
      for (var i = 0; i < 3; i++) {
        ctrl.emitUnrelatedDiagnosticsAndNetworkMeta();
        await tester.pump();
      }

      // Exact same widget instances (0 rebuilds of MasterTableView or HandView).
      expect(
        identical(
          tableBefore,
          tester.widget<MasterTableView>(find.byType(MasterTableView)),
        ),
        isTrue,
      );
      expect(
        identical(handBefore, tester.widget<HandView>(find.byType(HandView))),
        isTrue,
      );

      // Legitimate gameplay update DOES rebuild MasterTableView & HandView.
      final afterPlay = BluffEngine.apply(
        initialGame,
        const PlayCardsAction(
          playerId: 'p_1',
          cardIds: ['a1'],
          declaredRank: Rank.ace,
        ),
      ).state;
      ctrl.emitGameplayState(afterPlay);
      await tester.pumpAndSettle();

      expect(
        identical(
          tableBefore,
          tester.widget<MasterTableView>(find.byType(MasterTableView)),
        ),
        isFalse,
      );
      expect(
        identical(handBefore, tester.widget<HandView>(find.byType(HandView))),
        isFalse,
      );
      expect(find.text('Pile: 1'), findsOneWidget);
      expect(find.text('Your cards: 1'), findsOneWidget);
    },
  );
}
