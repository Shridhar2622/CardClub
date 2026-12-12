import 'package:cardclub/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
