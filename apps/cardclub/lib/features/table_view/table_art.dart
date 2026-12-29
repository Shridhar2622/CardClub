import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:material_ui/material_ui.dart';

const tableGold = Color(0xffffd37d);

/// Static felt, grain and rails are independent of turn animations.
class TableFelt extends CustomPainter {
  const TableFelt({required this.oval});
  final bool oval;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final fill = Paint()
      ..shader = const RadialGradient(
        center: Alignment(0, -.18),
        radius: .88,
        colors: [Color(0xff166849), Color(0xff073d30), Color(0xff03221d)],
      ).createShader(rect);
    canvas.drawRect(rect, fill);
    final random = math.Random(31);
    final grain = Paint()..color = const Color(0x12ddfff1);
    final lines = <Offset>[];
    for (var i = 0; i < math.min(9000, size.width * size.height / 32); i++) {
      final p = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      lines.add(p);
      lines.add(p + const Offset(1, .6));
    }
    canvas.drawPoints(ui.PointMode.lines, lines, grain);
    if (!oval) return;
    final rail = Paint()..style = PaintingStyle.stroke;
    for (final (inset, width, color) in [
      (7.0, 12.0, 0xff06261f),
      (12.0, 1.6, 0xffb99858),
      (20.0, 1.0, 0x66e5c47c),
    ]) {
      canvas.drawOval(
        rect.deflate(inset),
        rail
          ..strokeWidth = width
          ..color = Color(color),
      );
    }
  }

  @override
  bool shouldRepaint(TableFelt oldDelegate) => oldDelegate.oval != oval;
}

/// Stable placement by public play order, independent of card identity.
({Offset offset, double angle}) pilePose(int index) {
  if (index == 0) return (offset: Offset.zero, angle: 0.0);
  // Alternate the exposed edges and grow upward within the pile footprint.
  final side = index.isOdd ? 1.0 : -1.0;
  return (
    offset: Offset(
      side * (2.6 + 1.4 * math.sin(index * 2.14)),
      -math.min(index, 10) * .85 + .8 * math.cos(index * 1.7),
    ),
    angle: side * (.065 + .06 * math.sin(index * 1.92)),
  );
}

class TablePile extends StatelessWidget {
  const TablePile({super.key, required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const TableFan(count: 0, pile: true);
    // Bound overdraw on large multi-deck piles. Keep the bottom as a base.
    final layers = <int>[
      0,
      for (var j = math.max(1, count - 7); j < count; j++) j,
    ];
    return SizedBox(
      width: 76,
      height: 82,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          for (final i in layers)
            Transform.translate(
              key: ValueKey('pileLayer_$i'),
              offset: pilePose(i).offset,
              child: Transform.rotate(
                angle: pilePose(i).angle,
                child: (i == 0 || i >= count - 2)
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(5),
                          boxShadow: [
                            BoxShadow(
                              color: i == 0
                                  ? const Color(0x66000000)
                                  : const Color(0x44000000),
                              blurRadius: i == 0 ? 6 : 3.5,
                              offset: Offset(0, i == 0 ? 2.5 : 1.5),
                            ),
                          ],
                        ),
                        child: const TableFan(count: 1, pile: true),
                      )
                    : const TableFan(count: 1, pile: true),
              ),
            ),
        ],
      ),
    );
  }
}

/// An illustrative fan. It receives only a public quantity.
class TableFan extends StatelessWidget {
  static const pileCardSize = Size(49, 68.6);
  const TableFan({super.key, required this.count, this.pile = false});
  final int count;
  final bool pile;

  @override
  Widget build(BuildContext context) {
    final n = count.clamp(1, 5);
    final w = pile ? pileCardSize.width : 15.0;
    return SizedBox(
      width: pile ? 76 : 52,
      height: pile ? 82 : 28,
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = 0; i < n; i++)
            Transform.translate(
              offset: Offset(
                (i - (n - 1) / 2) * (pile ? 3 : 7),
                (i - (n - 1) / 2).abs() * 1.4,
              ),
              child: Transform.rotate(
                angle: (i - (n - 1) / 2) * (pile ? 0.07 : 0.16),
                child: Container(
                  width: w,
                  height: pile ? pileCardSize.height : w * 1.4,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(pile ? 5 : 2),
                    color: count == 0
                        ? const Color(0x18000000)
                        : const Color(0xff092b32),
                    border: Border.all(
                      color: count == 0
                          ? Colors.white24
                          : const Color(0xfffff9ea),
                      width: pile ? 2 : 1,
                    ),
                    boxShadow: count == 0
                        ? null
                        : const [
                            BoxShadow(
                              color: Colors.black38,
                              offset: Offset(1, 2),
                            ),
                          ],
                  ),
                  child: count == 0
                      ? const Icon(
                          Icons.crop_portrait_rounded,
                          color: Colors.white24,
                          size: 18,
                        )
                      : const SizedBox.expand(child: CardBack()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
