import 'dart:math' as math;

import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/feedback/animation_lab.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Shared placement timeline for both the screen overlay and MasterTableView.
abstract final class PlacementTiming {
  static const int maxCards = AnimationLabConfig.maxCards;
  static const AnimationLabConfig defaults = AnimationLabConfig();

  static int durationMs(int count, [AnimationLabConfig config = defaults]) =>
      config.totalDurationMs(count);

  static double progress(
    double elapsedMs,
    int i,
    int count, [
    AnimationLabConfig config = defaults,
  ]) => config.progressFor(elapsedMs, i, count);
}

/// Captured screen-space origin of an accepted local card play.
class LocalPlayCardOrigin {
  const LocalPlayCardOrigin({
    required this.card,
    required this.globalRect,
    required this.angle,
  });

  final PlayingCard card;
  final Rect globalRect;
  final double angle;
}

class _ActivePlayFlight {
  const _ActivePlayFlight({
    required this.card,
    required this.fromRect,
    required this.gatherCenter,
    required this.toCenter,
    required this.toSize,
    required this.fromAngle,
    required this.gatherAngle,
    required this.toAngle,
  });

  final PlayingCard card;
  final Rect fromRect;
  final Offset gatherCenter;
  final Offset toCenter;
  final Size toSize;
  final double fromAngle;
  final double gatherAngle;
  final double toAngle;
}

/// Captured screen-space destination of a collected card in the local hand.
class LocalCollectionTarget {
  const LocalCollectionTarget({
    required this.globalCenter,
    required this.size,
    required this.angle,
    this.isOffscreen = false,
  });

  final Offset globalCenter;
  final Size size;
  final double angle;
  final bool isOffscreen;
}

class _ActiveCollectionFlight {
  const _ActiveCollectionFlight({
    required this.batchIndex,
    required this.card,
    required this.fromCenter,
    required this.fromSize,
    required this.toCenter,
    required this.toSize,
    required this.fromAngle,
    required this.toAngle,
    required this.isOffscreen,
  });

  final int batchIndex;
  final PlayingCard card;
  final Offset fromCenter;
  final Size fromSize;
  final Offset toCenter;
  final Size toSize;
  final double fromAngle;
  final double toAngle;
  final bool isOffscreen;
}

class _StagingCard {
  const _StagingCard({
    required this.card,
    required this.fromRect,
    required this.angle,
  });

  final PlayingCard card;
  final Rect fromRect;
  final double angle;
}

/// Shared screen-level animation overlay spanning both MasterTableView and HandView.
class CardFlightOverlay extends StatefulWidget {
  const CardFlightOverlay({
    super.key,
    this.onFirstCardLanded,
    this.config = const AnimationLabConfig(),
    required this.playIdentity,
    required this.suppressed,
    required this.child,
  });

  final VoidCallback? onFirstCardLanded;
  final AnimationLabConfig config;
  final Object playIdentity;
  final bool suppressed;
  final Widget child;

  static CardFlightOverlayState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<CardFlightOverlayState>();

  @override
  State<CardFlightOverlay> createState() => CardFlightOverlayState();
}

