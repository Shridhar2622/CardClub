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
    // The 2172 x 724 sheet has a single row. Inset the shared seams.
    const pitch = 2140 / CardBackTheme.count;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: ColoredBox(
        color: const Color(0xff104636),
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: pitch - 6,
            height: 277,
            child: Stack(
              children: [
                Positioned(
                  left: -20 - index * pitch,
                  top: -218,
                  width: 2172,
                  height: 724,
                  child: Image.asset(
                    'Sprite-Images/card_back.png',
                    excludeFromSemantics: true,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
