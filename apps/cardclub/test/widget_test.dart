import 'dart:ui' show Size;

import 'package:cardclub/features/lobby/display_name.dart';
import 'package:cardclub/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('small home keeps all modes reachable with a saved name', (
    tester,
  ) async {
    final old = displayName.value;
    addTearDown(() => displayName.value = old);
    displayName.value = 'A long saved name for a small phone';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 440);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(const ProviderScope(child: CardClubApp()));
    expect(find.text(displayName.value), findsOneWidget);
    for (final label in ['Host Game', 'Join Game', 'Play with Bots']) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
  });
  testWidgets('Home screen renders Host Game and Join Game', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: CardClubApp()));

    expect(find.text('CardClub'), findsOneWidget);
    expect(find.text('Host Game'), findsOneWidget);
    expect(find.text('Join Game'), findsOneWidget);
    expect(find.text('Spike Host'), findsNothing);
    expect(find.text('Spike Join'), findsNothing);
  });
}
