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

  /// Top and bottom Y bounds enclosing all 13 cards on the cropped sheets.
  static const double sheetTopY = 215.0 - cropTop;

  /// Bottom Y bound enclosing all 13 cards on the cropped sheets.
  static const double sheetBottomY = 506.0 - cropTop;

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

  // Keep native pixels and a gutter on both sides of the sampled rows.
  static const int cropTop = 208;
  static const int cropHeight = 304;
  static const _back = 'Sprite-Images/card_back.png';
  final _cache = <String, ui.Image>{};
  final _inFlight = <String, Future<ui.Image?>>{};
  int _generation = 0;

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

  /// Returns the exact pixel source [Rect] for [rank] on a cropped sheet.
  static ui.Rect sourceRectForRank(Rank rank) {
    final idx = rankIndex(rank);
    final left = idx == 0 ? _xBoundaries[0] : _xBoundaries[idx] + 1.5;
    final right = idx == 12 ? _xBoundaries[13] : _xBoundaries[idx + 1] - 1.5;
    return ui.Rect.fromLTRB(left, sheetTopY, right, sheetBottomY);
  }

  /// Returns the cached [ui.Image] for [suit], or `null` if not yet decoded.
  ui.Image? getCached(Suit suit) => _cache[assetPathForSuit(suit)];
  ui.Image? get cachedBack => _cache[_back];

  Future<ui.Image?> loadBack() => _load(_back, rootBundle);

  Future<ui.Image?> loadSheet(Suit suit, {AssetBundle? bundle}) =>
      _load(assetPathForSuit(suit), bundle ?? rootBundle);

  Future<ui.Image?> _load(String path, AssetBundle bundle) {
    final cached = _cache[path];
    if (cached != null) return Future.value(cached);
    return _inFlight.putIfAbsent(
      path,
      () => _decode(path, bundle, _generation),
    );
  }

  Future<void> preloadAll({AssetBundle? bundle}) async {
    // Limit transient memory to one full sheet during normal warmup.
    final generation = _generation;
    for (final path in [_back, ...Suit.values.map(assetPathForSuit)]) {
      if (generation != _generation) return;
      await _load(path, bundle ?? rootBundle);
    }
  }

  void clearCache() {
    _generation++;
    for (final image in _cache.values) {
      image.dispose();
    }
    _cache.clear();
    _inFlight.clear();
  }

  Future<ui.Image?> _decode(
    String path,
    AssetBundle bundle,
    int generation,
  ) async {
    try {
      final bytes = await Future.sync(() => bundle.load(path));
      if (generation != _generation) return null;
      final codec = await ui.instantiateImageCodec(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
      final ui.Image full;
      try {
        full = (await codec.getNextFrame()).image;
      } finally {
        codec.dispose();
      }
      try {
        if (generation != _generation) return null;
        final recorder = ui.PictureRecorder();
        ui.Canvas(recorder).drawImage(
          full,
          ui.Offset(0, -cropTop.toDouble()),
          ui.Paint()..filterQuality = ui.FilterQuality.none,
        );
        final picture = recorder.endRecording();
        try {
          final image = await picture.toImage(full.width, cropHeight);
          if (generation != _generation) {
            image.dispose();
            return null;
          }
          return _cache[path] = image;
        } finally {
          picture.dispose();
        }
      } finally {
        full.dispose();
      }
    } on Object {
      return null;
    } finally {
      if (generation == _generation) _inFlight.remove(path);
    }
  }
}
