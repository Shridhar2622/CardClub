import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A single local design for every face-down card, independent of identity.
class CardBackTheme extends InheritedWidget {
  const CardBackTheme({super.key, required this.design, required super.child});
  static const defaultDesign = 7;
  static const count = 13;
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
    final ready = _decoded;
    if (ready != null) {
      return CustomPaint(
        painter: _BackPainter(ready, index),
        size: Size.infinite,
      );
    }
    return FutureBuilder<ui.Image>(
      future: _atlas,
      builder: (_, snapshot) => CustomPaint(
        painter: _BackPainter(snapshot.data, index),
        size: Size.infinite,
      ),
    );
  }

  // One small, shared texture for the lifetime of the game. New flight
  // widgets can paint synchronously even when they only live for one frame.
  static ui.Image? _decoded;
  static final Future<ui.Image> _atlas = _load();
  static Future<ui.Image> _load() async {
    final bytes = await rootBundle.load('Sprite-Images/card_back.png');
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    try {
      return _decoded = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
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
    final src = Rect.fromLTWH(20 + index * pitch, 218, pitch - 6, 277);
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
