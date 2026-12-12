import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:shared_models/shared_models.dart';

/// Cached sprite-sheet loader and exact coordinate mapper for all 52 cards.
class CardSpriteAtlas {
  CardSpriteAtlas._();

  /// Singleton atlas cache shared across the app.
  static final CardSpriteAtlas instance = CardSpriteAtlas._();

  /// Expected natural aspect ratio of a cropped card sprite (`width / height`).
  /// Measured from ~161 x 291 px sprites (`~1 : 1.80`).
  static const double cardAspectRatio = 161.0 / 291.0;

  /// Top and bottom Y bounds enclosing all 13 cards on the 2172x724 sheets.
  static const double sheetTopY = 215.0;

  /// Bottom Y bound enclosing all 13 cards on the 2172x724 sheets.
  static const double sheetBottomY = 506.0;

  /// Verified outer edges and 12 inter-card gap centers across all 4 sheets.
  static const List<double> _xBoundaries = <double>[
    23.5,
    189.0,
    353.0,
    517.0,
    681.0,
    842.0,
    1004.0,
    1167.0,
    1329.0,
    1492.0,
    1655.0,
    1820.0,
    1984.0,
    2151.5,
  ];

  final Map<Suit, ui.Image> _cache = <Suit, ui.Image>{};
  final Map<Suit, Future<ui.Image?>> _inFlight = <Suit, Future<ui.Image?>>{};

  /// Returns the asset path for [suit].
  static String assetPathForSuit(Suit suit) {
    return switch (suit) {
      Suit.hearts => 'assets/cards/heart.png',
      Suit.diamonds => 'assets/cards/diamond.png',
      Suit.clubs => 'assets/cards/club.png',
      Suit.spades => 'assets/cards/spade.png',
    };
  }

  /// Returns the 0-based horizontal slot index (`0..12`) for [rank].
  static int rankIndex(Rank rank) => Rank.values.indexOf(rank);

  /// Returns the exact pixel source [Rect] for [rank] on a 2172x724 sheet.
  static ui.Rect sourceRectForRank(Rank rank) {
    final idx = rankIndex(rank);
    final left = idx == 0 ? _xBoundaries[0] : _xBoundaries[idx] + 1.5;
    final right = idx == 12 ? _xBoundaries[13] : _xBoundaries[idx + 1] - 1.5;
    return ui.Rect.fromLTRB(left, sheetTopY, right, sheetBottomY);
  }

  /// Returns the cached [ui.Image] for [suit], or `null` if not yet decoded.
  ui.Image? getCached(Suit suit) => _cache[suit];

  /// Loads and caches the sprite sheet for [suit], deduplicating concurrent calls.
  ///
  /// Returns `null` if the asset fails to load or decode.
  Future<ui.Image?> loadSheet(Suit suit, {AssetBundle? bundle}) {
    final cached = _cache[suit];
    if (cached != null) return Future<ui.Image?>.value(cached);

    final pending = _inFlight[suit];
    if (pending != null) return pending;

    final future = _decodeSheet(suit, bundle: bundle ?? rootBundle);
    _inFlight[suit] = future;
    return future;
  }

  /// Preloads all 4 suit sprite sheets into cache.
  Future<void> preloadAll({AssetBundle? bundle}) async {
    await Future.wait(
      Suit.values.map((suit) => loadSheet(suit, bundle: bundle)),
    );
  }

  /// Clears cached images (primarily for tests).
  void clearCache() {
    for (final image in _cache.values) {
      image.dispose();
    }
    _cache.clear();
    _inFlight.clear();
  }

  Future<ui.Image?> _decodeSheet(
    Suit suit, {
    required AssetBundle bundle,
  }) async {
    try {
      final data = await bundle.load(assetPathForSuit(suit));
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final frame = await codec.getNextFrame();
      codec.dispose();
      _cache[suit] = frame.image;
      return frame.image;
    } on Object {
      return null;
    } finally {
      _inFlight.remove(suit);
    }
  }
}
