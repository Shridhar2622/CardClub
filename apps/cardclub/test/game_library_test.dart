import 'package:cardclub/features/bluff/session_controller.dart';
import 'package:cardclub/features/lobby/bluff_rules_screen.dart';
import 'package:cardclub/features/lobby/bot_setup_screen.dart';
import 'package:cardclub/features/lobby/create_bluff_game_screen.dart';
import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/game_catalog.dart';
import 'package:cardclub/features/lobby/game_details_screen.dart';
import 'package:cardclub/features/lobby/game_library_screen.dart';
import 'package:cardclub/features/lobby/host_lobby_screen.dart';
import 'package:cardclub/features/role_select/home_card_fan.dart';
import 'package:cardclub/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'HOME.3: Explore Games flow opens GameLibrary, Bluff Details, BotSetup, How to Play, and Play with Friends (preselected)',
    (tester) async {
      await tester.runAsync(() async {
        final oldName = displayName.value;
        addTearDown(() => displayName.value = oldName);
        displayName.value = 'Sam';

        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Explore Games'));
        await tester.pumpAndSettle();

        expect(find.byType(GameLibraryScreen), findsOneWidget);
        expect(find.text('Bluff'), findsOneWidget);
        expect(find.text('2+ players'), findsOneWidget);
        expect(find.textContaining('Coming Soon'), findsNothing);
        expect(tester.takeException(), isNull);

        final fan = tester.widget<HomeCardFan>(find.byType(HomeCardFan));
        expect(fan.cascade, isTrue);

        // Duplicate taps on Bluff open only one GameDetailsScreen.
        await tester.tap(find.text('Bluff'));
        await tester.tap(find.text('Bluff'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(find.byType(GameDetailsScreen), findsOneWidget);
        expect(find.text('Play with Bots'), findsOneWidget);
        expect(find.text('How to Play'), findsOneWidget);
        expect(find.text('Play with Friends'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // How to Play opens BluffRulesScreen and returns cleanly.
        await tester.ensureVisible(find.text('How to Play'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('How to Play'));
        await tester.pumpAndSettle();
        expect(find.byType(BluffRulesScreen), findsOneWidget);
        expect(find.text('Objective'), findsOneWidget);
        expect(find.text('Declaring a Rank'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Challenging & Penalties'),
          200,
        );
        expect(find.text('Challenging & Penalties'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Winning & Final-Card Challenge'),
          200,
        );
        expect(find.text('Winning & Final-Card Challenge'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(GameDetailsScreen), findsOneWidget);

        // Play with Bots opens BotSetupScreen and returns cleanly.
        await tester.tap(find.text('Play with Bots'));
        await tester.pumpAndSettle();
        expect(find.byType(BotSetupScreen), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(GameDetailsScreen), findsOneWidget);

        // Play with Friends opens HostLobbyScreen with Bluff preselected.
        await tester.ensureVisible(find.text('Play with Friends'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Play with Friends'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        expect(find.byType(HostLobbyScreen), findsOneWidget);
        expect(find.text('Configure Bluff'), findsOneWidget);

        // Tapping Configure Bluff goes straight to CreateBluffGameScreen (no double selection).
        await tester.tap(find.text('Configure Bluff'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(CreateBluffGameScreen), findsOneWidget);

        // Back out cleanly and cancel hosting.
        await tester.pageBack();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.binding.handlePopRoute();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      });
    },
  );

  testWidgets(
    'HOME.3: Multiplayer Choose Game opens GameLibraryScreen, preserves room, and returns cleanly on Android Back',
    (tester) async {
      await tester.runAsync(() async {
        final container = ProviderContainer();
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: HostLobbyScreen(hostName: 'Host')),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 120));
        await tester.pumpAndSettle();

        final roomCode = container
            .read(sessionControllerProvider)
            .snapshot!
            .lobby!
            .joinCode;

        await tester.tap(find.text('Choose Game'));
        await tester.pumpAndSettle();
        expect(find.byType(GameLibraryScreen), findsOneWidget);
        expect(find.text('Choose Game'), findsOneWidget);

        // Android Back returns to HostLobbyScreen without recreating room.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(HostLobbyScreen), findsOneWidget);
        expect(
          container.read(sessionControllerProvider).snapshot!.lobby!.joinCode,
          roomCode,
        );
      });
    },
  );

  test('HOME.3: GameCatalog separates metadata from navigation and engine', () {
    expect(GameCatalog.games, hasLength(1));
    expect(GameCatalog.byId('bluff')?.title, 'Bluff');
    expect(GameCatalog.byId('unknown'), isNull);
  });
}
