import 'dart:ui' as ui;

import 'package:cardclub/features/hand_view/bluff_route.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';

Future<Uint8List> render(
  ui.Image sheet,
  bool back,
  int width,
  int offset,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final paint = Paint()
    ..filterQuality = back ? FilterQuality.low : FilterQuality.medium;
  for (var i = 0; i < 13; i++) {
    const pitch = 2140 / 13;
    final src = back
        ? Rect.fromLTWH(20 + i * pitch, 218.0 - offset, pitch - 6, 277)
        : CardSpriteAtlas.sourceRectForRank(Rank.values[i])
              .shift(Offset(0, CardSpriteAtlas.cropTop - offset.toDouble()));
    canvas.drawImageRect(
      sheet,
      src,
      Rect.fromLTWH((i * width).toDouble(), 0, width.toDouble(), width * 1.8),
      paint,
    );
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width * 13, (width * 1.8).ceil());
  picture.dispose();
  final bytes = await image.toByteData();
  image.dispose();
  return Uint8List.sublistView(bytes!);
}

void main() {
  final atlas = CardSpriteAtlas.instance;
  tearDown(atlas.clearCache);

  testWidgets(
    'all faces and backs match original pixels at table and hand sizes',
    (tester) async {
      await tester.runAsync(() async {
        await atlas.preloadAll();
        for (final suit in <Suit?>[...Suit.values, null]) {
          final path = suit == null
              ? 'Sprite-Images/card_back.png'
              : CardSpriteAtlas.assetPathForSuit(suit);
          final sheet = suit == null
              ? atlas.cachedBack!
              : atlas.getCached(suit)!;
          final codec = await ui.instantiateImageCodec(
            Uint8List.sublistView(await rootBundle.load(path)),
          );
          final original = (await codec.getNextFrame()).image;
          codec.dispose();
          final raw = Uint8List.sublistView((await original.toByteData())!);
          final cropped = Uint8List.sublistView((await sheet.toByteData())!);
          final start = 208 * original.width * 4;
          expect(
            listEquals(
              cropped,
              Uint8List.sublistView(raw, start, start + cropped.length),
            ),
            isTrue,
            reason: path,
          );
          for (final width in [42, 120]) {
            final before = await render(original, suit == null, width, 0);
            final after = await render(
              sheet,
              suit == null,
              width,
              CardSpriteAtlas.cropTop,
            );
            // A different texture origin can round a filtered channel by one.
            var maximum = 0;
            for (var j = 0; j < before.length; j++) {
              final delta = (before[j] - after[j]).abs();
              if (delta > maximum) maximum = delta;
            }
            expect(maximum, lessThanOrEqualTo(1), reason: '$path at $width');
          }
          original.dispose();
        }
      });
    },
  );

  testWidgets('leaving during decode cannot replace a new session cache', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final stale = atlas.loadBack();
      atlas.clearCache();
      final fresh = atlas.loadBack();
      expect(identical(fresh, atlas.loadBack()), isTrue);
      expect(await stale, isNull);
      expect(await fresh, isNotNull);
      expect(atlas.cachedBack, same(await fresh));
    });
  });

  testWidgets('home is cold, replacements retain sheets, exit releases them', (
    tester,
  ) async {
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: key, home: const SizedBox()),
    );
    expect(atlas.cachedBack, isNull);
    BluffRoute route() => BluffRoute(builder: (_) => const SizedBox());
    await tester.runAsync(() async {
      key.currentState!.push(route()).ignore();
      await atlas.preloadAll();
    });
    await tester.pumpAndSettle();
    final first = atlas.getCached(Suit.clubs);
    expect(first, isNotNull);
    key.currentState!.pushReplacement(route()).ignore();
    await tester.pumpAndSettle();
    expect(atlas.getCached(Suit.clubs), same(first));
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(atlas.getCached(Suit.clubs), isNull);
    expect(atlas.cachedBack, isNull);
  });
}
