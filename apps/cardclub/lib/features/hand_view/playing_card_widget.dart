import 'dart:math' as math;

import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Green accent color used across the minimal Bluff UI.
const Color kCardClubGreen = Color(0xFF22C55E);

/// Traditional white/off-white playing card widget with 5:7 proportions.
class PlayingCardWidget extends StatelessWidget {
  /// Creates a playing card widget.
  const PlayingCardWidget({
    super.key,
    required this.card,
    this.isSelected = false,
    this.onTap,
    this.width = 74.0,
    this.compact = false,
  });

  /// Card identity to render.
  final PlayingCard card;

  /// Whether this card is currently selected.
  final bool isSelected;

  /// Optional tap callback.
  final VoidCallback? onTap;

  /// Card width; height is derived using a 5:7 playing-card ratio.
  final double width;

  /// Compact sizing for challenge-reveal strips.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final resolvedWidth = compact ? 54.0 : width;
    final resolvedHeight = resolvedWidth * 1.4; // 5:7 proportion
    final suitColor = isRedSuit(card.suit)
        ? const Color(0xFFDC2626)
        : const Color(0xFF111111);
    final borderColor = isSelected ? kCardClubGreen : const Color(0xFFD4D4D0);
    final rankText = rankShortLabel(card.rank);
    final glyph = suitGlyph(card.suit);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        transform: isSelected
            ? Matrix4.translationValues(0, -8, 0)
            : Matrix4.identity(),
        width: resolvedWidth,
        height: resolvedHeight,
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 4 : 6,
          vertical: compact ? 4 : 5,
        ),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF0FDF4) : const Color(0xFFF8F8F6),
          borderRadius: BorderRadius.circular(compact ? 8 : 10),
          border: Border.all(color: borderColor, width: isSelected ? 2.6 : 1.2),
          boxShadow: isSelected
              ? <BoxShadow>[
                  BoxShadow(
                    color: kCardClubGreen.withValues(alpha: 0.45),
                    blurRadius: 10,
                    spreadRadius: 1,
                  ),
                ]
              : <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        child: Stack(
          children: <Widget>[
            // Top-left corner index
            Positioned(
              top: 0,
              left: 0,
              child: _cornerIndex(
                rankText: rankText,
                glyph: glyph,
                color: suitColor,
                compact: compact,
              ),
            ),
            // Large center suit pip
            Center(
              child: Text(
                glyph,
                style: TextStyle(
                  color: suitColor,
                  fontSize: compact ? 20 : (resolvedWidth * 0.42),
                  height: 1.0,
                ),
              ),
            ),
            // Inverted bottom-right corner index
            Positioned(
              bottom: 0,
              right: 0,
              child: Transform.rotate(
                angle: math.pi,
                child: _cornerIndex(
                  rankText: rankText,
                  glyph: glyph,
                  color: suitColor,
                  compact: compact,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cornerIndex({
    required String rankText,
    required String glyph,
    required Color color,
    required bool compact,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          rankText,
          style: TextStyle(
            color: color,
            fontSize: compact ? 10 : 13,
            fontWeight: FontWeight.w800,
            height: 1.0,
          ),
        ),
        Text(
          glyph,
          style: TextStyle(
            color: color,
            fontSize: compact ? 9 : 11,
            height: 1.0,
          ),
        ),
      ],
    );
  }
}

/// Simple face-down card stack for the Master Table center pile.
class CardBackStackWidget extends StatelessWidget {
  /// Creates a face-down card stack.
  const CardBackStackWidget({super.key, required this.count});

  /// Number of cards in the pile.
  final int count;

  @override
  Widget build(BuildContext context) {
    final isEmpty = count == 0;
    return SizedBox(
      width: 68,
      height: 94,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (count > 2)
            Transform.translate(
              offset: const Offset(-4, -4),
              child: _cardBack(opacity: 0.5),
            ),
          if (count > 1)
            Transform.translate(
              offset: const Offset(4, 3),
              child: _cardBack(opacity: 0.75),
            ),
          _cardBack(
            opacity: isEmpty ? 0.25 : 1.0,
            child: isEmpty
                ? const Text(
                    'EMPTY',
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                      letterSpacing: 1,
                    ),
                  )
                : Icon(
                    Icons.style_outlined,
                    color: Colors.white.withValues(alpha: 0.45),
                    size: 24,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _cardBack({required double opacity, Widget? child}) {
    return Container(
      width: 58,
      height: 82,
      decoration: BoxDecoration(
        color: const Color(0xFF141414).withValues(alpha: opacity),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.28 * opacity),
        ),
      ),
      alignment: Alignment.center,
      child: child,
    );
  }
}
