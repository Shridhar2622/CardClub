import 'package:cardclub/features/table_view/table_art.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Finder pileLayers() => find.byWidgetPredicate(
    (w) =>
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('pileLayer_'),
  );

  testWidgets(
    'TablePile bounds layers to 8 on large piles and uses deterministic poses',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: TablePile(count: 0))),
        ),
      );
      expect(pileLayers(), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: TablePile(count: 4))),
        ),
      );
      expect(pileLayers(), findsNWidgets(4));
      expect(pilePose(0).offset, Offset.zero);
      expect(pilePose(1).offset, isNot(pilePose(2).offset));
      expect(pilePose(1).angle, isNot(pilePose(2).angle));

      // Large 64-card pile caps rendered layers at 8 (base 0 + top 7).
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: Center(child: TablePile(count: 64))),
        ),
      );
      expect(pileLayers(), findsNWidgets(8));
      expect(find.byKey(const ValueKey('pileLayer_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('pileLayer_63')), findsOneWidget);
      expect(find.byKey(const ValueKey('pileLayer_1')), findsNothing);
    },
  );
}
