import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Green accent color used across the minimal Bluff UI.
const Color kCardClubGreen = Color(0xFF22C55E);

/// Clean, functional playing card widget (themes are parked for Phase 4).
class PlayingCardWidget extends StatelessWidget {
  /// Creates a playing card widget.
  const PlayingCardWidget({
    super.key,
    required this.card,
    this.isSelected = false,
    this.onTap,
    this.compact = false,
  });

  /// Card identity to render.
  final PlayingCard card;

  /// Whether this card is currently selected.
  final bool isSelected;

  /// Optional tap callback.
  final VoidCallback? onTap;

  /// Compact sizing for challenge-reveal strips or small screens.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final width = compact ? 52.0 : 66.0;
    final height = compact ? 76.0 : 96.0;
    final suitColor = isRedSuit(card.suit)
        ? const Color(0xFFEF4444)
        : Colors.white;
    final borderColor = isSelected ? kCardClubGreen : const Color(0xFF333333);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        transform: isSelected
            ? Matrix4.translationValues(0, -6, 0)
            : Matrix4.identity(),
        width: width,
        height: height,
        padding: EdgeInsets.all(compact ? 5 : 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF0A2414) : const Color(0xFF121212),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: isSelected ? 2.0 : 1.2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Text(
              rankShortLabel(card.rank),
              style: TextStyle(
                color: isSelected ? kCardClubGreen : Colors.white,
                fontSize: compact ? 13 : 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            Expanded(
              child: Center(
                child: Text(
                  suitGlyph(card.suit),
                  style: TextStyle(
                    color: suitColor,
                    fontSize: compact ? 18 : 26,
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.bottomRight,
              child: Text(
                rankShortLabel(card.rank),
                style: TextStyle(
                  color: isSelected
                      ? kCardClubGreen
                      : Colors.white.withValues(alpha: 0.7),
                  fontSize: compact ? 10 : 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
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
      height: 92,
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
      width: 56,
      height: 80,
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
