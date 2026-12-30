import 'dart:async';
import 'dart:ui' as ui;

import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Compact, static three-card fan for the CardClub homepage.
///
/// Crops only the three displayed cards from the existing sprite sheets and
/// disposes the full sheets immediately so homepage rendering does not retain
/// full-sheet memory or interfere with [CardSpriteAtlas.clearCache].
class HomeCardFan extends StatefulWidget {
  /// Creates a compact card fan.
  const HomeCardFan({
    super.key,
    this.cardWidth = 62,
    this.cards = defaultCards,
    this.cascade = false,
  });

  /// Default homepage trio (`Q♥`, `A♠`, `K♦`).
  static const List<PlayingCard> defaultCards = <PlayingCard>[
    PlayingCard(suit: Suit.hearts, rank: Rank.queen, cardId: 'home_qh'),
    PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'home_as'),
    PlayingCard(suit: Suit.diamonds, rank: Rank.king, cardId: 'home_kd'),
  ];

  /// Distinct asymmetric trio for Bluff (`7♥`, `A♠`, `K♣`).
  static const List<PlayingCard> bluffCards = <PlayingCard>[
    PlayingCard(suit: Suit.hearts, rank: Rank.seven, cardId: 'lib_7h'),
    PlayingCard(suit: Suit.spades, rank: Rank.ace, cardId: 'lib_as'),
    PlayingCard(suit: Suit.clubs, rank: Rank.king, cardId: 'lib_kc'),
  ];

  static final Map<String, ui.Image> _thumbCache = <String, ui.Image>{};
  static final Map<String, Future<ui.Image?>> _inFlight =
      <String, Future<ui.Image?>>{};

  static String _keyFor(PlayingCard card) =>
      '${card.suit.name}_${card.rank.name}';

  /// Asynchronously prewarms lightweight cropped decorative thumbnails without
  /// retaining full-resolution sprite sheets.
  static Future<void> prewarm(List<PlayingCard> cards) async {
    await Future.wait(cards.map(_loadOrCrop));
  }

  /// Number of currently cached decorative card thumbnails.
  static int get cachedCount => _thumbCache.length;

  /// Clears cached decorative thumbnails (primarily for tests).
  static void clearCache() {
    for (final image in _thumbCache.values) {
      image.dispose();
    }
    _thumbCache.clear();
    _inFlight.clear();
  }

  static Future<ui.Image?> _loadOrCrop(PlayingCard card) {
    final key = _keyFor(card);
    final cached = _thumbCache[key];
    if (cached != null) return Future<ui.Image?>.value(cached);
    return _inFlight.putIfAbsent(key, () async {
      final img = await _cropSingleCard(card);
      if (img != null) {
        _thumbCache[key] = img;
      }
      _inFlight.remove(key);
      return img;
    });
  }

  static Future<ui.Image?> _cropSingleCard(PlayingCard card) async {
    try {
      final bytes = await rootBundle.load(
        CardSpriteAtlas.assetPathForSuit(card.suit),
      );
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      final ui.Image sheet;
      try {
        sheet = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      try {
        final src = CardSpriteAtlas.sourceRectForRank(card.rank);
        final w = src.width.round();
        final h = src.height.round();
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        canvas.drawImageRect(
          sheet,
          src,
          ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          ui.Paint()
            ..isAntiAlias = true
            ..filterQuality = ui.FilterQuality.medium,
        );
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(w, h);
        } finally {
          picture.dispose();
        }
      } finally {
        sheet.dispose();
      }
    } on Object {
      return null;
    }
  }

  /// Width of each card in logical pixels.
  final double cardWidth;

  /// Cards to display (expected length: 3).
  final List<PlayingCard> cards;

  /// Uses an asymmetric diagonal cascade instead of a centered fan.
  final bool cascade;

  @override
  State<HomeCardFan> createState() => _HomeCardFanState();
}

