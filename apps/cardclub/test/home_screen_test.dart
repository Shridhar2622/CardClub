import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/features/lobby/game_library_screen.dart';
import 'package:cardclub/features/role_select/home_card_fan.dart';
import 'package:cardclub/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'HOME.1: homepage renders ordered elements, fits standard phone without scrolling, and handles narrow screens',
    (tester) async {
      final oldName = displayName.value;
      addTearDown(() => displayName.value = oldName);
      displayName.value = 'Sam';

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
      await tester.pumpAndSettle();

      // No first-time prompt for returning user.
      expect(find.text('What should we call you?'), findsNothing);
      expect(displayName.value, 'Sam');

      // Verify all 8 elements exist and vertical order is top-to-bottom.
      final settingsTop = tester
          .getTopLeft(find.byIcon(Icons.settings_outlined))
          .dy;
      final fanTop = tester.getTopLeft(find.byType(HomeCardFan)).dy;
      final titleTop = tester.getTopLeft(find.text('CardClub')).dy;
      final nameTop = tester.getTopLeft(find.text('Sam')).dy;
      final hostTop = tester.getTopLeft(find.text('Host Game')).dy;
      final joinTop = tester.getTopLeft(find.text('Join Game')).dy;
      final exploreTop = tester.getTopLeft(find.text('Explore Games')).dy;
      final footerTop = tester.getTopLeft(find.text('No internet needed')).dy;

      expect(settingsTop, lessThan(fanTop));
      expect(fanTop, lessThan(titleTop));
      expect(titleTop, lessThan(nameTop));
      expect(nameTop, lessThan(hostTop));
      expect(hostTop, lessThan(joinTop));
      expect(joinTop, lessThan(exploreTop));
      expect(exploreTop, lessThan(footerTop));
      expect(find.text('Play offline with bots'), findsOneWidget);

      // Standard phone fits without scrolling (maxScrollExtent == 0).
      final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(scrollable.position.maxScrollExtent, 0.0);
      expect(
        tester.getBottomRight(find.text('No internet needed')).dy,
        lessThanOrEqualTo(844),
      );

      // Narrow screen (320x568) renders cleanly without overflow.
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('HOME.1: first-time user is prompted to enter display name', (
    tester,
  ) async {
    final oldName = displayName.value;
    addTearDown(() => displayName.value = oldName);
    displayName.value = '';

    await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
    await tester.pumpAndSettle();

    expect(find.text('What should we call you?'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Alex');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(displayName.value, 'Alex');
    expect(find.text('Alex'), findsOneWidget);
  });

  testWidgets(
    'HOME.1: settings sheet shows Sounds, Haptics, Display Name, and collapsed Advanced diagnostics',
    (tester) async {
      final oldName = displayName.value;
      addTearDown(() => displayName.value = oldName);
      displayName.value = 'Sam';

      await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);
      expect(find.text('Display Name'), findsOneWidget);
      expect(find.text('Sounds'), findsOneWidget);
      expect(find.text('Haptics'), findsOneWidget);
      expect(find.text('Advanced'), findsOneWidget);

      // Latency diagnostics hidden until Advanced is expanded.
      expect(find.text('Latency & Render Diagnostics'), findsNothing);
      await tester.tap(find.text('Advanced'));
      await tester.pumpAndSettle();
      expect(find.text('Latency & Render Diagnostics'), findsOneWidget);
    },
  );

  testWidgets('HOME.1: Explore Games opens GameLibraryScreen', (tester) async {
    final oldName = displayName.value;
    addTearDown(() => displayName.value = oldName);
    displayName.value = 'Sam';

    await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Explore Games'));
    await tester.pumpAndSettle();

    expect(find.byType(GameLibraryScreen), findsOneWidget);
  });
}
