import 'dart:async';
import 'dart:ui' as ui;

import 'package:cardclub/features/bluff/card_formatters.dart';
import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Green accent color used across the minimal Bluff UI.
const Color kCardClubGreen = Color(0xFF22C55E);

/// Paints a single cropped playing card from a decoded sprite sheet using
/// [Canvas.drawImageRect], preserving the sprite's exact aspect ratio.
class CardSpritePainter extends CustomPainter {
  /// Creates a sprite painter.
  const CardSpritePainter({required this.sheet, required this.srcRect});

  /// Decoded sprite sheet image.
  final ui.Image sheet;

  /// Exact pixel bounds of the card inside [sheet].
  final ui.Rect srcRect;

  @override
  void paint(Canvas canvas, Size size) {
    final fitted = applyBoxFit(BoxFit.contain, srcRect.size, size);
    final dstRect = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.medium;
    canvas.drawImageRect(sheet, srcRect, dstRect, paint);
  }

  @override
  bool shouldRepaint(covariant CardSpritePainter oldDelegate) {
    return !identical(oldDelegate.sheet, sheet) ||
        oldDelegate.srcRect != srcRect;
  }
}

/// Sprite-backed playing card widget preserving the original ~1:1.80 aspect
/// ratio, transparent card corners, and a green selection overlay.
class PlayingCardWidget extends StatefulWidget {
  /// Creates a playing card widget.
  const PlayingCardWidget({
    super.key,
    required this.card,
    this.isSelected = false,
    this.onTap,
    this.onLongPress,
    this.width = 70.0,
    this.compact = false,
    this.liftOnSelect = true,
    this.minimalHighlight = false,
  });

  /// Card identity to render.
  final PlayingCard card;

  /// Whether this card is currently selected.
  final bool isSelected;

  /// Optional tap callback.
  final VoidCallback? onTap;

  /// Optional shortcut for selecting a whole rank.
  final VoidCallback? onLongPress;

  /// Card width; height is computed from [CardSpriteAtlas.cardAspectRatio].
  final double width;

  /// Compact sizing for challenge-reveal strips.
  final bool compact;

  /// Whether selecting the card applies an internal `-8px` Y offset.
  final bool liftOnSelect;

  /// Uses a thin green border without glow when `true`.
  final bool minimalHighlight;

  @override
  State<PlayingCardWidget> createState() => _PlayingCardWidgetState();
}

class _PlayingCardWidgetState extends State<PlayingCardWidget> {
  ui.Image? _sheet;
  bool _loadFailed = false;
  Widget? _artwork;

  @override
  void initState() {
    super.initState();
    _resolveSheet();
  }

  @override
  void didUpdateWidget(covariant PlayingCardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep callbacks current while reusing the visual subtree during motion.
    if (oldWidget.card.rank != widget.card.rank ||
        oldWidget.card.suit != widget.card.suit ||
        oldWidget.width != widget.width ||
        oldWidget.compact != widget.compact ||
        oldWidget.isSelected != widget.isSelected ||
        oldWidget.liftOnSelect != widget.liftOnSelect ||
        oldWidget.minimalHighlight != widget.minimalHighlight) {
      _artwork = null;
    }
    if (oldWidget.card.suit != widget.card.suit) {
      _loadFailed = false;
      _resolveSheet();
    }
  }

  void _resolveSheet() {
    final cached = CardSpriteAtlas.instance.getCached(widget.card.suit);
    if (cached != null) {
      _sheet = cached;
      return;
    }
    final suit = widget.card.suit;
    _sheet = null;
    unawaited(
      CardSpriteAtlas.instance.loadSheet(suit).then((img) {
        if (!mounted || widget.card.suit != suit) return;
        setState(() {
          _artwork = null;
          _sheet = img;
          _loadFailed = img == null;
        });
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: _artwork ??= _buildArtwork(),
    );
  }

  Widget _buildArtwork() {
    final resolvedWidth = widget.compact ? 48.0 : widget.width;
    final resolvedHeight = resolvedWidth / CardSpriteAtlas.cardAspectRatio;
    final srcRect = CardSpriteAtlas.sourceRectForRank(widget.card.rank);
    final radius = BorderRadius.circular(widget.compact ? 7 : 9);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      transform: (widget.isSelected && widget.liftOnSelect)
          ? Matrix4.translationValues(0, -8, 0)
          : Matrix4.identity(),
      width: resolvedWidth,
      height: resolvedHeight,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: (widget.isSelected && !widget.minimalHighlight)
            ? <BoxShadow>[
                BoxShadow(
                  color: kCardClubGreen.withValues(alpha: 0.5),
                  blurRadius: 10,
                  spreadRadius: 1,
                ),
              ]
            : <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  offset: const Offset(0, 2),
                ),
              ],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (_sheet != null)
            RepaintBoundary(
              child: CustomPaint(
                painter: CardSpritePainter(sheet: _sheet!, srcRect: srcRect),
              ),
            )
          else
            _buildFallbackCard(radius),
          if (widget.isSelected)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: kCardClubGreen.withValues(
                    alpha: widget.minimalHighlight ? 0.08 : 0.14,
                  ),
                  border: Border.all(
                    color: kCardClubGreen,
                    width: widget.minimalHighlight ? 1.8 : 2.6,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFallbackCard(BorderRadius radius) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8F8F6),
        borderRadius: radius,
        border: Border.all(color: const Color(0xFFD4D4D0)),
      ),
      alignment: Alignment.center,
      child: _loadFailed
          ? Text(
              '${rankShortLabel(widget.card.rank)}\n${widget.card.suit.name[0].toUpperCase()}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFF111111),
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            )
          : Text(
              rankShortLabel(widget.card.rank),
              style: const TextStyle(
                color: Color(0xFF999995),
                fontWeight: FontWeight.w700,
                fontSize: 12,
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
                : null,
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
      child:
          child ??
          Opacity(
            opacity: opacity,
            child: const SizedBox.expand(child: CardBack()),
          ),
    );
  }
}
