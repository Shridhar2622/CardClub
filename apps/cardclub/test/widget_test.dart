import 'package:cardclub/main.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('CardClub home screen renders Play Bluff button', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: CardClubApp()));

    expect(find.text('CardClub'), findsOneWidget);
    expect(find.text('Play Bluff'), findsOneWidget);
  });
}
