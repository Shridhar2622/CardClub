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
  double _speedMultiplier = 1.0;
  static const int maxVisibleFlights = 10;
  static const revealMs = 1800;
  static const flightMs = _flight;
  static const _flight = 460;

  static int scaledFlightMs([double speedMultiplier = 1.0]) =>
      (_flight * speedMultiplier.clamp(0.5, 2.0)).round();

  static int _scaledMaxSpan([double speedMultiplier = 1.0]) =>
      (2500 * speedMultiplier.clamp(0.5, 2.0)).round();

  static Duration totalTime(int count, {double speedMultiplier = 1.0}) {
    final c = math.max(1, count);
    final mult = speedMultiplier.clamp(0.5, 2.0);
    final maxSpan = _scaledMaxSpan(mult);
    final rawSpan = (_delay(c - 1) * mult).round();
    return Duration(
      milliseconds:
          revealMs + math.min<int>(maxSpan, rawSpan) + scaledFlightMs(mult),
    );
  }

  static int _delay(int i) => switch (i) {
    0 => 0,
    1 => 350,
    2 => 580,
    _ => 730 + (i - 3) * 80,
  };

  /// Launch timestamp in milliseconds for card [i] in a batch of [count] cards.
  static int launchTimeMs(int i, int count, {double speedMultiplier = 1.0}) {
    if (count <= 1 || i <= 0) return revealMs;
    final mult = speedMultiplier.clamp(0.5, 2.0);
    final maxSpan = _scaledMaxSpan(mult);
    final full = math.max(1, _delay(count - 1));
    final scaledFull = full * mult;
    final spacing = math.min(mult, maxSpan / full);
    final effective = scaledFull <= maxSpan ? mult : spacing;
    return revealMs + (effective * _delay(i)).round();
  }

  /// Selects at most [maxVisibleFlights] representative indices for large piles,
  /// always preserving the first and last card.
  static List<int> representativeIndices(int count) {
    if (count <= 0) return const <int>[];
    if (count <= maxVisibleFlights) {
      return List<int>.generate(count, (i) => i, growable: false);
    }
    return List<int>.generate(
      maxVisibleFlights,
      (k) => ((k * (count - 1)) / (maxVisibleFlights - 1)).round(),
      growable: false,
    );
  }

  void start(int count, {double speedMultiplier = 1.0}) {
    _count = math.max(0, count);
    _speedMultiplier = speedMultiplier.clamp(0.5, 2.0);
    duration = totalTime(_count, speedMultiplier: _speedMultiplier);
    forward(from: 0);
  }

  /// Current elapsed milliseconds in the collection timeline.
  double get elapsedMs => value * (duration?.inMilliseconds ?? 0);

  /// Negative before launch, then zero to one during flight.
  double progress(int i) {
    if (_count <= 0 || duration == null) return 1.0;
    final launch = launchTimeMs(i, _count, speedMultiplier: _speedMultiplier);
    final flight = scaledFlightMs(_speedMultiplier);
    return (elapsedMs - launch) / flight;
  }

  Iterable<int> get airborne sync* {
    if (!isAnimating) return;
    final reps = representativeIndices(_count);
    for (final i in reps) {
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

  /// Spatial curved trajectory using an already-eased parameter [u] without
  /// applying a second temporal easing curve.
  static Offset pointWithCurvature(
    Offset start,
    Offset end,
    double u, {
    double curvature = 0.4,
  }) {
    final scale = (curvature / 0.4).clamp(0.0, 2.5);
    final bend = Offset((end.dx < start.dx ? -1 : 1) * 28 * scale, -14 * scale);
    return Offset.lerp(start, end, u)! + bend * (4 * u * (1 - u));
  }
}