class _HomeCardFanState extends State<HomeCardFan> {
  final List<ui.Image?> _cropped = List<ui.Image?>.filled(3, null);
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < widget.cards.length && i < 3; i++) {
      _cropped[i] =
          HomeCardFan._thumbCache[HomeCardFan._keyFor(widget.cards[i])];
    }
    if (_cropped.any((img) => img == null)) {
      unawaited(_loadThumbnails());
    }
    if (identical(widget.cards, HomeCardFan.defaultCards)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(HomeCardFan.prewarm(HomeCardFan.bluffCards));
      });
    }
  }

  Future<void> _loadThumbnails() async {
    final results = await Future.wait([
      for (var i = 0; i < widget.cards.length && i < 3; i++)
        HomeCardFan._loadOrCrop(widget.cards[i]),
    ]);
    if (_disposed || !mounted) return;
    setState(() {
      for (var i = 0; i < results.length; i++) {
        _cropped[i] = results[i];
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    // Shared thumbnails live in HomeCardFan._thumbCache across route hops.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cardWidth = widget.cardWidth;
    final cardHeight = cardWidth / CardSpriteAtlas.cardAspectRatio;
    final fanWidth = cardWidth * 2.35;
    final fanHeight = cardHeight + 18;

    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          width: fanWidth,
          height: fanHeight,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              // Subtle emerald ambient glow behind the card fan.
              Container(
                width: fanWidth * 0.95,
                height: fanHeight * 0.95,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      kCardClubGreen.withValues(alpha: 0.16),
                      kCardClubGreen.withValues(alpha: 0.04),
                      Colors.transparent,
                    ],
                    stops: const <double>[0.0, 0.55, 1.0],
                  ),
                ),
              ),
              _buildFanCard(
                index: 0,
                offset: widget.cascade
                    ? Offset(-cardWidth * 0.62, -4)
                    : Offset(-cardWidth * 0.52, 8),
                angle: widget.cascade ? -0.14 : -0.22,
                width: cardWidth,
                height: cardHeight,
              ),
              _buildFanCard(
                index: 2,
                offset: widget.cascade
                    ? Offset(cardWidth * 0.56, 10)
                    : Offset(cardWidth * 0.52, 8),
                angle: widget.cascade ? 0.28 : 0.22,
                width: cardWidth,
                height: cardHeight,
              ),
              _buildFanCard(
                index: 1,
                offset: widget.cascade
                    ? Offset(-cardWidth * 0.04, 3)
                    : const Offset(0, -2),
                angle: widget.cascade ? 0.07 : 0.0,
                width: cardWidth,
                height: cardHeight,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFanCard({
    required int index,
    required Offset offset,
    required double angle,
    required double width,
    required double height,
  }) {
    final card = widget.cards[index];
    final image = _cropped[index];
    final Widget face = image != null
        ? CustomPaint(
            size: Size(width, height),
            painter: CardSpritePainter(
              sheet: image,
              srcRect: ui.Rect.fromLTWH(
                0,
                0,
                image.width.toDouble(),
                image.height.toDouble(),
              ),
            ),
          )
        : Container(
            width: width,
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xFF141414),
              borderRadius: BorderRadius.circular(width * 0.10),
              border: Border.all(color: const Color(0xFF2D2D2D)),
            ),
            child: Center(
              child: Text(
                _shortRank(card.rank),
                style: TextStyle(
                  color: card.suit == Suit.hearts || card.suit == Suit.diamonds
                      ? const Color(0xFFEF4444)
                      : Colors.white70,
                  fontSize: width * 0.30,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          );

    return Transform.translate(
      offset: offset,
      child: Transform.rotate(
        angle: angle,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(width * 0.10),
            boxShadow: const <BoxShadow>[
              BoxShadow(
                color: Color(0x88000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: face,
        ),
      ),
    );
  }

  static String _shortRank(Rank rank) {
    return switch (rank) {
      Rank.ace => 'A',
      Rank.queen => 'Q',
      Rank.king => 'K',
      _ => rank.name,
    };
  }
}
