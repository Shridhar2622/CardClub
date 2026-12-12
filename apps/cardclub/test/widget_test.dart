import 'package:cardclub/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Phase 1 spike home screen renders role buttons', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const CardClubApp());

    expect(find.text('Host (Run Authority + Show QR)'), findsOneWidget);
    expect(find.text('Join (Scan QR / Manual IP)'), findsOneWidget);
  });
}
