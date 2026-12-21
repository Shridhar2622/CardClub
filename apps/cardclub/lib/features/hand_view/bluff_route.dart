import 'dart:async';

import 'package:cardclub/features/hand_view/card_sprite_atlas.dart';
import 'package:material_ui/material_ui.dart';

/// Retain shared artwork through overlapping transitions and rematches.
class BluffRoute extends MaterialPageRoute<void> {
  BluffRoute({required super.builder});

  static int _active = 0;

  @override
  void install() {
    super.install();
    if (_active++ == 0) {
      unawaited(CardSpriteAtlas.instance.preloadAll());
    }
  }

  @override
  void dispose() {
    super.dispose();
    if (--_active == 0) CardSpriteAtlas.instance.clearCache();
  }
}
