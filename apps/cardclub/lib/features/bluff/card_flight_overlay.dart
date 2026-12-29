import 'dart:math' as math;

import 'package:cardclub/features/bluff/collection_motion.dart';
import 'package:cardclub/features/hand_view/card_back.dart';
import 'package:cardclub/features/hand_view/playing_card_widget.dart';
import 'package:cardclub/features/table_view/table_art.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_models/shared_models.dart';

/// Both the hand overlay and the table use these same arrival times.
abstract final class PlacementTiming {
  static const maxCards = 8;
  static const flightMs = 360;
  static const staggerMs = 30;
  static int durationMs(int count) =>
      flightMs + (count.clamp(1, maxCards) - 1) * staggerMs;
  static double progress(double elapsedMs, int i) =>
      (elapsedMs - i * staggerMs) / flightMs;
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
    required this.toCenter,
    required this.toSize,
    required this.fromAngle,
    required this.toAngle,
  });

  final PlayingCard card;
  final Rect fromRect;
  final Offset toCenter;
  final Size toSize;
  final double fromAngle;
  final double toAngle;
}

/// Shared screen-level animation overlay spanning both MasterTableView and HandView.
class CardFlightOverlay extends StatefulWidget {
  const CardFlightOverlay({
    super.key,
    this.onFirstCardLanded,
    required this.playIdentity,
    required this.suppressed,
    required this.child,
  });

  final VoidCallback? onFirstCardLanded;
  final Object playIdentity;
  final bool suppressed;
  final Widget child;

  static CardFlightOverlayState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<CardFlightOverlayState>();

  @override
  State<CardFlightOverlay> createState() => CardFlightOverlayState();
}

class CardFlightOverlayState extends State<CardFlightOverlay>
    with SingleTickerProviderStateMixin {
  final GlobalKey _overlayKey = GlobalKey();
  late final AnimationController _controller = AnimationController(vsync: this)
    ..addListener(_onTick);

  List<_ActivePlayFlight> _flights = const [];
  int _totalMs = PlacementTiming.flightMs;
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
      final t0 = PlacementTiming.progress(_controller.value * _totalMs, 0);
      if (t0 >= 1.0 || _controller.status == AnimationStatus.completed) {
        _landedNotified = true;
        widget.onFirstCardLanded?.call();
      }
    }
    if (_controller.status == AnimationStatus.completed) {
      _flights = const [];
    }
  }

  /// Capture origins before the hand relayout, then resolve the destination
  /// after the new declaration has changed the width of the table row.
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

    final seq = ++_launchSeq;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || seq != _launchSeq) return;
      _start(origins, pileCountAfter);
    });
  }

  void _start(List<LocalPlayCardOrigin> origins, int pileCountAfter) {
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

    final capped = origins
        .take(PlacementTiming.maxCards)
        .toList(growable: false);
    final baseIndex = math.max(0, pileCountAfter - capped.length);
    final nextFlights = <_ActivePlayFlight>[];
    for (var i = 0; i < capped.length; i++) {
      final origin = capped[i];
      final localTopLeft = overlayBox.globalToLocal(origin.globalRect.topLeft);
      final fromRect = localTopLeft & origin.globalRect.size;
      final pose = pilePose(baseIndex + i);
      nextFlights.add(
        _ActivePlayFlight(
          card: origin.card,
          fromRect: fromRect,
          toCenter: basePileCenter + pose.offset * scale,
          toSize: TableFan.pileCardSize * scale,
          fromAngle: origin.angle,
          toAngle: pose.angle,
        ),
      );
    }

    _flights = nextFlights;
    _landedNotified = false;
    _totalMs = PlacementTiming.durationMs(capped.length);
    _controller.duration = Duration(milliseconds: _totalMs);
    _controller.forward(from: 0);
  }

  /// Cancels any active play flights immediately (e.g. challenge, rematch, privacy).
  void cancel() {
    _launchSeq++;
    if (_controller.isAnimating) {
      _controller.stop();
    }
    _flights = const [];
    _landedNotified = false;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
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
              animation: _controller,
              builder: (context, _) {
                if (!_controller.isAnimating || _flights.isEmpty) {
                  return const SizedBox.shrink();
                }
                final elapsedMs = _controller.value * _totalMs;
                return Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    for (var k = 0; k < _flights.length; k++)
                      () {
                        final f = _flights[k];
                        final t = PlacementTiming.progress(
                          elapsedMs,
                          k,
                        ).clamp(0.0, 1.0);
                        if (t >= 1.0) return const SizedBox.shrink();
                        final eased = Curves.easeOutCubic.transform(t);
                        final center = CollectionMotion.point(
                          f.fromRect.center,
                          f.toCenter,
                          t,
                        );
                        final settle =
                            1.0 -
                            0.018 *
                                math.sin(
                                  math.pi * ((t - 0.82) / 0.18).clamp(0.0, 1.0),
                                );
                        final cardW =
                            (f.fromRect.width +
                                (f.toSize.width - f.fromRect.width) * eased) *
                            settle;
                        final flip = ((t - .38) / .25).clamp(0.0, 1.0);
                        final cardH =
                            cardW *
                            (f.fromRect.height / f.fromRect.width * (1 - flip) +
                                f.toSize.height / f.toSize.width * flip);
                        final angle =
                            f.fromAngle + (f.toAngle - f.fromAngle) * eased;

                        // Subtle 3D-like flip from face-up to host CardBack.
                        final flipScaleX = t < 0.38
                            ? math.cos((t / 0.38) * (math.pi / 2))
                            : math.sin(
                                ((t - 0.38) / 0.25).clamp(0.0, 1.0) *
                                    (math.pi / 2),
                              );

                        return Positioned(
                          key: ValueKey<String>('shared_play_flight_$k'),
                          left: center.dx - cardW / 2,
                          top: center.dy - cardH / 2,
                          child: Transform.rotate(
                            angle: angle,
                            child: Transform.scale(
                              scaleX: flipScaleX.clamp(0.05, 1.0),
                              scaleY: 1.0,
                              child: t >= 0.38
                                  ? SizedBox(
                                      width: cardW,
                                      height: cardH,
                                      child: const CardBack(),
                                    )
                                  : PlayingCardWidget(
                                      card: f.card,
                                      width: cardW,
                                      isSelected: true,
                                      minimalHighlight: true,
                                      liftOnSelect: false,
                                    ),
                            ),
                          ),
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
