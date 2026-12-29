import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Only a live challenge pile-to-hand transition starts a flight.
/// Ordinary N-pass discards, rebuilds, reconnections, and rematches must never
/// replay it.
String? collectionRecipient(BluffPublicView? before, BluffPublicView? after) {
  final result = after?.lastChallengeSummary;
  if (before == null ||
      after == null ||
      result == null ||
      after.isOpeningPlay ||
      before.pileCount == 0 ||
      after.pileCount != 0 ||
      before.pileCount != result.pileSizeCollected) {
    return null;
  }
  final beforeChallenges = before.stats.challenges[result.challengerId] ?? 0;
  final afterChallenges = after.stats.challenges[result.challengerId] ?? 0;
  if (afterChallenges <= beforeChallenges) {
    return null;
  }
  return result.wasBluff ? result.challengedPlayerId : result.challengerId;
}

/// One bounded clock per surface, shared by all cards in the batch.
class CollectionMotion extends AnimationController {
  CollectionMotion({required super.vsync});

  int _count = 0;
  static const revealMs = 1800;
  static const flightMs = _flight;
  static Duration totalTime(int count) => Duration(
    milliseconds: revealMs + math.min<int>(2500, _delay(count - 1)) + _flight,
  );
  static const _flight = 460;
  static int _delay(int i) => switch (i) {
    0 => 0,
    1 => 350,
    2 => 580,
    _ => 730 + (i - 3) * 80,
  };

  /// Launch timestamp in milliseconds for card [i] in a batch of [count] cards.
  static int launchTimeMs(int i, int count) {
    if (count <= 1 || i <= 0) return revealMs;
    final spacing = math.min(1.0, 2500 / math.max(1, _delay(count - 1)));
    return revealMs + (spacing * _delay(i)).round();
  }

  void start(int count) {
    _count = count;
    duration = totalTime(count);
    forward(from: 0);
  }

  /// Negative before launch, then zero to one during flight.
  double progress(int i) {
    final spacing = math.min(1.0, 2500 / math.max(1, _delay(_count - 1)));
    return (value * duration!.inMilliseconds - revealMs - spacing * _delay(i)) /
        _flight;
  }

  Iterable<int> get airborne sync* {
    if (!isAnimating) return;
    for (var i = 0; i < _count; i++) {
      final t = progress(i);
      if (t < 0) break;
      if (t < 1) yield i;
    }
  }

  static Offset point(Offset start, Offset end, double t) {
    final u = Curves.easeInOutCubic.transform(t);
    final bend = Offset((end.dx < start.dx ? -1 : 1) * 28, -14);
    return Offset.lerp(start, end, u)! + bend * (4 * u * (1 - u));
  }
}