class CardFlightOverlayState extends State<CardFlightOverlay>
    with TickerProviderStateMixin {
  final GlobalKey _overlayKey = GlobalKey();
  late final AnimationController _controller = AnimationController(vsync: this)
    ..addListener(_onTick);
  late final AnimationController _collectController = AnimationController(
    vsync: this,
  )..addListener(_onCollectTick);

  AnimationLabConfig _activeConfig = const AnimationLabConfig();
  List<_StagingCard> _staging = const [];
  List<_ActivePlayFlight> _flights = const [];
  List<_ActiveCollectionFlight> _collectFlights = const [];
  int _collectBatchCount = 0;
  double _collectSpeedMultiplier = 1.0;
  int _collectTotalMs = 0;
  int _collectLaunchSeq = 0;
  bool _collectLandedNotified = false;
  VoidCallback? _collectFirstLanded;
  int _totalMs = PlacementTiming.defaults.singleDurationMs;
  bool _landedNotified = false;
  int _launchSeq = 0;
  GlobalKey? _pileKey;

  void registerPile(GlobalKey key) => _pileKey = key;
  void unregisterPile(GlobalKey key) {
    if (_pileKey == key) _pileKey = null;
  }

  @override
  void didUpdateWidget(CardFlightOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.suppressed || widget.playIdentity != oldWidget.playIdentity) {
      cancel();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) cancel();
  }

  void _onTick() {
    if (_flights.isEmpty) return;
    if (!_landedNotified) {
      final t0 = _activeConfig.progressFor(
        _controller.value * _totalMs,
        0,
        _flights.length,
      );
      if (t0 >= 0.90 || _controller.status == AnimationStatus.completed) {
        _landedNotified = true;
        widget.onFirstCardLanded?.call();
      }
    }
    if (_controller.status == AnimationStatus.completed) {
      _flights = const [];
    }
  }

  void _onCollectTick() {
    if (_collectFlights.isEmpty) return;
    final elapsedMs = _collectController.value * _collectTotalMs;
    if (!_collectLandedNotified) {
      final launch0 = CollectionMotion.launchTimeMs(
        0,
        _collectBatchCount,
        speedMultiplier: _collectSpeedMultiplier,
      );
      final flightMs = CollectionMotion.scaledFlightMs(_collectSpeedMultiplier);
      final t0 = (elapsedMs - launch0) / flightMs;
      if (t0 >= 1.0 || _collectController.status == AnimationStatus.completed) {
        _collectLandedNotified = true;
        _collectFirstLanded?.call();
      }
    }
    if (_collectController.status == AnimationStatus.completed) {
      _collectFlights = const [];
      _collectBatchCount = 0;
      _collectFirstLanded = null;
    }
  }

  /// Launches a continuous magnetic pile-to-hand collection animation for the
  /// authorized local recipient. Captures the actual TablePile coordinates
  /// synchronously before the pile clears to zero.
  bool launchLocalCollection({
    required List<PlayingCard> cards,
    required Map<String, LocalCollectionTarget> Function() resolveTargets,
    double speedMultiplier = 1.0,
    VoidCallback? onFirstCardLanded,
    bool suppressed = false,
  }) {
    if (widget.suppressed ||
        suppressed ||
        cards.isEmpty ||
        MediaQuery.disableAnimationsOf(context)) {
      cancelCollection();
      return false;
    }
    final overlayBox =
        _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) {
      cancelCollection();
      return false;
    }

    final overlaySize = overlayBox.size;
    final pile = _pileKey?.currentContext?.findRenderObject() as RenderBox?;
    var scale = 1.0;
    final Offset basePileCenter;
    if (pile != null && pile.attached && pile.hasSize && !pile.size.isEmpty) {
      final center = pile.size.center(Offset.zero);
      Offset project(Offset point) =>
          overlayBox.globalToLocal(pile.localToGlobal(point));
      basePileCenter = project(center);
      scale = (project(center + const Offset(1, 0)) - basePileCenter).distance;
    } else {
      scale = 0.65;
      basePileCenter = Offset(
        overlaySize.width / 2,
        TableFan.pileCardSize.height / 2,
      );
    }

    final fromSize = TableFan.pileCardSize * scale;
    final mult = speedMultiplier.clamp(0.5, 2.0);
    final seq = ++_collectLaunchSeq;
    _collectBatchCount = cards.length;
    _collectSpeedMultiplier = mult;
    _collectLandedNotified = false;
    _collectFirstLanded = onFirstCardLanded;
    _collectTotalMs = CollectionMotion.totalTime(
      cards.length,
      speedMultiplier: mult,
    ).inMilliseconds;

    final repIndices = CollectionMotion.representativeIndices(cards.length);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || seq != _collectLaunchSeq || widget.suppressed) return;
      final liveOverlay =
          _overlayKey.currentContext?.findRenderObject() as RenderBox?;
      if (liveOverlay == null || !liveOverlay.hasSize) {
        cancelCollection();
        return;
      }
      final targets = resolveTargets();
      final nextFlights = <_ActiveCollectionFlight>[];
      final defaultToSize = const Size(56, 56 / 0.5533);
      for (var k = 0; k < repIndices.length; k++) {
        final idx = repIndices[k];
        final card = cards[idx];
        final target = targets[card.cardId];
        final localToCenter = target != null
            ? liveOverlay.globalToLocal(target.globalCenter)
            : Offset(liveOverlay.size.width / 2, liveOverlay.size.height - 90);
        final toSize = target?.size ?? defaultToSize;
        final pose = pilePose(idx);
        nextFlights.add(
          _ActiveCollectionFlight(
            batchIndex: idx,
            card: card,
            fromCenter: basePileCenter + pose.offset * scale,
            fromSize: fromSize,
            toCenter: localToCenter,
            toSize: toSize,
            fromAngle: pose.angle,
            toAngle: target?.angle ?? 0.0,
            isOffscreen: target?.isOffscreen ?? false,
          ),
        );
      }
      if (nextFlights.isEmpty) {
        cancelCollection();
        return;
      }
      _collectFlights = nextFlights;
      _collectController.duration = Duration(milliseconds: _collectTotalMs);
      _collectController.forward(from: 0);
    });
    return true;
  }

  /// Cancels any active local collection flights immediately.
  void cancelCollection() {
    _collectLaunchSeq++;
    if (_collectController.isAnimating) {
      _collectController.stop();
    }
    _collectFlights = const [];
    _collectBatchCount = 0;
    _collectLandedNotified = false;
    _collectFirstLanded = null;
  }

  /// Captures origins synchronously so the very first frame renders them at
  /// their exact hand positions with zero blank gap, then resolves the table
  /// pile destination post-frame and starts the flight controller.
  void launchLocalPlay({
    required List<LocalPlayCardOrigin> origins,
    required int pileCountAfter,
    bool suppressed = false,
  }) {
    if (widget.suppressed) return;
    if (origins.isEmpty ||
        suppressed ||
        MediaQuery.disableAnimationsOf(context)) {
      cancel();
      widget.onFirstCardLanded?.call();
      return;
    }

    final overlayBox =
        _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) {
      cancel();
      widget.onFirstCardLanded?.call();
      return;
    }

    // Snapshot configuration at flight launch so mid-flight slider edits do not
    // distort an active throw.
    final cfg = widget.config.validated();
    final capped = origins
        .take(AnimationLabConfig.maxCards)
        .toList(growable: false);

    // Stage cards immediately in overlay coordinates so frame N has zero flicker.
    _flights = const [];
    _staging = [
      for (final origin in capped)
        _StagingCard(
          card: origin.card,
          fromRect:
              overlayBox.globalToLocal(origin.globalRect.topLeft) &
              origin.globalRect.size,
          angle: origin.angle,
        ),
    ];

    final seq = ++_launchSeq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || seq != _launchSeq) return;
      _start(capped, pileCountAfter, cfg);
    });
  }

  void _start(
    List<LocalPlayCardOrigin> capped,
    int pileCountAfter,
    AnimationLabConfig cfg,
  ) {
    final overlayBox =
        _overlayKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || !overlayBox.hasSize) {
      cancel();
      widget.onFirstCardLanded?.call();
      return;
    }

    final overlaySize = overlayBox.size;
    final pile = _pileKey?.currentContext?.findRenderObject() as RenderBox?;
    var scale = 1.0;
    final Offset basePileCenter;
    if (pile != null && pile.attached && pile.hasSize && !pile.size.isEmpty) {
      final center = pile.size.center(Offset.zero);
      Offset project(Offset point) =>
          overlayBox.globalToLocal(pile.localToGlobal(point));
      basePileCenter = project(center);
      scale = (project(center + const Offset(1, 0)) - basePileCenter).distance;
    } else {
      // Fallback when table is collapsed or in hand-only mode.
      scale = .65;
      basePileCenter = Offset(
        overlaySize.width / 2,
        TableFan.pileCardSize.height / 2,
      );
    }

    final staging = _staging;
    _staging = const [];
    final fromRects = staging.length == capped.length
        ? [for (final s in staging) s.fromRect]
        : [
            for (final o in capped)
              overlayBox.globalToLocal(o.globalRect.topLeft) &
                  o.globalRect.size,
          ];

    var sumX = 0.0;
    var sumY = 0.0;
    for (final r in fromRects) {
      sumX += r.center.dx;
      sumY += r.center.dy;
    }
    final bundleCenter = Offset(
      sumX / fromRects.length,
      sumY / fromRects.length,
    );

    final tightness = cfg.bundleTightness / 100.0;
    final spreadFactor = cfg.bundleSpread / 100.0;
    final rotScale = cfg.rotationIntensity / 50.0;
    final baseIndex = math.max(0, pileCountAfter - capped.length);
    final n = capped.length;
    final nextFlights = <_ActivePlayFlight>[];
    for (var i = 0; i < n; i++) {
      final origin = capped[i];
      final fromRect = fromRects[i];
      final pose = pilePose(baseIndex + i);
      final converge = 1.0 - tightness * 0.88;
      final gatherCenter = n == 1
          ? fromRect.center
          : bundleCenter +
                (fromRect.center - bundleCenter) * converge +
                Offset(
                  (i - (n - 1) / 2) * (1.2 + spreadFactor * 6.0),
                  -i * (0.6 + spreadFactor * 2.4),
                );
      final gatherAngle = n == 1
          ? origin.angle
          : origin.angle * (0.6 - tightness * 0.35) +
                (i.isEven ? 0.04 : -0.04) * rotScale;

      nextFlights.add(
        _ActivePlayFlight(
          card: origin.card,
          fromRect: fromRect,
          gatherCenter: gatherCenter,
          toCenter: basePileCenter + pose.offset * scale,
          toSize: TableFan.pileCardSize * scale,
          fromAngle: origin.angle,
          gatherAngle: gatherAngle,
          toAngle: pose.angle * (0.5 + 0.5 * rotScale.clamp(0.0, 2.0)),
        ),
      );
    }

    _activeConfig = cfg;
    _flights = nextFlights;
    _landedNotified = false;
    _totalMs = cfg.totalDurationMs(n);
    _controller.duration = Duration(milliseconds: _totalMs);
    _controller.forward(from: 0);
  }

  /// Cancels any active or staged play and collection flights immediately.
  void cancel() {
    _launchSeq++;
    if (_controller.isAnimating) {
      _controller.stop();
    }
    _staging = const [];
    _flights = const [];
    _landedNotified = false;
    cancelCollection();
  }

  @override
  void dispose() {
    _controller.dispose();
    _collectController.dispose();
    super.dispose();
  }

  Widget _buildFlightCard({
    required Key key,
    required PlayingCard card,
    required Offset center,
    required double width,
    required double height,
    required double angle,
    required double flipProgress,
    double opacity = 1.0,
  }) {
    final showBack = flipProgress >= 0.5;
    final rotY = showBack
        ? (1.0 - flipProgress) * math.pi
        : flipProgress * math.pi;

    Widget cardWidget = showBack
        ? SizedBox(width: width, height: height, child: const CardBack())
        : PlayingCardWidget(
            card: card,
            width: width,
            isSelected: true,
            minimalHighlight: true,
            liftOnSelect: false,
          );

    if (flipProgress > 0.0 && flipProgress < 1.0) {
      final matrix = Matrix4.identity()
        ..setEntry(3, 2, 0.0018)
        ..rotateY(rotY);
      cardWidget = Transform(
        alignment: Alignment.center,
        transform: matrix,
        child: cardWidget,
      );
    }

    if (opacity < 1.0) {
      cardWidget = Opacity(opacity: opacity.clamp(0.0, 1.0), child: cardWidget);
    }

    return Positioned(
      key: key,
      left: center.dx - width / 2,
      top: center.dy - height / 2,
      child: Transform.rotate(angle: angle, child: cardWidget),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: _overlayKey,
      clipBehavior: Clip.none,
      children: <Widget>[
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _collectController,
              builder: (context, _) {
                if (!_collectController.isAnimating ||
                    _collectFlights.isEmpty ||
                    widget.suppressed) {
                  return const SizedBox.shrink();
                }
                final elapsedMs = _collectController.value * _collectTotalMs;
                final flightMs = CollectionMotion.scaledFlightMs(
                  _collectSpeedMultiplier,
                );
                return Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    for (var k = 0; k < _collectFlights.length; k++)
                      () {
                        final f = _collectFlights[k];
                        final launchMs = CollectionMotion.launchTimeMs(
                          f.batchIndex,
                          _collectBatchCount,
                          speedMultiplier: _collectSpeedMultiplier,
                        );
                        final rawT = (elapsedMs - launchMs) / flightMs;
                        if (rawT < 0.0 || rawT >= 1.0) {
                          return const SizedBox.shrink();
                        }
                        final t = rawT.clamp(0.0, 1.0);
                        // Magnetic nonlinear pull: slow start, strong acceleration,
                        // controlled deceleration and gentle landing settle.
                        final eased = Curves.easeInOutCubic.transform(t);
                        final sideBend = (k.isEven ? 1.0 : -1.0) * 0.36;
                        final center = CollectionMotion.pointWithCurvature(
                          f.fromCenter,
                          f.toCenter,
                          eased,
                          curvature: sideBend.abs(),
                        );
                        final spin = (k.isEven ? 0.14 : -0.14) * (1.0 - eased);
                        final angle =
                            f.fromAngle * (1.0 - eased) +
                            f.toAngle * eased +
                            spin;
                        final width =
                            f.fromSize.width +
                            (f.toSize.width - f.fromSize.width) * eased;
                        final height =
                            f.fromSize.height +
                            (f.toSize.height - f.fromSize.height) * eased;
                        // Start face-down (1.0) with host-selected CardBack, then
                        // gradually reveal face (0.0) in the latter portion of travel.
                        final revealProgress = Curves.easeInOut.transform(
                          ((t - 0.50) / 0.28).clamp(0.0, 1.0),
                        );
                        final flipProgress = 1.0 - revealProgress;
                        final settle =
                            1.0 -
                            0.04 *
                                math.sin(
                                  math.pi * ((t - 0.84) / 0.16).clamp(0.0, 1.0),
                                );
                        final opacity = f.isOffscreen
                            ? (1.0 - (t * t * 0.85)).clamp(0.15, 1.0)
                            : 1.0;

                        return _buildFlightCard(
                          key: ValueKey<String>('shared_collect_flight_$k'),
                          card: f.card,
                          center: center,
                          width: width * settle,
                          height: height * settle,
                          angle: angle,
                          flipProgress: flipProgress,
                          opacity: opacity,
                        );
                      }(),
                  ],
                );
              },
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                if (_staging.isNotEmpty) {
                  return Stack(
                    clipBehavior: Clip.none,
                    children: <Widget>[
                      for (var k = 0; k < _staging.length; k++)
                        _buildFlightCard(
                          key: ValueKey<String>('shared_play_flight_$k'),
                          card: _staging[k].card,
                          center: _staging[k].fromRect.center,
                          width: _staging[k].fromRect.width,
                          height: _staging[k].fromRect.height,
                          angle: _staging[k].angle,
                          flipProgress: 0.0,
                        ),
                    ],
                  );
                }

                if (!_controller.isAnimating || _flights.isEmpty) {
                  return const SizedBox.shrink();
                }

                final cfg = _activeConfig;
                final n = _flights.length;
                final elapsedMs = _controller.value * _totalMs;
                final gatherEnd = (cfg.gatherPct / 100.0).clamp(0.0, 0.35);
                final throwStart = gatherEnd;
                final throwEnd = 0.82;
                final curvature = cfg.curvature / 100.0;
                final settleStrength =
                    (cfg.landingSettle / 100.0) *
                    0.06 *
                    (cfg.preset == MotionPreset.weightedThrow ? 1.3 : 1.0);
                final spreadFactor = cfg.bundleSpread / 100.0;
                final flipStart = cfg.flipStartPct / 100.0;
                final flipDur = (cfg.flipDurationPct / 100.0).clamp(0.10, 1.0);

                final bundleStart =
                    _flights.fold<Offset>(
                      Offset.zero,
                      (acc, f) => acc + f.gatherCenter,
                    ) /
                    n.toDouble();
                final bundleEnd =
                    _flights.fold<Offset>(
                      Offset.zero,
                      (acc, f) => acc + f.toCenter,
                    ) /
                    n.toDouble();

                return Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    for (var k = 0; k < n; k++)
                      () {
                        final f = _flights[k];
                        final t = cfg
                            .progressFor(elapsedMs, k, n)
                            .clamp(0.0, 1.0);
                        if (t >= 1.0) return const SizedBox.shrink();

                        final Offset center;
                        final double angle;
                        final double sizeT;
                        final double settle;

                        if (n == 1) {
                          final eased = cfg.preset.transform(t);
                          center = CollectionMotion.pointWithCurvature(
                            f.fromRect.center,
                            f.toCenter,
                            eased,
                            curvature: curvature,
                          );
                          final rotEased = eased.clamp(0.0, 1.0);
                          angle =
                              f.fromAngle +
                              (f.toAngle - f.fromAngle) * rotEased;
                          sizeT = rotEased;
                          settle =
                              1.0 -
                              settleStrength *
                                  math.sin(
                                    math.pi *
                                        ((t - 0.82) / 0.18).clamp(0.0, 1.0),
                                  );
                        } else if (gatherEnd > 0.0 && t < gatherEnd) {
                          // Phase A — Gather
                          final g = Curves.easeOut.transform(t / gatherEnd);
                          center = Offset.lerp(
                            f.fromRect.center,
                            f.gatherCenter,
                            g,
                          )!;
                          angle =
                              f.fromAngle + (f.gatherAngle - f.fromAngle) * g;
                          sizeT = g * 0.12;
                          settle = 1.0;
                        } else if (t < throwEnd) {
                          // Phase B — Throw (single temporal easing from preset)
                          final u = ((t - throwStart) / (throwEnd - throwStart))
                              .clamp(0.0, 1.0);
                          final eased = cfg.preset.transform(u);
                          final packetCenter =
                              CollectionMotion.pointWithCurvature(
                                bundleStart,
                                bundleEnd,
                                eased,
                                curvature: curvature,
                              );
                          final gatherOffset = f.gatherCenter - bundleStart;
                          final landOffset = f.toCenter - bundleEnd;
                          final spreadOffset = Offset.lerp(
                            gatherOffset,
                            landOffset * (0.25 + spreadFactor * 0.55),
                            eased.clamp(0.0, 1.0),
                          )!;
                          center = packetCenter + spreadOffset;
                          angle =
                              f.gatherAngle +
                              (f.toAngle - f.gatherAngle) *
                                  (eased.clamp(0.0, 1.0) * 0.65);
                          sizeT = 0.12 + eased.clamp(0.0, 1.0) * 0.78;
                          settle = 1.0;
                        } else {
                          // Phase C — Landing
                          final l = Curves.easeOut.transform(
                            ((t - throwEnd) / (1.0 - throwEnd)).clamp(0.0, 1.0),
                          );
                          final endFraction = 0.25 + spreadFactor * 0.55;
                          final phaseBEndCenter =
                              bundleEnd +
                              (f.toCenter - bundleEnd) * endFraction;
                          final phaseBEndAngle =
                              f.gatherAngle +
                              (f.toAngle - f.gatherAngle) * 0.65;
                          center = Offset.lerp(phaseBEndCenter, f.toCenter, l)!;
                          angle =
                              phaseBEndAngle + (f.toAngle - phaseBEndAngle) * l;
                          sizeT = 0.90 + l * 0.10;
                          settle = 1.0 - settleStrength * math.sin(math.pi * l);
                        }

                        final flipProgress = Curves.easeInOut.transform(
                          ((t - flipStart) / flipDur).clamp(0.0, 1.0),
                        );
                        final cardW =
                            (f.fromRect.width +
                                (f.toSize.width - f.fromRect.width) * sizeT) *
                            settle;
                        final cardH =
                            (f.fromRect.height +
                                (f.toSize.height - f.fromRect.height) * sizeT) *
                            settle;

                        return _buildFlightCard(
                          key: ValueKey<String>('shared_play_flight_$k'),
                          card: f.card,
                          center: center,
                          width: cardW,
                          height: cardH,
                          angle: angle,
                          flipProgress: flipProgress,
                        );
                      }(),
                  ],
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
