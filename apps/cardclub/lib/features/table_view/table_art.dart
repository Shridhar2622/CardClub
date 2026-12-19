import 'dart:math' as math;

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
    for (var i = 0; i < math.min(9000, size.width * size.height / 32); i++) {
      final p = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      canvas.drawLine(p, p + const Offset(1, .6), grain);
    }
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

/// An illustrative fan. It receives only a public quantity.
class TableFan extends StatelessWidget {
  const TableFan({super.key, required this.count, this.pile = false});
  final int count;
  final bool pile;

  @override
  Widget build(BuildContext context) {
    final n = count.clamp(1, 5);
    final w = pile ? 49.0 : 15.0;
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
                  height: w * 1.4,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(pile ? 5 : 2),
                    color: count == 0
                        ? const Color(0x18000000)
                        : const Color(0xff092b32),
                    border: Border.all(
                      color: count == 0
                          ? Colors.white30
                          : const Color(0xffede0bd),
                      width: pile ? 2 : 1,
                    ),
                    boxShadow: count == 0
                        ? null
                        : const [
                            BoxShadow(
                              color: Colors.black38,
                              blurRadius: 3,
                              offset: Offset(1, 2),
                            ),
                          ],
                  ),
                  child: Container(
                    margin: EdgeInsets.all(pile ? 3 : 1),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: count == 0
                            ? Colors.white12
                            : const Color(0xffb99656),
                        width: .7,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      Icons.diamond_outlined,
                      size: pile ? 21 : 7,
                      color: count == 0 ? Colors.white24 : tableGold,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
