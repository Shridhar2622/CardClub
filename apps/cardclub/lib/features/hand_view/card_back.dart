import 'dart:ui' as ui;

import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:material_ui/material_ui.dart';

/// Metadata for a registered card-back design.
class CardBackDesign {
  /// Creates a card-back design entry.
  const CardBackDesign({
    required this.id,
    required this.index,
    required this.label,
  });

  /// Stable protocol identifier (e.g. `back_07`).
  final String id;

  /// Sprite-sheet slot index (`0..12`).
  final int index;

  /// Accessible display label.
  final String label;
}

/// A single local design for every face-down card, independent of identity.
class CardBackTheme extends InheritedWidget {
  const CardBackTheme({super.key, required this.design, required super.child});
  static const defaultDesign = 7;
  static const count = 13;

  /// Centralized registry of all supported card-back designs.
  static final List<CardBackDesign> designs = List<CardBackDesign>.unmodifiable(
    List<CardBackDesign>.generate(
      count,
      (i) => CardBackDesign(
        id: 'back_${i.toString().padLeft(2, '0')}',
        index: i,
        label: 'Card back ${i + 1}',
      ),
    ),
  );

  /// Resolves a protocol [id] to its sprite index, falling back to [defaultDesign].
  static int indexForId(String? id) {
    if (id == null) return defaultDesign;
    for (final d in designs) {
      if (d.id == id) return d.index;
    }
    return defaultDesign;
  }

  /// Returns the stable identifier for sprite [index].
  static String idForIndex(int index) {
    if (index < 0 || index >= designs.length) {
      return designs[defaultDesign].id;
    }
    return designs[index].id;
  }

  final int design;

  static int of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardBackTheme>()?.design ??
      defaultDesign;

  @override
  bool updateShouldNotify(CardBackTheme oldWidget) =>
      oldWidget.design != design;
}

class CardBack extends StatelessWidget {
  const CardBack({super.key, this.preview});
  final int? preview;

  @override
  Widget build(BuildContext context) {
    final index = preview ?? CardBackTheme.of(context);
    final ready = CardSpriteAtlas.instance.cachedBack;
    if (ready != null) {
      return CustomPaint(
        painter: _BackPainter(ready, index),
        size: Size.infinite,
      );
    }
    return FutureBuilder<ui.Image?>(
      future: CardSpriteAtlas.instance.loadBack(),
      builder: (_, snapshot) => CustomPaint(
        painter: _BackPainter(snapshot.data, index),
        size: Size.infinite,
      ),
    );
  }
}

class _BackPainter extends CustomPainter {
  const _BackPainter(this.sheet, this.index);
  final ui.Image? sheet;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    final atlas = sheet;
    if (atlas == null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
        Paint()..color = const Color(0xff104636),
      );
      return;
    }
    const pitch = 2140 / CardBackTheme.count;
    final src = Rect.fromLTWH(
      20 + index * pitch,
      10.0, // Original Y=218 shifted by -208 for pre-cropped 2172x304 sheet.
      pitch - 6,
      277,
    );
    final dst = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(dst, const Radius.circular(4)));
    canvas.drawImageRect(
      atlas,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.low,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BackPainter oldDelegate) =>
      oldDelegate.index != index || oldDelegate.sheet != sheet;
}
